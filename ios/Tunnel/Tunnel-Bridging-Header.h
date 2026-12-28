#ifndef TUNNEL_BRIDGING_HEADER_H
#define TUNNEL_BRIDGING_HEADER_H

#include <stddef.h>
#include <stdint.h>

#include "concord_ios.h"

// memorystatus_control is private; layout from xnu bsd/sys/kern_memorystatus.h.
typedef struct {
    int32_t memlimit_active;
    uint32_t memlimit_active_attr;
    int32_t memlimit_inactive;
    uint32_t memlimit_inactive_attr;
} flclash_memlimit_properties_t;

int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags, void *buffer, size_t buffersize);

#endif
