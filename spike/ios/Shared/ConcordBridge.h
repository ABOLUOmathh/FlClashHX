#ifndef CONCORD_BRIDGE_H
#define CONCORD_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint32_t worker_threads;
    uint64_t memory_limit;
    uint64_t memory_safety_margin;
    uint32_t mitm;
} ConcordIosOptions;

typedef bool (*ConcordDeliver)(void *context, const uint8_t *data, size_t len);
typedef void (*ConcordRelease)(void *context);

int32_t concord_start(const ConcordIosOptions *options);
void concord_memory_pressure(int32_t level);
uint64_t concord_adopt_fd(int32_t fd);
uint64_t concord_open_callback(ConcordDeliver deliver, void *context, ConcordRelease release);
int32_t concord_send(uint64_t session, const uint8_t *data, size_t len);
void concord_close(uint64_t session);

typedef struct {
    int32_t memlimit_active;
    uint32_t memlimit_active_attr;
    int32_t memlimit_inactive;
    uint32_t memlimit_inactive_attr;
} probe_memlimit_properties_t;

int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags, void *buffer, size_t buffersize);

#endif
