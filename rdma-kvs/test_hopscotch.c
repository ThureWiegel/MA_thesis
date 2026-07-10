/*
 * test_hopscotch.c - unit tests for the hopscotch table.
 * Runs without any RDMA hardware: make test_hopscotch && ./test_hopscotch
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>

#include "hopscotch.h"

#define KEY_SZ 32
#define VAL_SZ 128
#define N      100000

static void make_key(char *k, long i)
{
    memset(k, 0, KEY_SZ);
    snprintf(k, KEY_SZ, "key-%ld", i);
}

static void make_val(char *v, long i)
{
    memset(v, 0, VAL_SZ);
    snprintf(v, VAL_SZ, "value-%ld-%ld", i, i * 7919);
}

int main(void)
{
    char key[KEY_SZ], val[VAL_SZ], out[VAL_SZ];

    /* start tiny to exercise resizing under displacement pressure */
    struct hs_table *t = hs_create(64, KEY_SZ, VAL_SZ);
    assert(t);

    /* miss on empty table */
    make_key(key, 0);
    assert(!hs_get(t, key, out));
    assert(!hs_del(t, key));

    /* bulk insert */
    for (long i = 0; i < N; i++) {
        make_key(key, i);
        make_val(val, i);
        assert(hs_put(t, key, val));
    }
    assert(hs_count(t) == N);

    /* everything readable */
    for (long i = 0; i < N; i++) {
        make_key(key, i);
        make_val(val, i);
        assert(hs_get(t, key, out));
        assert(memcmp(out, val, VAL_SZ) == 0);
    }

    /* update half in place, count unchanged */
    for (long i = 0; i < N; i += 2) {
        make_key(key, i);
        make_val(val, i + 1000000);
        assert(hs_put(t, key, val));
    }
    assert(hs_count(t) == N);
    for (long i = 0; i < N; i++) {
        make_key(key, i);
        make_val(val, i % 2 == 0 ? i + 1000000 : i);
        assert(hs_get(t, key, out));
        assert(memcmp(out, val, VAL_SZ) == 0);
    }

    /* delete odd keys */
    for (long i = 1; i < N; i += 2) {
        make_key(key, i);
        assert(hs_del(t, key));
        assert(!hs_del(t, key));           /* double delete fails */
    }
    assert(hs_count(t) == N / 2);
    for (long i = 0; i < N; i++) {
        make_key(key, i);
        assert(hs_get(t, key, NULL) == (i % 2 == 0));
    }

    /* reinsert after delete */
    for (long i = 1; i < N; i += 2) {
        make_key(key, i);
        make_val(val, i + 5);
        assert(hs_put(t, key, val));
    }
    assert(hs_count(t) == N);
    for (long i = 1; i < N; i += 2) {
        make_key(key, i);
        make_val(val, i + 5);
        assert(hs_get(t, key, out));
        assert(memcmp(out, val, VAL_SZ) == 0);
    }

    /* randomized churn against a shadow bitmap */
    static unsigned char shadow[N];
    memset(shadow, 0, sizeof(shadow));
    for (long i = 0; i < N; i++)
        shadow[i] = 1;

    srand(12345);
    for (long op = 0; op < 200000; op++) {
        long i = rand() % N;
        make_key(key, i);
        int action = rand() % 3;
        if (action == 0) {                        /* put */
            make_val(val, i);
            assert(hs_put(t, key, val));
            shadow[i] = 1;
        } else if (action == 1) {                 /* del */
            assert(hs_del(t, key) == (shadow[i] != 0));
            shadow[i] = 0;
        } else {                                  /* get */
            assert(hs_get(t, key, NULL) == (shadow[i] != 0));
        }
    }
    size_t expect = 0;
    for (long i = 0; i < N; i++)
        expect += shadow[i];
    assert(hs_count(t) == expect);

    printf("all hopscotch tests passed (final: %zu keys, capacity %zu)\n",
           hs_count(t), hs_capacity(t));
    hs_destroy(t);
    return 0;
}
