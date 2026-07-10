/*
 * hopscotch.h - fixed-slot hopscotch hash table.
 *
 * Open addressing with a neighborhood of HS_HOP_RANGE buckets: every key
 * is guaranteed to live within HS_HOP_RANGE-1 slots of its home bucket,
 * so lookups touch at most HS_HOP_RANGE contiguous cache lines.
 * Inserts find a free slot by linear probing and then "hopscotch" it
 * backwards toward the home bucket by displacing neighborhood entries.
 * The table doubles (rehash) when a displacement chain fails.
 *
 * Keys and values are fixed-size opaque byte blobs (sizes chosen at
 * hs_create time); slots are stored inline in one contiguous allocation.
 * Not thread-safe; the server drives it from a single event loop.
 */
#ifndef HOPSCOTCH_H
#define HOPSCOTCH_H

#include <stddef.h>
#include <stdbool.h>

#define HS_HOP_RANGE 32   /* neighborhood size H (bits in the hop bitmap) */

struct hs_table;

/* initial_capacity is rounded up to a power of two (min 64). */
struct hs_table *hs_create(size_t initial_capacity,
                           size_t key_size, size_t val_size);
void hs_destroy(struct hs_table *t);

/* Insert or update. Returns false only if the table cannot grow. */
bool hs_put(struct hs_table *t, const void *key, const void *val);

/* Copies the value into val_out (may be NULL to just test membership). */
bool hs_get(const struct hs_table *t, const void *key, void *val_out);

bool hs_del(struct hs_table *t, const void *key);

size_t hs_count(const struct hs_table *t);
size_t hs_capacity(const struct hs_table *t);

#endif /* HOPSCOTCH_H */
