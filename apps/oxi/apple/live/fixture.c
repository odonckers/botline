// Test-only line transport for the exact ABI used by the native host.
#include "live.h"
#include <stdio.h>
uint64_t oxi_live_present(const uint8_t *json, uint64_t len) {
    return fwrite(json, 1, len, stdout) == len && putchar('\n') != EOF && !fflush(stdout);
}
uint64_t oxi_live_next(uint8_t *json, uint64_t capacity) {
    uint64_t n = 0;
    int ch;
    while ((ch = getchar()) != EOF && ch != '\n') {
        if (n == capacity) return UINT64_MAX;
        json[n++] = (uint8_t)ch;
    }
    return ch == EOF && (n || ferror(stdin)) ? UINT64_MAX : n;
}

#ifdef MAC_FIXTURE
#include "mac-host.h"
#include <string.h>
uint64_t oxi_mac_receive(const char *json) {
    return oxi_live_present((const uint8_t *)json, strlen(json));
}
uint64_t oxi_mac_take(uint8_t *json, uint64_t capacity) {
    uint64_t n = oxi_live_next(json, capacity);
    if (n >= capacity) return UINT64_MAX;
    json[n] = 0;
    return n;
}
#endif
