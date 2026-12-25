#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <assert.h>
static unsigned frame;
uint64_t oxi_put(uint64_t slot, const uint8_t *p, uint64_t n) {
    if (slot>20 || getenv("OXI_REJECT")) return 0;
    if (slot==20) {
        const char *a = frame==1 ? "Review only · No decision sent" : "Preview";
        assert(strlen(a)==n && !memcmp(a,p,n));
    }
    return 1;
}
uint64_t oxi_next(void) {
    const unsigned events[]={5,9,11,13,15,17,0};
    return getenv("OXI_BAD") ? 99 : events[frame++];
}
