/*
 * server.c - RDMA key-value store server.
 *
 * Design
 * ------
 * - Connection management via librdmacm (rdma_cm), RC queue pairs.
 *   On ConnectX-4 with a RoCE v2 GID this runs over RoCE v2 natively.
 * - Data path is exclusively RDMA_WRITE_WITH_IMM ("RDMA WRITE with
 *   two-sided semantics"): the client writes a fixed-size kvs_request
 *   into this server's per-connection request buffer; the immediate
 *   data consumes a pre-posted (zero-SGE) RECV, which is how the server
 *   learns a request arrived. The server executes the operation against
 *   the hopscotch table and writes a kvs_response back into the
 *   client's response buffer, again with WRITE_WITH_IMM.
 * - Buffer address/rkey exchange rides in rdma_cm private data
 *   (connect request carries the client's response buffer, accept
 *   carries the server's request buffer), so no SEND is ever used.
 * - Single-threaded event loop: poll(2) over the rdma_cm event channel
 *   fd and one shared completion channel fd. All QPs share one CQ;
 *   wr_id carries the connection pointer.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <signal.h>
#include <unistd.h>
#include <poll.h>
#include <inttypes.h>
#include <arpa/inet.h>

#include <rdma/rdma_cma.h>

#include "common.h"
#include "hopscotch.h"

#define MAX_WR        64      /* per-QP send/recv queue depth  */
#define RECV_PREPOST   4      /* zero-SGE RECVs kept posted    */
#define CQ_DEPTH    1024

struct conn {
    struct conn         *next;         /* live-connection list          */
    struct rdma_cm_id   *id;
    struct kvs_request  *req_buf;      /* client RDMA-writes into this  */
    struct kvs_response *resp_buf;     /* we RDMA-write from this       */
    struct ibv_mr       *req_mr;
    struct ibv_mr       *resp_mr;
    uint64_t             peer_addr;    /* client's response buffer      */
    uint32_t             peer_rkey;
    uint64_t             reqs_served;
};

static struct rdma_event_channel *ec;
static struct rdma_cm_id         *listen_id;
static struct ibv_pd             *pd;
static struct ibv_comp_channel   *cc;
static struct ibv_cq             *cq;
static struct conn               *conns;          /* live connections   */
static struct hs_table           *table;
static unsigned                   cq_unacked;
static volatile sig_atomic_t      stop;

static void on_sigint(int sig) { (void)sig; stop = 1; }

