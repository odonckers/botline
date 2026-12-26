#pragma once
#include <stdint.h>
// Main thread. Copy synchronously. Zero means invalid snapshot or closed window.
uint64_t oxi_mac_receive(const char *json);
// UTF-8 byte count excluding terminator, zero on close, UINT64_MAX on error.
uint64_t oxi_mac_take(uint8_t *destination, uint64_t capacity);
