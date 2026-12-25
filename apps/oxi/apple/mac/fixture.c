#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <assert.h>
static unsigned frame;
uint64_t oxi_put(uint64_t slot, const uint8_t *p, uint64_t n) {
    if (slot>28 || getenv("OXI_REJECT")) return 0;
    if (slot==20) {
        const char *a = frame==1 ? "Review only · No decision sent" : "Preview";
        assert((strlen(a)==n && !memcmp(a,p,n)) || (n==9 && !memcmp(p,"Read only",9)));
    }
    return 1;
}
uint64_t oxi_next(void) {
    const unsigned events[]={5,9,11,13,15,17,0};
    return getenv("OXI_BAD") ? 99 : events[frame++];
}
uint64_t oxi_row(uint64_t kind, uint64_t id, uint64_t parent, const uint8_t *p, uint64_t n) {
    static uint64_t seen[32];
    if (!kind || kind>8 || !id || id>=32 || seen[id] || parent>=32 ||
        (parent && !seen[parent]) || !p || !n) return 0;
    seen[id]=kind;
    return 1;
}
void oxi_display_utf8(const char *json) {
    assert(json && *json);
}