#define DIE(fmt, ...)                                                  \
    do {                                                               \
        fprintf(stderr, "server: " fmt "\n", ##__VA_ARGS__);           \
        exit(EXIT_FAILURE);                                            \
    } while (0)

/* ------------------------------------------------------------ conn list */

static bool conn_is_live(struct conn *c)
{
    for (struct conn *it = conns; it; it = it->next)
        if (it == c)
            return true;
    return false;
}

static void conn_unlink(struct conn *c)
{
    struct conn **pp = &conns;
    while (*pp && *pp != c)
        pp = &(*pp)->next;
    if (*pp)
        *pp = c->next;
}

/* --------------------------------------------------------------- verbs  */

/* One PD/CQ/completion-channel shared by every connection; created
 * lazily from the first incoming connection's device context. All
 * clients must arrive on the same RDMA device (true for a single-NIC
 * server; extend to per-device resources if you bind to a wildcard
 * address on a multi-HCA host). */
static int init_device(struct ibv_context *verbs)
{
    if (pd)
        return 0;

    pd = ibv_alloc_pd(verbs);
    if (!pd)
        return -1;
    cc = ibv_create_comp_channel(verbs);
    if (!cc)
        return -1;
    cq = ibv_create_cq(verbs, CQ_DEPTH, NULL, cc, 0);
    if (!cq)
        return -1;
    if (ibv_req_notify_cq(cq, 0))
        return -1;
    return 0;
}

/* Zero-SGE RECV: WRITE_WITH_IMM carries no SEND payload, the RECV only
 * absorbs the immediate-data completion. */
static int post_recv(struct conn *c)
{
    struct ibv_recv_wr wr = { .wr_id = (uintptr_t)c }, *bad;
    return ibv_post_recv(c->id->qp, &wr, &bad);
}

static int post_response(struct conn *c)
{
    struct ibv_sge sge = {
        .addr   = (uintptr_t)c->resp_buf,
        .length = sizeof(*c->resp_buf),
        .lkey   = c->resp_mr->lkey,
    };
    struct ibv_send_wr wr = {
        .wr_id      = (uintptr_t)c,
        .opcode     = IBV_WR_RDMA_WRITE_WITH_IMM,
        .sg_list    = &sge,
        .num_sge    = 1,
        .send_flags = IBV_SEND_SIGNALED,
        .imm_data   = htonl((uint32_t)c->reqs_served),
        .wr.rdma = {
            .remote_addr = c->peer_addr,
            .rkey        = c->peer_rkey,
        },
    }, *bad;
    return ibv_post_send(c->id->qp, &wr, &bad);
}

/* --------------------------------------------------------- KVS execution */

static void execute(const struct kvs_request *req, struct kvs_response *resp)
{
    memset(resp, 0, sizeof(*resp));

    switch (req->op) {
    case KVS_OP_GET:
        resp->status = hs_get(table, req->key, resp->val)
                     ? KVS_ST_OK : KVS_ST_NOT_FOUND;
        break;
    case KVS_OP_PUT:
        resp->status = hs_put(table, req->key, req->val)
                     ? KVS_ST_OK : KVS_ST_NO_SPACE;
        break;
    case KVS_OP_DEL:
        resp->status = hs_del(table, req->key)
                     ? KVS_ST_OK : KVS_ST_NOT_FOUND;
        break;
    default:
        resp->status = KVS_ST_BAD_REQUEST;
    }
}

/* -------------------------------------------------------------- cm events */

static void conn_destroy(struct conn *c)
{
    conn_unlink(c);
    if (c->id->qp)
        rdma_destroy_qp(c->id);
    if (c->req_mr)
        ibv_dereg_mr(c->req_mr);
    if (c->resp_mr)
        ibv_dereg_mr(c->resp_mr);
    free(c->req_buf);
    free(c->resp_buf);
    rdma_destroy_id(c->id);
    free(c);
}

static void handle_connect_request(struct rdma_cm_event *ev)
{
    struct rdma_cm_id *id = ev->id;
    struct conn *c = NULL;

    if (ev->param.conn.private_data_len < sizeof(struct kvs_mr_info)) {
        fprintf(stderr, "server: connect request without MR info, rejecting\n");
        goto reject;
    }

    if (init_device(id->verbs)) {
        perror("server: device init");
        goto reject;
    }

    c = calloc(1, sizeof(*c));
    if (!c)
        goto reject;
    c->id = id;
    id->context = c;

    kvs_mr_info_unpack(ev->param.conn.private_data,
                       &c->peer_addr, &c->peer_rkey);

    c->req_buf  = calloc(1, sizeof(*c->req_buf));
    c->resp_buf = calloc(1, sizeof(*c->resp_buf));
    if (!c->req_buf || !c->resp_buf)
        goto reject;

    /* the client RDMA-writes requests here */
    c->req_mr = ibv_reg_mr(pd, c->req_buf, sizeof(*c->req_buf),
                           IBV_ACCESS_LOCAL_WRITE | IBV_ACCESS_REMOTE_WRITE);
    /* local source for response writes */
    c->resp_mr = ibv_reg_mr(pd, c->resp_buf, sizeof(*c->resp_buf),
                            IBV_ACCESS_LOCAL_WRITE);
    if (!c->req_mr || !c->resp_mr) {
        perror("server: ibv_reg_mr");
        goto reject;
    }

    struct ibv_qp_init_attr qattr = {
        .send_cq = cq,
        .recv_cq = cq,
        .qp_type = IBV_QPT_RC,
        .cap = {
            .max_send_wr  = MAX_WR,
            .max_recv_wr  = MAX_WR,
            .max_send_sge = 1,
            .max_recv_sge = 1,
        },
    };
    if (rdma_create_qp(id, pd, &qattr)) {
        perror("server: rdma_create_qp");
        goto reject;
    }

    for (int i = 0; i < RECV_PREPOST; i++)
        if (post_recv(c)) {
            perror("server: ibv_post_recv");
            goto reject;
        }

    /* advertise our request buffer in the accept private data */
    struct kvs_mr_info info;
    kvs_mr_info_pack(&info, (uintptr_t)c->req_buf, c->req_mr->rkey);

    struct rdma_conn_param cp = {
        .private_data        = &info,
        .private_data_len    = sizeof(info),
        .responder_resources = 1,
        .initiator_depth     = 1,
        .retry_count         = 7,
        .rnr_retry_count     = 7,
    };
    if (rdma_accept(id, &cp)) {
        perror("server: rdma_accept");
        goto reject;
    }

    c->next = conns;
    conns = c;
    return;

reject:
    rdma_reject(id, NULL, 0);
    if (c) {
        if (c->id->qp)
            rdma_destroy_qp(c->id);
        if (c->req_mr)
            ibv_dereg_mr(c->req_mr);
        if (c->resp_mr)
            ibv_dereg_mr(c->resp_mr);
        free(c->req_buf);
        free(c->resp_buf);
        free(c);
    }
    rdma_destroy_id(id);
}

static void handle_cm_event(void)
{
    struct rdma_cm_event *ev;

    if (rdma_get_cm_event(ec, &ev)) {
        if (errno != EAGAIN && errno != EINTR)
            perror("server: rdma_get_cm_event");
        return;
    }

    switch (ev->event) {
    case RDMA_CM_EVENT_CONNECT_REQUEST:
        handle_connect_request(ev);     /* uses private data before ack */
        break;
    case RDMA_CM_EVENT_ESTABLISHED:
        printf("server: client connected (conn %p)\n", ev->id->context);
        break;
    case RDMA_CM_EVENT_DISCONNECTED: {
        struct conn *c = ev->id->context;
        printf("server: client disconnected (conn %p, %" PRIu64 " requests)\n",
               (void *)c, c ? c->reqs_served : 0);
        if (c)
            conn_destroy(c);
        break;
    }
    case RDMA_CM_EVENT_TIMEWAIT_EXIT:
        break;
    default:
        fprintf(stderr, "server: cm event %s (status %d)\n",
                rdma_event_str(ev->event), ev->status);
    }
    rdma_ack_cm_event(ev);
}

/* ----------------------------------------------------------- completions */

static void handle_completion(struct ibv_wc *wc)
{
    struct conn *c = (struct conn *)(uintptr_t)wc->wr_id;

    /* the conn may have been torn down while completions were in flight */
    if (!conn_is_live(c))
        return;

    if (wc->status != IBV_WC_SUCCESS) {
        if (wc->status != IBV_WC_WR_FLUSH_ERR)
            fprintf(stderr, "server: completion error: %s\n",
                    ibv_wc_status_str(wc->status));
        return;
    }

    switch (wc->opcode) {
    case IBV_WC_RECV_RDMA_WITH_IMM:
        /* a request landed in c->req_buf */
        execute(c->req_buf, c->resp_buf);
        c->reqs_served++;
        if (post_recv(c) || post_response(c))
            fprintf(stderr, "server: failed to post to QP of conn %p\n",
                    (void *)c);
        break;
    case IBV_WC_RDMA_WRITE:
        /* response write confirmed; nothing to do */
        break;
    default:
        fprintf(stderr, "server: unexpected completion opcode %d\n",
                wc->opcode);
    }
}

static void drain_cq(void)
{
    struct ibv_wc wc[16];
    int n;

    while ((n = ibv_poll_cq(cq, 16, wc)) > 0)
        for (int i = 0; i < n; i++)
            handle_completion(&wc[i]);
    if (n < 0)
        fprintf(stderr, "server: ibv_poll_cq failed\n");
}

static void handle_cq_event(void)
{
    struct ibv_cq *ev_cq;
    void *ctx;

    if (ibv_get_cq_event(cc, &ev_cq, &ctx))
        return;
    if (++cq_unacked >= 64) {           /* ack in batches, it takes a lock */
        ibv_ack_cq_events(cq, cq_unacked);
        cq_unacked = 0;
    }
    ibv_req_notify_cq(cq, 0);           /* re-arm before draining */
    drain_cq();
}

/* ------------------------------------------------------------------ main */

static void usage(const char *argv0)
{
    fprintf(stderr,
            "usage: %s [-b bind-addr] [-p port] [-c initial-capacity]\n",
            argv0);
    exit(EXIT_FAILURE);
}

int main(int argc, char **argv)
{
    const char *bind_addr = NULL;
    const char *port = KVS_DEFAULT_PORT;
    size_t capacity = 4096;
    int opt;

    while ((opt = getopt(argc, argv, "b:p:c:h")) != -1) {
        switch (opt) {
        case 'b': bind_addr = optarg; break;
        case 'p': port = optarg; break;
        case 'c': capacity = strtoull(optarg, NULL, 0); break;
        default:  usage(argv[0]);
        }
    }

    table = hs_create(capacity, KVS_KEY_SIZE, KVS_VALUE_SIZE);
    if (!table)
        DIE("failed to create hash table");

    signal(SIGINT, on_sigint);
    signal(SIGTERM, on_sigint);

    ec = rdma_create_event_channel();
    if (!ec)
        DIE("rdma_create_event_channel: %s", strerror(errno));
    if (rdma_create_id(ec, &listen_id, NULL, RDMA_PS_TCP))
        DIE("rdma_create_id: %s", strerror(errno));

    struct rdma_addrinfo hints = {
        .ai_flags      = RAI_PASSIVE,
        .ai_port_space = RDMA_PS_TCP,
    }, *rai;
    if (rdma_getaddrinfo(bind_addr, port, &hints, &rai))
        DIE("rdma_getaddrinfo(%s:%s) failed",
            bind_addr ? bind_addr : "*", port);
    if (rdma_bind_addr(listen_id, rai->ai_src_addr))
        DIE("rdma_bind_addr: %s", strerror(errno));
    rdma_freeaddrinfo(rai);

    if (rdma_listen(listen_id, 16))
        DIE("rdma_listen: %s", strerror(errno));

    printf("server: listening on %s:%s (key %d B, value %d B, "
           "table capacity %zu)\n",
           bind_addr ? bind_addr : "*", port,
           KVS_KEY_SIZE, KVS_VALUE_SIZE, hs_capacity(table));

    while (!stop) {
        struct pollfd pfd[2];
        int nfds = 0;

        pfd[nfds].fd = ec->fd;
        pfd[nfds].events = POLLIN;
        nfds++;
        if (cc) {
            pfd[nfds].fd = cc->fd;
            pfd[nfds].events = POLLIN;
            nfds++;
        }

        int rc = poll(pfd, nfds, 500);
        if (rc < 0) {
            if (errno == EINTR)
                continue;
            perror("server: poll");
            break;
        }
        if (rc == 0)
            continue;

        if (pfd[0].revents & POLLIN)
            handle_cm_event();
        if (nfds > 1 && (pfd[1].revents & POLLIN))
            handle_cq_event();
    }

    printf("\nserver: shutting down (%zu keys stored)\n", hs_count(table));

    while (conns) {
        rdma_disconnect(conns->id);
        conn_destroy(conns);
    }
    if (cq && cq_unacked)
        ibv_ack_cq_events(cq, cq_unacked);
    if (cq)
        ibv_destroy_cq(cq);
    if (cc)
        ibv_destroy_comp_channel(cc);
    if (pd)
        ibv_dealloc_pd(pd);
    rdma_destroy_id(listen_id);
    rdma_destroy_event_channel(ec);
    hs_destroy(table);
    return 0;
}
