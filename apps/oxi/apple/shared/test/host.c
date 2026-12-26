#include "Oxi.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>

static char *copy;
static unsigned calls;

void oxi_display_utf8(const char *json) {
    ++calls;
    free(copy);
    copy = strdup(json);
}

int main(void) {
    assert(oxi_display_initial());
    assert(!blood_last_trap_code() && calls == 1 && copy);
    assert(strstr(copy, "\"v\":1") && strstr(copy, "\"verified\":false"));
    assert(strstr(copy, "\"items\":[]") && strstr(copy, "\"actions\":[]"));
#ifdef TEST
    assert(oxi_display_test());
    assert(!blood_last_trap_code() && calls == 2 && copy);
    assert(strstr(copy, "\"verified\":true") && strstr(copy, "First"));
    assert(strstr(copy, "Last") && strstr(copy, "Refuse this request"));
    assert(strstr(copy, "\"actions\":[]"));
#endif
    free(copy);
    return 0;
}
