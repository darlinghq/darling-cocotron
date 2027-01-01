/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// The screen in a window (_CGSDisplaySetScreenWindow): a window of the process is the main display for it, of the size given,
// at (0, 0); its framebuffer block is that size and is shown in the window; the pointer is in that display's space. Needs a
// display (X11 or Wayland). Then the same screen at scale 2 (_CGSDisplaySetScreenWindowScale) in a window twice its size: the
// display keeps the screen's size, and each pixel of the screen is 2 by 2 pixels of the window. Then scales that differ across and
// down (_CGSDisplaySetScreenWindowScales) and rows that a converter makes (_CGSDisplaySetFramebufferRowConverter). The pointer check needs a window system that can move the pointer (X11); elsewhere it is skipped.
// Exit code 0 is success, otherwise the number of the failed check.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <CoreGraphics/CGSServerSPI.h>
#include <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

static void spin(double seconds) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

static IMP originalPresentRect;
static CGRect presented;
static int presentedCount;

static void recordPresentRect(id window, SEL selector, CGRect rect) {
    presented = rect;
    presentedCount++;
    ((void (*)(id, SEL, CGRect)) originalPresentRect)(window, selector, rect);
}

// The contents of the window as RGBA, the first row on top
static unsigned char *copyPixels(CGSConnectionID cid, CGSWindowID wid, size_t *width, size_t *height) {
    CGImageRef shown = _CGSWindowCopyContents(cid, wid);
    if (shown == NULL)
        return NULL;
    size_t w = *width = CGImageGetWidth(shown), h = *height = CGImageGetHeight(shown);
    unsigned char *all = calloc(w * h, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef probe = CGBitmapContextCreate(all, w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(probe, CGRectMake(0, 0, w, h), shown);
    CGContextRelease(probe);
    CGColorSpaceRelease(space);
    CGImageRelease(shown);
    return all;
}

// Whether the window shows the white screen with the black block of 20 by 10 at (100, 50) and black pixels at (5, 5) and, if
// more, at (300, 190), each pixel of the screen being across by down pixels of the window; 0, or 1 + the index of the first wrong pixel.
static long wrongPixel(CGSConnectionID cid, CGSWindowID wid, unsigned across, unsigned down, int more) {
    size_t w = 0, h = 0;
    unsigned char *all = copyPixels(cid, wid, &w, &h);
    long wrong = all == NULL || w < 320 * across || h < 200 * down ? 1 : 0;
    for (size_t y = 0; !wrong && y < 200 * down; y++) {
        for (size_t x = 0; !wrong && x < 320 * across; x++) {
            size_t sx = x / across, sy = y / down;
            int black = (sx >= 100 && sx < 120 && sy >= 50 && sy < 60) || (sx == 5 && sy == 5) || (more && sx == 300 && sy == 190);
            const unsigned char *p = all + (y * w + x) * 4;
            for (int c = 0; c < 3; c++)
                if (black ? p[c] >= 0x20 : p[c] <= 0xE0)
                    wrong = 1 + (long) (y * w + x);
        }
    }
    free(all);
    return wrong;
}

// Rows of the block shown in another way than their pixels say: the color goes with the row and the info, white pixels stay white.
static void convertRow(void *info, const void *row, uint32_t y, uint32_t *pixels, uint32_t count) {
    const unsigned char *from = row;
    for (uint32_t x = 0; x < count; x++) {
        unsigned char *p = (unsigned char *) (pixels + x);
        int black = from[(size_t) x / 2 * 4] == 0;
        p[0] = black ? 0 : 0xFF;
        p[1] = black ? (y & 1 ? 0xFF : 0) : 0xFF;
        p[2] = black ? *(unsigned char *) info : 0xFF;
        p[3] = 0xFF;
    }
}

// Whether offset is that of a 320x200 screen, with y up, at the middle of the window at.
static int centredOffset(CGRect at, CGRect real, CGPoint offset) {
    CGFloat x = floor(CGRectGetMidX(at) - 160), y = floor(CGRectGetMidY(at) - 100);
    return offset.x == x - real.origin.x && offset.y == real.origin.y + real.size.height - (y + 200);
}

int main(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    CGRect real = CGDisplayBounds(display);
    CGSConnectionID cid = CGSMainConnectionID();
    CHECK(1, real.size.width >= 320 && real.size.height >= 200);

    // Record what framebuffer presentation shows of the retained screen window. Every update is of the complete window: a backend
    // may lose pixels outside a partial update while the pointer is grabbed, but the classic screen is one retained surface.
    Class backendWindow = objc_getClass("CGSWindowX11");
    const char *backendName = getenv("DARLING_APPKIT_BACKEND");
    if (backendWindow == Nil || (backendName != NULL && strcmp(backendName, "wayland") == 0))
        backendWindow = objc_getClass("CGSWindowWayland");
    Method presentRect = class_getInstanceMethod(backendWindow, sel_registerName("presentRect:"));
    CHECK(30, presentRect != NULL);
    originalPresentRect = method_setImplementation(presentRect, (IMP) recordPresentRect);

    CGRect frame = CGRectMake(40, 60, 320, 200);
    CGSRegionRef region = NULL;
    CGSWindowID wid = 0;
    CHECK(2, CGSNewRegionWithRect(&frame, &region) == kCGErrorSuccess);
    CHECK(3, CGSNewWindow(cid, 0, 0, 0, region, &wid) == kCGErrorSuccess && wid != 0);
    CGSRegionRelease(region);
    CGSOrderWindow(cid, wid, kCGSOrderAbove, 0);
    spin(0.5);

    // refused: another display, a window that is not there, sizes out of range
    CHECK(4, _CGSDisplaySetScreenWindow(display + 1000, cid, wid, CGSizeMake(320, 200)) == kCGErrorIllegalArgument);
    CHECK(5, _CGSDisplaySetScreenWindow(display, cid, wid + 1000, CGSizeMake(320, 200)) == kCGErrorIllegalArgument);
    CHECK(6, _CGSDisplaySetScreenWindow(display, cid, wid, CGSizeMake(0, 200)) == kCGErrorRangeCheck);
    CHECK(7, _CGSDisplaySetScreenWindow(display, cid, wid, CGSizeMake(real.size.width + 1, 200)) == kCGErrorRangeCheck);
    CHECK(8, CGRectEqualToRect(CGDisplayBounds(display), real));

    // the window is the display
    CHECK(9, _CGSDisplaySetScreenWindow(display, cid, wid, CGSizeMake(320, 200)) == kCGErrorSuccess);
    CGRect bounds = CGDisplayBounds(display);
    CHECK(10, bounds.origin.x == 0 && bounds.origin.y == 0 && bounds.size.width == 320 && bounds.size.height == 200);
    CHECK(11, CGDisplayPixelsWide(display) == 320 && CGDisplayPixelsHigh(display) == 200);
    uint32_t count = 0;
    CHECK(12, CGGetActiveDisplayList(0, NULL, &count) == kCGErrorSuccess && count == 1);
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
    CHECK(13, mode != NULL && CGDisplayModeGetWidth(mode) == 320 && CGDisplayModeGetHeight(mode) == 200);
    CGDisplayModeRelease(mode);

    // the block is the screen's size and what is written into it shows in the window
    unsigned char *base = CGDisplayBaseAddress(display);
    size_t rowBytes = CGDisplayBytesPerRow(display);
    CHECK(14, base != NULL && rowBytes == 320 * 4);
    memset(base, 0xFF, rowBytes * 200);
    for (int y = 50; y < 60; y++)
        memset(base + y * rowBytes + 100 * 4, 0, 20 * 4);   // a black block at (100, 50), 20 by 10
    spin(0.5);
    CGImageRef shown = _CGSWindowCopyContents(cid, wid);
    CHECK(15, shown != NULL && CGImageGetWidth(shown) >= 320 && CGImageGetHeight(shown) >= 200);
    size_t iw = CGImageGetWidth(shown), ih = CGImageGetHeight(shown);
    unsigned char *all = calloc(iw * ih, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef probe = CGBitmapContextCreate(all, iw, ih, 8, iw * 4, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(probe, CGRectMake(0, 0, iw, ih), shown);   // the first row of the memory is the top of the image
    CGContextRelease(probe);
    CGColorSpaceRelease(space);
    CGImageRelease(shown);
    unsigned char pixels[8];
    memcpy(pixels, all + (55 * iw + 105) * 4, 4);   // in the block
    memcpy(pixels + 4, all + (5 * iw + 5) * 4, 4);  // outside it
    free(all);
    CHECK(16, pixels[0] < 0x20 && pixels[1] < 0x20 && pixels[2] < 0x20);
    CHECK(17, pixels[4] > 0xE0 && pixels[5] > 0xE0 && pixels[6] > 0xE0);

    presentedCount = 0;
    memset(base + 5 * rowBytes + 5 * 4, 0, 4);
    spin(0.5);
    CHECK(31, presentedCount > 0 && presented.origin.x == 0 && presented.origin.y == 0 && presented.size.width >= 320 &&
                  presented.size.height >= 200);
    CHECK(39, wrongPixel(cid, wid, 1, 1, 0) == 0);     // the one pixel changed and the rest is what it was

    // the other windows of the process are placed from the middle of the window: the offset for frames with y up
    CGPoint offset = CGPointZero;
    CGRect at;
    CHECK(32, CGSGetWindowBounds(cid, wid, &at) == kCGErrorSuccess);
    CHECK(33, _CGSDisplayGetLogicalFrameOffset(display, &offset) == kCGErrorSuccess);
    CHECK(34, centredOffset(at, real, offset));

    // the pointer: a point of the screen is the same point when it is read back
    if (CGWarpMouseCursorPosition(CGPointMake(15, 25)) == kCGErrorSuccess) {
        spin(0.3);
        CGEventRef now = CGEventCreate(NULL);
        CGPoint at = CGEventGetLocation(now);
        CFRelease(now);
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcmp(backend, "wayland") != 0)
            CHECK(18, at.x == 15 && at.y == 25);
    }

    // scale 2: the window is twice the screen's size, the display stays the screen's
    CHECK(21, _CGSDisplaySetScreenWindowScale(display, 0) == kCGErrorRangeCheck);
    CHECK(22, _CGSDisplaySetScreenWindowScale(display, 8) == kCGErrorRangeCheck || real.size.width >= 320 * 8);
    CGRect doubled = CGRectMake(40, 60, 640, 400);
    CHECK(23, CGSNewRegionWithRect(&doubled, &region) == kCGErrorSuccess && CGSSetWindowShape(cid, wid, 0, 0, region) == kCGErrorSuccess);
    CGSRegionRelease(region);
    CHECK(24, _CGSDisplaySetScreenWindowScale(display, 2) == kCGErrorSuccess);
    CHECK(25, CGDisplayPixelsWide(display) == 320 && CGDisplayPixelsHigh(display) == 200);
    spin(0.5);
    CHECK(40, wrongPixel(cid, wid, 2, 2, 0) == 0);     // all of the screen is drawn again at the new scale
    memset(base + 190 * rowBytes + 300 * 4, 0, 4);
    spin(0.5);
    CHECK(41, wrongPixel(cid, wid, 2, 2, 1) == 0);
    // the screen is then in the middle of the window, at its own size
    CHECK(35, CGSGetWindowBounds(cid, wid, &at) == kCGErrorSuccess);
    CHECK(36, _CGSDisplayGetLogicalFrameOffset(display, &offset) == kCGErrorSuccess);
    CHECK(37, centredOffset(at, real, offset));
    shown = _CGSWindowCopyContents(cid, wid);
    CHECK(26, shown != NULL && CGImageGetWidth(shown) >= 640 && CGImageGetHeight(shown) >= 400);
    iw = CGImageGetWidth(shown);
    ih = CGImageGetHeight(shown);
    all = calloc(iw * ih, 4);
    space = CGColorSpaceCreateDeviceRGB();
    probe = CGBitmapContextCreate(all, iw, ih, 8, iw * 4, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(probe, CGRectMake(0, 0, iw, ih), shown);
    CGContextRelease(probe);
    CGColorSpaceRelease(space);
    CGImageRelease(shown);
    memcpy(pixels, all + (2 * 59 * iw + 2 * 119 + 1) * 4, 4);   // the last pixel of the block, scaled
    memcpy(pixels + 4, all + (2 * 61 * iw + 2 * 121) * 4, 4);   // just past it
    free(all);
    CHECK(27, pixels[0] < 0x20 && pixels[1] < 0x20 && pixels[2] < 0x20);
    CHECK(28, pixels[4] > 0xE0 && pixels[5] > 0xE0 && pixels[6] > 0xE0);
    if (CGWarpMouseCursorPosition(CGPointMake(15, 25)) == kCGErrorSuccess) {
        spin(0.3);
        CGEventRef now = CGEventCreate(NULL);
        CGPoint at = CGEventGetLocation(now);
        CFRelease(now);
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcmp(backend, "wayland") != 0)
            CHECK(29, at.x == 15 && at.y == 25);
    }

    // pixels that are twice as wide as high, then twice as high as wide
    CHECK(50, _CGSDisplaySetScreenWindowScales(display, 2, 0) == kCGErrorRangeCheck && _CGSDisplaySetScreenWindowScales(display, 9, 1) == kCGErrorRangeCheck);
    CHECK(51, _CGSDisplaySetScreenWindowScales(display, 2, 1) == kCGErrorSuccess);
    spin(0.5);
    CHECK(52, wrongPixel(cid, wid, 2, 1, 1) == 0);
    CHECK(53, _CGSDisplaySetScreenWindowScales(display, 1, 2) == kCGErrorSuccess);
    memset(base + 190 * rowBytes + 300 * 4, 0xFF, 4);
    spin(0.5);
    CHECK(54, wrongPixel(cid, wid, 1, 2, 0) == 0);
    if (CGWarpMouseCursorPosition(CGPointMake(15, 25)) == kCGErrorSuccess) {
        spin(0.3);
        CGEventRef now = CGEventCreate(NULL);
        CGPoint at = CGEventGetLocation(now);
        CFRelease(now);
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcmp(backend, "wayland") != 0)
            CHECK(55, at.x == 15 && at.y == 25);
    }

    // rows that the layer above converts, and the same again after what they depend on changed
    unsigned char red = 0;
    CHECK(56, _CGSDisplaySetScreenWindowScales(display, 2, 2) == kCGErrorSuccess);
    CHECK(57, _CGSDisplaySetFramebufferRowConverter(display, convertRow, &red) == kCGErrorSuccess);
    for (int pass = 0; pass < 2; pass++) {
        spin(0.5);
        all = copyPixels(cid, wid, &iw, &ih);
        CHECK(58, all != NULL && iw >= 640 && ih >= 400);
        const unsigned char *even = all + (2 * 52 * iw + 2 * 105) * 4, *odd = all + (2 * 53 * iw + 2 * 105) * 4, *white = all + (2 * 70 * iw + 60) * 4;
        CHECK(59 + pass, (pass ? even[0] > 0xE0 : even[0] < 0x20) && even[1] < 0x20 && odd[1] > 0xE0 && odd[2] < 0x20 && white[1] > 0xE0);
        CHECK(61, memcmp(all + (2 * 53 + 1) * iw * 4, all + 2 * 53 * iw * 4, 640 * 4) == 0);
        free(all);
        red = 0xFF;
        CHECK(62, _CGSDisplaySetFramebufferRowConverter(display, convertRow, &red) == kCGErrorSuccess);
    }
    CHECK(63, _CGSDisplaySetFramebufferRowConverter(display, NULL, NULL) == kCGErrorSuccess);
    spin(0.5);
    CHECK(64, wrongPixel(cid, wid, 2, 2, 0) == 0);

    // the displays of the window system come back
    CHECK(19, _CGSDisplaySetScreenWindow(display, cid, 0, CGSizeZero) == kCGErrorSuccess);
    CHECK(20, CGRectEqualToRect(CGDisplayBounds(display), real));
    CHECK(38, _CGSDisplayGetLogicalFrameOffset(display, &offset) == kCGErrorNoneAvailable);
    method_setImplementation(presentRect, originalPresentRect);
    CGSReleaseWindow(cid, wid);
    printf("PASS\n");
    return 0;
}
