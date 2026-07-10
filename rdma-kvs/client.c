/*
 * client.c - RDMA key-value store client.
 *
 * Mirrors the server's transport: requests are RDMA_WRITE_WITH_IMM into
 * the server's advertised request buffer; the response arrives as an
 * RDMA_WRITE_WITH_IMM into our registered response buffer, consuming a
 * pre-posted zero-SGE RECV. Buffer descriptors are exchanged in rdma_cm
 * private data (ours in the connect request, the server's in the accept).
 *
 * Interactive commands:
 *   put <key> <value>
 *   get <key>
 *   del <key>
 *   bench <n>          n PUT+GET round trips, reports average latency
 *   quit
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <time.h>
#include <arpa/inet.h>

#include <rdma/rdma_cma.h>

#include "common.h"

#define TIMEOUT_MS 2000

static struct rdma_event_channel *ec;
static struct rdma_cm_id         *id;
static struct ibv_pd             *pd;
static struct ibv_comp_channel   *cc;
static struct ibv_cq             *cq;

static struct kvs_request  *req_buf;    /* we RDMA-write from this      */
static struct kvs_response *resp_buf;   /* server RDMA-writes into this */
static struct ibv_mr       *req_mr;
static struct ibv_mr       *resp_mr;

static uint64_t server_addr;            /* server's request buffer      */
static uint32_t server_rkey;

