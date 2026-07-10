# RDMA Key-Value Store (hopscotch backend)

A minimal client/server KVS in C:

- **Transport:** RDMA `WRITE_WITH_IMM` only — RDMA WRITE data movement with
  two-sided notification. No SEND/RECV data path, no one-sided reads.
- **Backend:** hopscotch hash table with fixed-size slots
  (32-byte keys, 128-byte values, neighborhood H = 32).
- **Stack:** `librdmacm` for connection management, `libibverbs` for the
  data path, RC queue pairs. Tested design target: ConnectX-4, RoCE v2.

## Layout

| File | Purpose |
|---|---|
| `common.h` | Wire protocol: request/response structs, MR-info exchange |
| `hopscotch.[ch]` | Fixed-slot hopscotch hash table (standalone, no RDMA deps) |
| `server.c` | Event-loop server, multi-client, shared CQ |
| `client.c` | Interactive client (`put`/`get`/`del`/`bench`) |
| `test_hopscotch.c` | Unit tests for the table, runs on any machine |

## Protocol

All buffer descriptors are exchanged in **rdma_cm private data**, so the
wire never carries a SEND:

```
client                                          server
------                                          ------
rdma_connect(private_data = client resp_buf {addr, rkey})
                     <---- rdma_accept(private_data = server req_buf {addr, rkey})

loop:
  RDMA_WRITE_WITH_IMM(kvs_request) ---->  consumes a zero-SGE RECV
                                          execute on hopscotch table
  consumes zero-SGE RECV <----  RDMA_WRITE_WITH_IMM(kvs_response)
```

`WRITE_WITH_IMM` is what makes the WRITE two-sided: the payload lands
directly in the peer's registered buffer (pure RDMA WRITE), while the
immediate data consumes a pre-posted receive and raises a completion, so
the peer is notified without polling memory. The server keeps a few
zero-length RECVs posted per connection and reposts one per request.

Each connection gets its own request/response buffers; a client issues
one operation at a time (request/response lockstep), so a single slot per
direction suffices. The server is single-threaded: one `poll(2)` loop
over the rdma_cm event channel and one completion channel shared by all
QPs (all QPs share one CQ; `wr_id` carries the connection pointer).

## Hopscotch table

Open addressing where every key is guaranteed to reside within
`H-1 = 31` slots of its home bucket, tracked by a per-bucket 32-bit
neighborhood bitmap. Lookups scan only the bitmap's set bits — bounded,
cache-friendly, no tombstones. Inserts linear-probe for a free slot and
displace it backwards toward the home bucket; if a displacement chain
gets stuck (or load exceeds ~87 %), the table doubles and rehashes.
Deletes clear the slot and its home-bucket bit — O(1), no probe-chain
breakage. Slots are fixed-size and stored inline in one contiguous
allocation.

## Build

Requires `rdma-core` development packages:

```sh
# Debian/Ubuntu
sudo apt install libibverbs-dev librdmacm-dev
make            # builds kvs_server, kvs_client, test_hopscotch
make test       # hashtable unit tests, no RDMA hardware needed
```

## Run

```sh
# server (defaults: bind *, port 7471, initial capacity 4096)
./kvs_server [-b 192.168.1.10] [-p 7471] [-c 65536]

# client
./kvs_client 192.168.1.10 [7471]
kvs> put mykey hello world      # value may contain spaces
OK
kvs> get mykey
hello world
kvs> del mykey
OK
kvs> get mykey
NOT_FOUND
kvs> bench 10000                # PUT/GET round-trip latency
kvs> quit
```

## ConnectX-4 / RoCE v2 notes

- Verify the NIC and its GIDs: `ibv_devinfo`, and `show_gids` (or
  `cat /sys/class/infiniband/mlx5_*/ports/1/gid_attrs/types/*`). You
  want a `RoCE v2` GID for the IP/VLAN you use. `rdma_cm` on mlx5
  selects the RoCE v2 GID matching the resolved source IP by default on
  modern kernels; the default can be inspected/changed with
  `cma_roce_mode -d mlx5_0`.
- RoCE v2 rides on **UDP dst port 4791** — open it in any firewall
  between the hosts, along with the CM traffic.
- The messages here are tiny (≤ 164 B), so PFC/ECN lossless tuning is
  not required for functional testing; for production throughput on a
  lossy fabric, configure ECN (DCQCN is on by default on mlx5) or PFC.
- Both `-b`/server address and the client argument should be the IP
  configured on the ConnectX-4 port (the address determines which
  device and GID `rdma_cm` binds).
- No RDMA hardware handy? The same binaries run over Soft-RoCE:
  `sudo rdma link add rxe0 type rxe netdev eth0`.

## Limitations / possible extensions

- One outstanding request per client (lockstep). For pipelining, extend
  the exchanged MR info to a ring of request/response slots and use the
  immediate data as the slot index.
- `op`/`status` fields are host-endian; make them `be32` if you mix CPU
  architectures across hosts.
- The server assumes all clients arrive on one RDMA device (single PD/CQ);
  multi-HCA servers need per-device resources.
- The hash table itself is not registered for RDMA — clients never access
  it directly (by design: two-sided semantics only), so it can resize
  freely.
