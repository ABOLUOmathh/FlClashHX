#ifndef CONCORD_IOS_H
#define CONCORD_IOS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Same layout as ConcordIosOptions in concord/bins/ios/src/abi.rs: 32 bytes, app at offset 28.
typedef struct {
    uint32_t worker_threads;
    uint64_t memory_limit;
    uint64_t memory_safety_margin;
    uint32_t mitm;
    uint32_t app;
} ConcordIosOptions;

typedef bool (*ConcordDeliver)(void *context, const uint8_t *data, size_t len);
typedef void (*ConcordRelease)(void *context);

int32_t concord_start(const ConcordIosOptions *options);
void concord_memory_pressure(int32_t level);
int32_t concord_watch_notifications(ConcordDeliver deliver, void *context, ConcordRelease release);
uint64_t concord_adopt_fd(int32_t fd);
int32_t concord_listen(const char *path, const char *token);
void concord_listen_stop(void);
int32_t concord_init_dart_api(const void *data);
uint64_t concord_open(int64_t port);
uint64_t concord_open_callback(ConcordDeliver deliver, void *context, ConcordRelease release);
int32_t concord_send(uint64_t session, const uint8_t *data, size_t len);
void concord_close(uint64_t session);

#endif
