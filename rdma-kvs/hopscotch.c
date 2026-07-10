/*
 * hopscotch.c - hopscotch hashing with fixed-size inline slots.
 *
 * Layout: one contiguous array of "slots", each slot is
 *     [ hs_hdr { hop_info, in_use } | key bytes | value bytes ]
 * padded to 8-byte stride. hop_info in slot i is the neighborhood bitmap
 * of *home* bucket i: bit d set means slot (i + d) mod capacity holds an
 * entry whose key hashes to bucket i.
 */
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#include "hopscotch.h"

struct hs_hdr {
    uint32_t hop_info;   /* neighborhood bitmap of this *home* bucket */
    uint8_t  in_use;     /* this physical slot holds an entry         */
};

struct hs_table {
    uint8_t *slots;
    size_t   capacity;   /* power of two, > HS_HOP_RANGE */
    size_t   mask;       /* capacity - 1                  */
    size_t   count;
    size_t   key_size;
    size_t   val_size;
    size_t   stride;     /* bytes per slot, 8-aligned     */
};

/* ---------------------------------------------------------------- helpers */

static inline struct hs_hdr *hdr(const struct hs_table *t, size_t i)
{
    return (struct hs_hdr *)(t->slots + i * t->stride);
}

static inline uint8_t *slot_key(const struct hs_table *t, size_t i)
{
    return t->slots + i * t->stride + sizeof(struct hs_hdr);
}

static inline uint8_t *slot_val(const struct hs_table *t, size_t i)
{
    return slot_key(t, i) + t->key_size;
}

/* FNV-1a over the full fixed-size key blob. */
static uint64_t hash_key(const void *key, size_t len)
{
    const unsigned char *p = key;
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < len; i++) {
        h ^= p[i];
        h *= 1099511628211ULL;
    }
    /* fold the high bits down so masking keeps entropy */
    return h ^ (h >> 32);
}

static size_t round_pow2(size_t v)
{
    size_t p = 64;                 /* minimum, must stay > HS_HOP_RANGE */
    while (p < v)
        p <<= 1;
    return p;
}

/* Find the physical slot holding `key`, scanning only the home bucket's
 * neighborhood bitmap. Returns SIZE_MAX if absent. */
static size_t find_slot(const struct hs_table *t, const void *key,
                        size_t *home_out)
{
    size_t home = hash_key(key, t->key_size) & t->mask;
    uint32_t hop = hdr(t, home)->hop_info;

    if (home_out)
        *home_out = home;

    while (hop) {
        unsigned d = (unsigned)__builtin_ctz(hop);
        size_t idx = (home + d) & t->mask;
        if (hdr(t, idx)->in_use &&
            memcmp(slot_key(t, idx), key, t->key_size) == 0)
            return idx;
        hop &= hop - 1;            /* clear lowest set bit */
    }
    return SIZE_MAX;
}

/* Move the free slot at *free_idx one hop closer to the home bucket by
 * relocating an entry from an earlier neighborhood into it.
 * Classic hopscotch displacement: examine candidate home buckets h in
 * [free-H+1, free-1] (farthest first); any entry of h that currently sits
 * *before* the free slot may legally move into it. */
static bool displace(struct hs_table *t, size_t *free_idx)
{
    size_t f = *free_idx;

    for (size_t off = HS_HOP_RANGE - 1; off >= 1; off--) {
        size_t h = (f - off) & t->mask;
        uint32_t hop = hdr(t, h)->hop_info;
        /* entries of h at distance < off sit before the free slot */
        uint32_t movable = hop & ((1u << off) - 1);
        if (!movable)
            continue;

        unsigned d = (unsigned)__builtin_ctz(movable);
        size_t from = (h + d) & t->mask;

        memcpy(slot_key(t, f), slot_key(t, from), t->key_size);
        memcpy(slot_val(t, f), slot_val(t, from), t->val_size);
        hdr(t, f)->in_use = 1;
        hdr(t, from)->in_use = 0;
        hdr(t, h)->hop_info = (hop & ~(1u << d)) | (1u << off);

        *free_idx = from;
        return true;
    }
    return false;                  /* neighborhood too congested */
}

