#include "StrataSharedPad.h"
#include <stdlib.h>
#include <string.h>
static void is(int line, bool fine) { if (!fine) { printf("line %d is wrong\n", line); exit(1); } }
#define IS(x) is(__LINE__, (x))
int main(void) {
    char path[] = "/tmp/strata-shared-XXXXXX";
    int file = mkstemp(path); IS(file >= 0); close(file);
    // The game finds nothing before Omni made the file.
    IS(!StrataSharedPadMap(path, false));
    void *omni = StrataSharedPadMap(path, true), *game = StrataSharedPadMap(path, false);
    IS(omni && game);
    uint32_t seen = 0; StrataSharedInput in;
    IS(!StrataSharedPadNext(game, &seen, &in));
    // A tap arrives as down and up, even when both were written before the game looked.
    StrataSharedPadPush(omni, StrataSharedActive | 1u << StrataSharedA, 1, -1, 2, -2);
    StrataSharedPadPush(omni, StrataSharedActive, 0, 0, 0, 0);
    IS(StrataSharedPadNext(game, &seen, &in) && in.buttons == (StrataSharedActive | 1u) && in.lx == 127 && in.ly == -127 && in.rx == 127 && in.ry == -127);
    IS(StrataSharedPadNext(game, &seen, &in) && in.buttons == StrataSharedActive && !in.lx);
    IS(!StrataSharedPadNext(game, &seen, &in));
    // Far behind: the newest states, ending with the last one written.
    for (int i = 0; i < 500; i++) StrataSharedPadPush(omni, (uint32_t)i, 0, 0, 0, 0);
    uint32_t last = 0, n = 0;
    while (StrataSharedPadNext(game, &seen, &in)) { last = in.buttons; n++; }
    IS(last == 499 && n > 0 && n < StrataSharedKept);
    char name[64]; StrataSharedSignal(name, sizeof name, 42); IS(!strcmp(name, "com.strata.shared.42"));
    StrataSharedPadUnmap(omni); StrataSharedPadUnmap(game); unlink(path);
    puts("The floating controller's states arrive in order.");
    return 0;
}
