#include "Oxi.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char *snapshot;
static unsigned calls;
void oxi_display_utf8(const char *json) {
    calls++;
    if (json && calls == 1) snapshot = strdup(json);
}

int main(void) {
    if (!oxi_display_initial() || blood_last_trap_code() || calls != 1 || !snapshot) return 4;
    puts(snapshot);
    free(snapshot);
    snapshot = NULL;
    calls = 0;
    if (!oxi_snapshot() || blood_last_trap_code() || calls != 1 || !snapshot) return 1;
    if (oxi_mount(0, 0) || blood_last_trap_code()) return 2;
    if (!oxi_route(0, 0) || !oxi_route(0, 1) || oxi_route(0, 2) || oxi_route(999, 0)) return 3;
    puts(snapshot);
    free(snapshot);
    return 0;
}
