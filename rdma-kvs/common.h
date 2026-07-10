/*
 * common.h - wire protocol shared by kvs_server and kvs_client.
 *
 * Transport model ("RDMA WRITE with two-sided semantics"):
 *   Every message is carried by an RDMA_WRITE_WITH_IMM into a buffer the
 *   peer registered and advertised at connection setup. WRITE_WITH_IMM
 *   consumes a posted RECV on the responder and generates a completion
 *   there, so both sides are notified (two-sided) while the payload moves
 *   with RDMA WRITE (zero-copy into the peer's buffer, no SEND/RECV data
 *   path).
 *
 *   client req_buf  --RDMA_WRITE_WITH_IMM-->  server req_buf   (request)
 *   server resp_buf --RDMA_WRITE_WITH_IMM-->  client resp_buf  (response)
 *
 * Buffer addresses and rkeys are exchanged in the rdma_cm private data of
 * the connect / accept messages, so no SEND is ever posted.
 */
#ifndef KVS_COMMON_H
#define KVS_COMMON_H

#include <stdint.h>
#include <endian.h>

#define KVS_KEY_SIZE     32                 /* fixed-size key slot   */
#define KVS_VALUE_SIZE   128                /* fixed-size value slot */
#define KVS_DEFAULT_PORT "7471"

enum kvs_op {
    KVS_OP_GET = 1,
    KVS_OP_PUT = 2,
    KVS_OP_DEL = 3,
};

enum kvs_status {
    KVS_ST_OK          = 0,
    KVS_ST_NOT_FOUND   = 1,
    KVS_ST_NO_SPACE    = 2,
    KVS_ST_BAD_REQUEST = 3,
};

/* Request written by the client into the server's request buffer.
 * Keys and values are fixed-size, zero-padded byte arrays. */
struct kvs_request {
    uint32_t op;                     /* enum kvs_op, host byte order (RC link,
                                        both ends use the same convention;
                                        change to be32 if you mix arches)   */
    char key[KVS_KEY_SIZE];
    char val[KVS_VALUE_SIZE];        /* only meaningful for PUT             */
};

/* Response written by the server into the client's response buffer. */
struct kvs_response {
    uint32_t status;                 /* enum kvs_status                     */
    char val[KVS_VALUE_SIZE];        /* only meaningful for GET + ST_OK     */
};

/* Advertised buffer descriptor, carried in rdma_cm private data.
 * Explicit big-endian so it is safe across heterogeneous hosts. */
struct kvs_mr_info {
    uint64_t addr;                   /* big endian */
    uint32_t rkey;                   /* big endian */
} __attribute__((packed));

static inline void kvs_mr_info_pack(struct kvs_mr_info *m,
                                    uint64_t addr, uint32_t rkey)
{
    m->addr = htobe64(addr);
    m->rkey = htobe32(rkey);
}

static inline void kvs_mr_info_unpack(const struct kvs_mr_info *m,
                                      uint64_t *addr, uint32_t *rkey)
{
    *addr = be64toh(m->addr);
    *rkey = be32toh(m->rkey);
}

#endif /* KVS_COMMON_H */