#define DIE(fmt, ...)                                                  \
    do {                                                               \
        fprintf(stderr, "client: " fmt "\n", ##__VA_ARGS__);           \
        exit(EXIT_FAILURE);                                            \
    } while (0)

/* ------------------------------------------------------------- cm helper */

static struct rdma_cm_event *wait_cm_event(enum rdma_cm_event_type expect)
{
    struct rdma_cm_event *ev;

    if (rdma_get_cm_event(ec, &ev))
        DIE("rdma_get_cm_event: %s", strerror(errno));
    if (ev->event != expect)
        DIE("expected cm event %s, got %s (status %d)",
            rdma_event_str(expect), rdma_event_str(ev->event), ev->status);
    return ev;   /* caller acks (private data lives until then) */
}

/* ---------------------------------------------------------------- verbs */

static void post_recv(void)
{
    struct ibv_recv_wr wr = { .wr_id = 1 }, *bad;
    if (ibv_post_recv(id->qp, &wr, &bad))
        DIE("ibv_post_recv: %s", strerror(errno));
}

static void post_request(void)
{
    struct ibv_sge sge = {
        .addr   = (uintptr_t)req_buf,
        .length = sizeof(*req_buf),
        .lkey   = req_mr->lkey,
    };
    struct ibv_send_wr wr = {
        .wr_id      = 2,
        .opcode     = IBV_WR_RDMA_WRITE_WITH_IMM,
        .sg_list    = &sge,
        .num_sge    = 1,
        .send_flags = IBV_SEND_SIGNALED,
        .wr.rdma = {
            .remote_addr = server_addr,
            .rkey        = server_rkey,
        },
    }, *bad;
    if (ibv_post_send(id->qp, &wr, &bad))
        DIE("ibv_post_send: %s", strerror(errno));
}

/* Block until both the outgoing write and the incoming response
 * completion have been reaped. The CQ notification is armed before any
 * poll, so the poll-empty -> wait-event -> re-arm -> re-poll sequence
 * cannot lose completions. */
static void wait_round_trip(void)
{
    int got_send = 0, got_recv = 0;

    while (!(got_send && got_recv)) {
        struct ibv_wc wc;
        int n = ibv_poll_cq(cq, 1, &wc);

        if (n < 0)
            DIE("ibv_poll_cq failed");
        if (n == 0) {
            struct ibv_cq *ev_cq;
            void *ctx;
            if (ibv_get_cq_event(cc, &ev_cq, &ctx))
                DIE("ibv_get_cq_event: %s", strerror(errno));
            ibv_ack_cq_events(ev_cq, 1);
            if (ibv_req_notify_cq(cq, 0))
                DIE("ibv_req_notify_cq failed");
            continue;
        }
        if (wc.status != IBV_WC_SUCCESS)
            DIE("completion error: %s", ibv_wc_status_str(wc.status));

        if (wc.opcode == IBV_WC_RDMA_WRITE)
            got_send = 1;
        else if (wc.opcode == IBV_WC_RECV_RDMA_WITH_IMM)
            got_recv = 1;
    }
}

/* One synchronous KVS operation. `val` may be NULL for GET/DEL. */
static enum kvs_status do_op(uint32_t op, const char *key, const char *val,
                             struct kvs_response *out)
{
    memset(req_buf, 0, sizeof(*req_buf));
    req_buf->op = op;
    strncpy(req_buf->key, key, KVS_KEY_SIZE - 1);
    if (val)
        strncpy(req_buf->val, val, KVS_VALUE_SIZE - 1);

    post_request();
    wait_round_trip();
    post_recv();                        /* re-arm for the next round trip */

    if (out)
        *out = *resp_buf;
    return resp_buf->status;
}

/* ---------------------------------------------------------------- setup */

static void connect_to_server(const char *host, const char *port)
{
    ec = rdma_create_event_channel();
    if (!ec)
        DIE("rdma_create_event_channel: %s", strerror(errno));
    if (rdma_create_id(ec, &id, NULL, RDMA_PS_TCP))
        DIE("rdma_create_id: %s", strerror(errno));

    struct rdma_addrinfo hints = { .ai_port_space = RDMA_PS_TCP }, *rai;
    if (rdma_getaddrinfo(host, port, &hints, &rai))
        DIE("rdma_getaddrinfo(%s:%s) failed", host, port);

    if (rdma_resolve_addr(id, NULL, rai->ai_dst_addr, TIMEOUT_MS))
        DIE("rdma_resolve_addr: %s", strerror(errno));
    rdma_freeaddrinfo(rai);
    rdma_ack_cm_event(wait_cm_event(RDMA_CM_EVENT_ADDR_RESOLVED));

    if (rdma_resolve_route(id, TIMEOUT_MS))
        DIE("rdma_resolve_route: %s", strerror(errno));
    rdma_ack_cm_event(wait_cm_event(RDMA_CM_EVENT_ROUTE_RESOLVED));

    pd = ibv_alloc_pd(id->verbs);
    cc = ibv_create_comp_channel(id->verbs);
    cq = cc ? ibv_create_cq(id->verbs, 64, NULL, cc, 0) : NULL;
    if (!pd || !cc || !cq)
        DIE("failed to create verbs resources");
    if (ibv_req_notify_cq(cq, 0))
        DIE("ibv_req_notify_cq failed");

    struct ibv_qp_init_attr qattr = {
        .send_cq = cq,
        .recv_cq = cq,
        .qp_type = IBV_QPT_RC,
        .cap = {
            .max_send_wr  = 16,
            .max_recv_wr  = 16,
            .max_send_sge = 1,
            .max_recv_sge = 1,
        },
    };
    if (rdma_create_qp(id, pd, &qattr))
        DIE("rdma_create_qp: %s", strerror(errno));

    req_buf  = calloc(1, sizeof(*req_buf));
    resp_buf = calloc(1, sizeof(*resp_buf));
    if (!req_buf || !resp_buf)
        DIE("out of memory");

    req_mr = ibv_reg_mr(pd, req_buf, sizeof(*req_buf),
                        IBV_ACCESS_LOCAL_WRITE);
    resp_mr = ibv_reg_mr(pd, resp_buf, sizeof(*resp_buf),
                         IBV_ACCESS_LOCAL_WRITE | IBV_ACCESS_REMOTE_WRITE);
    if (!req_mr || !resp_mr)
        DIE("ibv_reg_mr: %s", strerror(errno));

    post_recv();                        /* ready before the first response */

    /* our response buffer descriptor rides in the connect private data */
    struct kvs_mr_info info;
    kvs_mr_info_pack(&info, (uintptr_t)resp_buf, resp_mr->rkey);

    struct rdma_conn_param cp = {
        .private_data        = &info,
        .private_data_len    = sizeof(info),
        .responder_resources = 1,
        .initiator_depth     = 1,
        .retry_count         = 7,
        .rnr_retry_count     = 7,
    };
    if (rdma_connect(id, &cp))
        DIE("rdma_connect: %s", strerror(errno));

    struct rdma_cm_event *ev = wait_cm_event(RDMA_CM_EVENT_ESTABLISHED);
    if (ev->param.conn.private_data_len < sizeof(struct kvs_mr_info))
        DIE("server did not advertise its request buffer");
    kvs_mr_info_unpack(ev->param.conn.private_data,
                       &server_addr, &server_rkey);
    rdma_ack_cm_event(ev);

    printf("connected to %s:%s (server req buf 0x%lx rkey 0x%x)\n",
           host, port, (unsigned long)server_addr, server_rkey);
}

static void teardown(void)
{
    rdma_disconnect(id);
    rdma_destroy_qp(id);
    ibv_dereg_mr(req_mr);
    ibv_dereg_mr(resp_mr);
    free(req_buf);
    free(resp_buf);
    ibv_destroy_cq(cq);
    ibv_destroy_comp_channel(cc);
    ibv_dealloc_pd(pd);
    rdma_destroy_id(id);
    rdma_destroy_event_channel(ec);
}

/* ----------------------------------------------------------------- REPL */

static const char *status_str(uint32_t st)
{
    switch (st) {
    case KVS_ST_OK:          return "OK";
    case KVS_ST_NOT_FOUND:   return "NOT_FOUND";
    case KVS_ST_NO_SPACE:    return "NO_SPACE";
    case KVS_ST_BAD_REQUEST: return "BAD_REQUEST";
    default:                 return "UNKNOWN";
    }
}

static void bench(long n)
{
    struct timespec t0, t1;
    char key[KVS_KEY_SIZE], val[KVS_VALUE_SIZE];

    snprintf(key, sizeof(key), "bench-key");
    memset(val, 'x', sizeof(val) - 1);
    val[sizeof(val) - 1] = '\0';

    clock_gettime(CLOCK_MONOTONIC, &t0);
    for (long i = 0; i < n; i++)
        do_op(KVS_OP_PUT, key, val, NULL);
    clock_gettime(CLOCK_MONOTONIC, &t1);
    double put_us = ((t1.tv_sec - t0.tv_sec) * 1e9 +
                     (t1.tv_nsec - t0.tv_nsec)) / 1e3 / n;

    clock_gettime(CLOCK_MONOTONIC, &t0);
    for (long i = 0; i < n; i++)
        do_op(KVS_OP_GET, key, NULL, NULL);
    clock_gettime(CLOCK_MONOTONIC, &t1);
    double get_us = ((t1.tv_sec - t0.tv_sec) * 1e9 +
                     (t1.tv_nsec - t0.tv_nsec)) / 1e3 / n;

    printf("%ld round trips: PUT avg %.2f us, GET avg %.2f us\n",
           n, put_us, get_us);
}

static void repl(void)
{
    char line[512];

    printf("commands: put <key> <val> | get <key> | del <key> | "
           "bench <n> | quit\n");

    for (;;) {
        printf("kvs> ");
        fflush(stdout);
        if (!fgets(line, sizeof(line), stdin))
            break;

        char *cmd = strtok(line, " \t\r\n");
        if (!cmd)
            continue;

        struct kvs_response resp;

        if (!strcmp(cmd, "quit") || !strcmp(cmd, "exit"))
            break;

        if (!strcmp(cmd, "put")) {
            char *key = strtok(NULL, " \t\r\n");
            char *val = strtok(NULL, "\r\n");     /* value may hold spaces */
            if (!key || !val || strlen(key) >= KVS_KEY_SIZE ||
                strlen(val) >= KVS_VALUE_SIZE) {
                printf("usage: put <key up to %d chars> <val up to %d chars>\n",
                       KVS_KEY_SIZE - 1, KVS_VALUE_SIZE - 1);
                continue;
            }
            printf("%s\n", status_str(do_op(KVS_OP_PUT, key, val, &resp)));

        } else if (!strcmp(cmd, "get")) {
            char *key = strtok(NULL, " \t\r\n");
            if (!key || strlen(key) >= KVS_KEY_SIZE) {
                printf("usage: get <key>\n");
                continue;
            }
            enum kvs_status st = do_op(KVS_OP_GET, key, NULL, &resp);
            if (st == KVS_ST_OK)
                printf("%.*s\n", KVS_VALUE_SIZE, resp.val);
            else
                printf("%s\n", status_str(st));

        } else if (!strcmp(cmd, "del")) {
            char *key = strtok(NULL, " \t\r\n");
            if (!key || strlen(key) >= KVS_KEY_SIZE) {
                printf("usage: del <key>\n");
                continue;
            }
            printf("%s\n", status_str(do_op(KVS_OP_DEL, key, NULL, &resp)));

        } else if (!strcmp(cmd, "bench")) {
            char *ns = strtok(NULL, " \t\r\n");
            long n = ns ? strtol(ns, NULL, 0) : 1000;
            if (n <= 0)
                n = 1000;
            bench(n);

        } else {
            printf("unknown command '%s'\n", cmd);
        }
    }
}

int main(int argc, char **argv)
{
    if (argc < 2 || argc > 3) {
        fprintf(stderr, "usage: %s <server-addr> [port]\n", argv[0]);
        return EXIT_FAILURE;
    }
    connect_to_server(argv[1], argc == 3 ? argv[2] : KVS_DEFAULT_PORT);
    repl();
    teardown();
    return 0;
}
