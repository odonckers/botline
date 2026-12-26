#ifndef OXI_LIVE_H
#define OXI_LIVE_H
#include <stdint.h>

// Host implementations, called synchronously on the main thread.
// Copy UTF-8 JSON before returning 1. Return 0 on presentation failure.
uint64_t oxi_live_present(const uint8_t *json, uint64_t len);
// One event, no NUL terminator. Return its length, 0 to quit or UINT64_MAX on error.
uint64_t oxi_live_next(uint8_t *json, uint64_t capacity);
#endif
