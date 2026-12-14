/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// The logical screen (_CGSDisplaySetLogicalSize): the main display of the process is a screen of the size given at (0, 0), centred on
// the real display, while the windows of the process stay windows of the window system. Needs a display (X11 or Wayland). Checks the
// refusals, the display's bounds, pixel size, mode and active display list, the origin that _CGSDisplayGetLogicalOrigin gives, the
// framebuffer block's size, that the pointer is in the screen's space (where the window system lets a program move it), that a screen
// window cannot be set while there is a logical screen, and that the real display comes back.
// Exit code 0 is success, otherwise the number of the failed check.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <CoreGraphics/CGSServerSPI.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

static void spin(double seconds) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

int main(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    CGRect real = CGDisplayBounds(display);
    CHECK(1, real.size.width >= 320 && real.size.height >= 200);
    CGPoint origin;
    CHECK(2, _CGSDisplayGetLogicalOrigin(display, &origin) == kCGErrorNoneAvailable);

    // refused: another display, sizes out of range
    CHECK(3, _CGSDisplaySetLogicalSize(display + 1000, CGSizeMake(320, 200)) == kCGErrorIllegalArgument);
    CHECK(4, _CGSDisplaySetLogicalSize(display, CGSizeMake(0, 200)) == kCGErrorRangeCheck);
    CHECK(5, _CGSDisplaySetLogicalSize(display, CGSizeMake(real.size.width + 1, 200)) == kCGErrorRangeCheck);
    CHECK(6, CGRectEqualToRect(CGDisplayBounds(display), real));

    CHECK(7, _CGSDisplaySetLogicalSize(display, CGSizeMake(320, 200)) == kCGErrorSuccess);
    CGRect bounds = CGDisplayBounds(display);
    CHECK(8, bounds.origin.x == 0 && bounds.origin.y == 0 && bounds.size.width == 320 && bounds.size.height == 200);
    CHECK(9, CGDisplayPixelsWide(display) == 320 && CGDisplayPixelsHigh(display) == 200);
    uint32_t count = 0;
    CHECK(10, CGGetActiveDisplayList(0, NULL, &count) == kCGErrorSuccess && count == 1);
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
    CHECK(11, mode != NULL && CGDisplayModeGetWidth(mode) == 320 && CGDisplayModeGetHeight(mode) == 200);
    CGDisplayModeRelease(mode);

    // centred on the real display
    CHECK(12, _CGSDisplayGetLogicalOrigin(display, &origin) == kCGErrorSuccess);
    CHECK(13, origin.x == real.origin.x + floor((real.size.width - 320) / 2) && origin.y == real.origin.y + floor((real.size.height - 200) / 2));

    // the block is the screen's size
    unsigned char *base = CGDisplayBaseAddress(display);
    CHECK(14, base != NULL && CGDisplayBytesPerRow(display) == 320 * 4);
    CHECK(15, CGDisplayAddressForPosition(display, 319, 199) != NULL && CGDisplayAddressForPosition(display, 320, 0) == NULL);

    // the pointer: a point of the screen is the same point when it is read back
    if (CGWarpMouseCursorPosition(CGPointMake(15, 25)) == kCGErrorSuccess) {
        spin(0.3);
        CGEventRef now = CGEventCreate(NULL);
        CGPoint at = CGEventGetLocation(now);
        CFRelease(now);
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcmp(backend, "wayland") != 0)
            CHECK(16, at.x == 15 && at.y == 25);
    }

    // a screen window and a logical screen exclude each other
    CGSConnectionID cid = CGSMainConnectionID();
    CGRect frame = CGRectMake(40, 60, 320, 200);
    CGSRegionRef region = NULL;
    CGSWindowID wid = 0;
    CHECK(17, CGSNewRegionWithRect(&frame, &region) == kCGErrorSuccess);
    CHECK(18, CGSNewWindow(cid, 0, 0, 0, region, &wid) == kCGErrorSuccess && wid != 0);
    CGSRegionRelease(region);
    CHECK(19, _CGSDisplaySetScreenWindow(display, cid, wid, CGSizeMake(320, 200)) == kCGErrorIllegalArgument);
    CHECK(20, _CGSDisplaySetLogicalSize(display, CGSizeZero) == kCGErrorSuccess);
    CHECK(21, _CGSDisplaySetScreenWindow(display, cid, wid, CGSizeMake(320, 200)) == kCGErrorSuccess);
    CHECK(22, _CGSDisplaySetLogicalSize(display, CGSizeMake(320, 200)) == kCGErrorIllegalArgument);
    CHECK(23, _CGSDisplaySetScreenWindow(display, cid, 0, CGSizeZero) == kCGErrorSuccess);
    CGSReleaseWindow(cid, wid);
    CHECK(24, _CGSDisplaySetLogicalSize(display, CGSizeMake(320, 200)) == kCGErrorSuccess);

    // the real display comes back
    CHECK(25, _CGSDisplaySetLogicalSize(display, CGSizeZero) == kCGErrorSuccess);
    CHECK(26, CGRectEqualToRect(CGDisplayBounds(display), real));
    CHECK(27, _CGSDisplayGetLogicalOrigin(display, &origin) == kCGErrorNoneAvailable);
    printf("PASS\n");
    return 0;
}
