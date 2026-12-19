/* Copyright (C) 2026 Lubos Dolezel */
/* The window server calls CGSGetCurrentCursorLocation, CGSGetCurrentDisplayMode, CGSGetDisplayBounds,
 * CGSGetDisplayModeDescriptionOfLength and CGSInputButtonState, which Xcode imports. On macOS 26.1 (probe X81) the
 * cursor location equals CGEventGetLocation, the display bounds equal CGDisplayBounds (a zero rectangle with a zero
 * result for an unknown display), the mode description of an 8 bits per channel display starts with the mode number, 15, the width and the height (macOS 10.14.4 and 26.7.3), and
 * with no button down the button state is 0. Needs a display; without one it prints SKIP and exits 77. */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    unsigned (*mainConnection)(void) = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    int (*cursor)(int, CGPoint *) = dlsym(RTLD_DEFAULT, "CGSGetCurrentCursorLocation");
    int (*current)(CGDirectDisplayID, int *) = dlsym(RTLD_DEFAULT, "CGSGetCurrentDisplayMode");
    int (*bounds)(CGDirectDisplayID, CGRect *) = dlsym(RTLD_DEFAULT, "CGSGetDisplayBounds");
    int (*describe)(CGDirectDisplayID, int, void *, int) = dlsym(RTLD_DEFAULT, "CGSGetDisplayModeDescriptionOfLength");
    unsigned (*button)(int) = dlsym(RTLD_DEFAULT, "CGSInputButtonState");
    if (!mainConnection || !cursor || !current || !bounds || !describe || !button) {
        printf("FAILED cgak-cgs-display-cursor: the five functions are not all exported\n");
        return 1;
    }

    CGDirectDisplayID display = CGMainDisplayID();
    CGRect expected = CGDisplayBounds(display);
    if (CGRectIsEmpty(expected)) {
        printf("SKIP cgak-cgs-display-cursor: no display\n");
        return 77;
    }

    CGPoint point = { -7, -7 };
    CHECK(cursor((int) mainConnection(), &point) == 0);
    CGEventRef event = CGEventCreate(NULL);
    CGPoint reported = CGEventGetLocation(event);
    CFRelease(event);
    CHECK(point.x == reported.x && point.y == reported.y);

    CGRect rect = CGRectMake(-1, -1, -1, -1);
    CHECK(bounds(display, &rect) == 0 && CGRectEqualToRect(rect, expected));
    rect = CGRectMake(-1, -1, -1, -1);
    CHECK(bounds(0xdeadbeef, &rect) == 0 && CGRectEqualToRect(rect, CGRectZero));

    int mode = -5;
    CHECK(current(display, &mode) == 0 && mode >= 0);
    uint32_t record[64];
    memset(record, 0xEE, sizeof(record));
    CHECK(describe(display, mode, record, sizeof(record)) == 0);
    CHECK(record[0] == (uint32_t) mode && record[1] == 15);
    CHECK(record[2] > 0);
    CHECK(record[3] > 0);
    CHECK(memcmp((char *) record + 48, "--------RRRRRRRRGGGGGGGGBBBBBBBB", 32) == 0);

    for (int i = 0; i < 3; i++)
        CHECK(button(i) == 0);
    printf(failures ? "FAILED cgak-cgs-display-cursor\n" : "PASS cgak-cgs-display-cursor\n");
    return failures != 0;
}
