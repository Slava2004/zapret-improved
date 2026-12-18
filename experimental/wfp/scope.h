#ifndef ZI_SCOPE_H
#define ZI_SCOPE_H
#include <stdint.h>

// No pointers, network addresses, PIDs or port numbers in this identity.
// A session must issue a new nonzero policy epoch on every policy change.
typedef struct zi_scope {
    uint64_t epoch, generation, flow, endpoint;
    uint32_t version, protocol;
} zi_scope;

static inline int zi_selected(const zi_scope *s, uint64_t epoch, uint64_t id,
                              uint64_t endpoint, unsigned version, unsigned protocol)
{
    return s && epoch && s->epoch == epoch && s->generation &&
        id && s->flow == id && endpoint && s->endpoint == endpoint &&
        (version == 4 || version == 6) && s->version == version &&
        (protocol == 6 || protocol == 17) && s->protocol == protocol;
}

// Slots belong to WFP flow lifetimes. Caller serializes access, including deletion.
#define ZI_CAPACITY 1024u
typedef struct zi_table {
    zi_scope slots[ZI_CAPACITY];
    uint64_t serial;
} zi_table;

static inline zi_scope *zi_lookup(zi_table *t, uint64_t generation)
{
    zi_scope *s = &t->slots[generation % ZI_CAPACITY];
    return generation && s->generation == generation ? s : 0;
}

static inline uint64_t zi_reserve(zi_table *t, zi_scope key)
{
    unsigned i;
    for (i = 0; i < ZI_CAPACITY && t->serial != UINT64_MAX; ++i) {
        uint64_t next = ++t->serial;
        zi_scope *s = &t->slots[next % ZI_CAPACITY];
        if (s->generation) continue;
        key.generation = next;
        if (!zi_selected(&key,key.epoch,key.flow,key.endpoint,key.version,key.protocol)) return 0;
        *s = key;
        return next;
    }
    return 0;
}

static inline void zi_release(zi_table *t, uint64_t generation)
{
    zi_scope *s = zi_lookup(t,generation);
    if (s) {
        const zi_scope empty = {0};
        *s = empty;
    }
}
#endif
