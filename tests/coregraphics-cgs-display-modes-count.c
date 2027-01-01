// CFLAGS: -framework CoreGraphics
/* Checks CGSGetNumberOfDisplayModes against CGSGetCurrentDisplayMode and
 * CGSGetDisplayModeDescriptionOfLength, and the resolution in pixels per inch at words 10 and 11 and the pixels
 * per point at word 52 of each mode's description. Needs a display; without one it prints SKIP and exits 77. */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static float scaleOf(const uint32_t *record) {
    float scale;
    memcpy(&scale, record + 52, sizeof(scale));
    return scale;
}

int main(void) {
    int (*numModes)(CGDirectDisplayID, int *) = dlsym(RTLD_DEFAULT, "CGSGetNumberOfDisplayModes");
    int (*currentMode)(CGDirectDisplayID, int *) = dlsym(RTLD_DEFAULT, "CGSGetCurrentDisplayMode");
    int (*describe)(CGDirectDisplayID, int, void *, int) = dlsym(RTLD_DEFAULT, "CGSGetDisplayModeDescriptionOfLength");
    if (!numModes || !currentMode || !describe) {
        printf("FAILED cgs-display-modes-count: required functions are not all exported\n");
        return 1;
    }

    CGDirectDisplayID display = CGMainDisplayID();
    if (CGRectIsEmpty(CGDisplayBounds(display))) {
        printf("SKIP cgs-display-modes-count: no display\n");
        return 77;
    }

    int count = -7;
    CHECK(numModes(display, &count) == kCGErrorSuccess && count > 0);

    int current = -5;
    CHECK(currentMode(display, &current) == kCGErrorSuccess && current >= 0 && current < count);

    uint32_t record[64];
    memset(record, 0xEE, sizeof(record));
    CHECK(describe(display, count - 1, record, sizeof(record)) == kCGErrorSuccess);
    CHECK(record[0] == (uint32_t) (count - 1));

    CHECK(describe(display, count, record, sizeof(record)) == kCGErrorIllegalArgument);

    uint32_t narrowest = UINT32_MAX, widest = 0, lowest = 0, highest = 0;
    for (int i = 0; i < count; i++) {
        memset(record, 0, sizeof(record));
        CHECK(describe(display, i, record, sizeof(record)) == kCGErrorSuccess);
        CHECK(record[10] != 0 && record[11] != 0);
        CHECK(scaleOf(record) >= 1);
        // the resolution is the mode's own, not the current one's
        if (record[2] <= narrowest) { narrowest = record[2]; lowest = record[10]; }
        if (record[2] >= widest) { widest = record[2]; highest = record[10]; }
    }

    CHECK(widest < narrowest * 2 || highest > lowest);

    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
    CGSize size = CGDisplayScreenSize(display);
    CHECK(mode != NULL && size.width > 0 && size.height > 0);
    if (mode != NULL && size.width > 0 && size.height > 0) {
        CHECK(describe(display, current, record, sizeof(record)) == kCGErrorSuccess);
        size_t wide = CGDisplayModeGetPixelWidth(mode), high = CGDisplayModeGetPixelHeight(mode);
        if (((double) wide - (double) high) * (size.width - size.height) < 0) // a turned display
            size = CGSizeMake(size.height, size.width);
        CHECK(record[10] == (uint32_t) ceil(wide * 25.4 / size.width - 1e-6));
        CHECK(record[11] == (uint32_t) ceil(high * 25.4 / size.height - 1e-6));
        CHECK(scaleOf(record) == (float) wide / CGDisplayModeGetWidth(mode));
        memset(record, 0xEE, sizeof(record));
        CHECK(describe(display, current, record, 211) == kCGErrorSuccess && record[52] == 0xEEEEEEEE); // no part of it
    }
    CGDisplayModeRelease(mode);

    CHECK(numModes(display, NULL) == kCGErrorIllegalArgument);

    int sentinel = -7;
    CHECK(numModes(0xdeadbeef, &sentinel) == kCGErrorIllegalArgument && sentinel == -7);
    CHECK(numModes(kCGNullDirectDisplay, &sentinel) == kCGErrorIllegalArgument && sentinel == -7);

    printf(failures ? "FAILED cgs-display-modes-count\n" : "PASS cgs-display-modes-count\n");
    return failures != 0;
}
