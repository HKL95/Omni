// The floating controller: one controller in Omni that plays whichever game is in front. Each game has its own small file
// in the app group, which both processes map into memory. Plain C, so it can be tested anywhere.
#pragma once
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

/// Bits of `buttons`, in this order. The D-pad's four ways follow the buttons.
enum { StrataSharedA, StrataSharedB, StrataSharedX, StrataSharedY, StrataSharedL1, StrataSharedR1, StrataSharedL2, StrataSharedR2,
       StrataSharedL3, StrataSharedR3, StrataSharedMenu, StrataSharedOptions, StrataSharedUp, StrataSharedDown, StrataSharedLeft, StrataSharedRight };
/// The floating controller is open: the game shows it a controller.
#define StrataSharedActive 0x80000000u

/// Sticks are -127 to 127, up is negative.
typedef struct { uint32_t buttons; int8_t lx, ly, rx, ry; } StrataSharedInput;
/// The last states are all kept, so a short tap is not lost when the game is busy for a moment.
#define StrataSharedKept 64
typedef struct { uint32_t count; StrataSharedInput kept[StrataSharedKept]; } StrataSharedPad;

/// The signal that says there is something new, and the file, for the game with this process number.
static inline void StrataSharedSignal(char *name, size_t size, int pid) { snprintf(name, size, "com.strata.shared.%d", pid); }

static inline void *StrataSharedPadMap(const char *path, bool create) {
    int file = open(path, create ? O_RDWR | O_CREAT : O_RDWR, 0600);
    if (file < 0) return NULL;
    struct stat info;
    bool ready = fstat(file, &info) == 0 && info.st_size >= (off_t)sizeof(StrataSharedPad);
    if (!ready && create) ready = ftruncate(file, sizeof(StrataSharedPad)) == 0;
    void *map = ready ? mmap(NULL, sizeof(StrataSharedPad), PROT_READ | PROT_WRITE, MAP_SHARED, file, 0) : MAP_FAILED;
    close(file);
    return map == MAP_FAILED ? NULL : map;
}
static inline void StrataSharedPadUnmap(void *map) { if (map) munmap(map, sizeof(StrataSharedPad)); }
static inline uint32_t StrataSharedPadCount(const void *map) { return __atomic_load_n(&((const StrataSharedPad *)map)->count, __ATOMIC_ACQUIRE); }
/// Only Omni writes.
static inline void StrataSharedPadPush(void *map, uint32_t buttons, double lx, double ly, double rx, double ry) {
    StrataSharedPad *pad = map;
    double ways[4] = {lx, ly, rx, ry}; int8_t made[4];
    for (int i = 0; i < 4; i++) { double v = ways[i] > 1 ? 1 : ways[i] < -1 ? -1 : ways[i] == ways[i] ? ways[i] : 0; made[i] = (int8_t)(v * 127); }
    uint32_t count = __atomic_load_n(&pad->count, __ATOMIC_RELAXED);
    pad->kept[count % StrataSharedKept] = (StrataSharedInput){buttons, made[0], made[1], made[2], made[3]};
    __atomic_store_n(&pad->count, count + 1, __ATOMIC_RELEASE);
}
/// The next state after the `seen` one, which moves on. False when there is none.
static inline bool StrataSharedPadNext(const void *map, uint32_t *seen, StrataSharedInput *next) {
    const StrataSharedPad *pad = map;
    uint32_t count = StrataSharedPadCount(map);
    if (*seen == count) return false;
    // Far behind, or a new file: only what is still there.
    if (count - *seen > StrataSharedKept - 1) *seen = count > StrataSharedKept - 1 ? count - (StrataSharedKept - 1) : 0;
    *next = pad->kept[*seen % StrataSharedKept];
    *seen += 1;
    return true;
}
