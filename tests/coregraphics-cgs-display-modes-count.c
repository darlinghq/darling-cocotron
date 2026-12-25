// CFLAGS: -framework CoreGraphics
/* Checks CGSGetNumberOfDisplayModes against CGSGetCurrentDisplayMode and
 * CGSGetDisplayModeDescriptionOfLength. Needs a display; without one it prints SKIP and exits 77. */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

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

    CHECK(numModes(display, NULL) == kCGErrorIllegalArgument);

    int sentinel = -7;
    CHECK(numModes(0xdeadbeef, &sentinel) == kCGErrorIllegalArgument && sentinel == -7);
    CHECK(numModes(kCGNullDirectDisplay, &sentinel) == kCGErrorIllegalArgument && sentinel == -7);

    printf(failures ? "FAILED cgs-display-modes-count\n" : "PASS cgs-display-modes-count\n");
    return failures != 0;
}