/* Insert a key known to be absent. Returns false if no slot could be
 * brought into the home neighborhood (caller resizes). */
static bool insert_new(struct hs_table *t, const void *key, const void *val)
{
    size_t home = hash_key(key, t->key_size) & t->mask;

    /* linear probe for the first free physical slot */
    size_t free_idx = home, probed = 0;
    while (probed < t->capacity && hdr(t, free_idx)->in_use) {
        free_idx = (free_idx + 1) & t->mask;
        probed++;
    }
    if (probed == t->capacity)
        return false;              /* completely full */

    /* hopscotch it back until it lies inside the home neighborhood */
    size_t dist = (free_idx - home) & t->mask;
    while (dist >= HS_HOP_RANGE) {
        if (!displace(t, &free_idx))
            return false;
        dist = (free_idx - home) & t->mask;
    }

    memcpy(slot_key(t, free_idx), key, t->key_size);
    memcpy(slot_val(t, free_idx), val, t->val_size);
    hdr(t, free_idx)->in_use = 1;
    hdr(t, home)->hop_info |= 1u << dist;
    t->count++;
    return true;
}

/* Grow by doubling and rehashing. Retries with larger sizes in the
 * (pathological) case the rehash itself hits a congested neighborhood. */
static bool hs_resize(struct hs_table *t)
{
    size_t new_cap = t->capacity * 2;

    for (int attempt = 0; attempt < 4; attempt++, new_cap *= 2) {
        struct hs_table nt = *t;
        nt.capacity = new_cap;
        nt.mask = new_cap - 1;
        nt.count = 0;
        nt.slots = calloc(new_cap, t->stride);
        if (!nt.slots)
            return false;

        bool ok = true;
        for (size_t i = 0; i < t->capacity && ok; i++)
            if (hdr(t, i)->in_use)
                ok = insert_new(&nt, slot_key(t, i), slot_val(t, i));

        if (ok) {
            free(t->slots);
            *t = nt;
            return true;
        }
        free(nt.slots);
    }
    return false;
}

/* ------------------------------------------------------------- public API */

struct hs_table *hs_create(size_t initial_capacity,
                           size_t key_size, size_t val_size)
{
    if (key_size == 0)
        return NULL;

    struct hs_table *t = calloc(1, sizeof(*t));
    if (!t)
        return NULL;

    t->capacity = round_pow2(initial_capacity);
    t->mask     = t->capacity - 1;
    t->key_size = key_size;
    t->val_size = val_size;
    t->stride   = (sizeof(struct hs_hdr) + key_size + val_size + 7) & ~(size_t)7;

    t->slots = calloc(t->capacity, t->stride);
    if (!t->slots) {
        free(t);
        return NULL;
    }
    return t;
}

void hs_destroy(struct hs_table *t)
{
    if (!t)
        return;
    free(t->slots);
    free(t);
}

bool hs_put(struct hs_table *t, const void *key, const void *val)
{
    size_t idx = find_slot(t, key, NULL);
    if (idx != SIZE_MAX) {                       /* update in place */
        memcpy(slot_val(t, idx), val, t->val_size);
        return true;
    }

    /* proactive growth keeps displacement chains short */
    if (t->count >= t->capacity - t->capacity / 8)
        if (!hs_resize(t))
            return false;

    while (!insert_new(t, key, val))
        if (!hs_resize(t))
            return false;
    return true;
}

bool hs_get(const struct hs_table *t, const void *key, void *val_out)
{
    size_t idx = find_slot(t, key, NULL);
    if (idx == SIZE_MAX)
        return false;
    if (val_out)
        memcpy(val_out, slot_val(t, idx), t->val_size);
    return true;
}

bool hs_del(struct hs_table *t, const void *key)
{
    size_t home;
    size_t idx = find_slot(t, key, &home);
    if (idx == SIZE_MAX)
        return false;

    hdr(t, idx)->in_use = 0;
    hdr(t, home)->hop_info &= ~(1u << ((idx - home) & t->mask));
    t->count--;
    return true;
}

size_t hs_count(const struct hs_table *t)    { return t->count; }
size_t hs_capacity(const struct hs_table *t) { return t->capacity; }
