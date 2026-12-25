/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// The screen in a window (_CGSDisplaySetScreenWindow): a window of the process is the main display for it, of the size given,
// at (0, 0); its framebuffer block is that size and is shown in the window; the pointer is in that display's space. Needs a
// display (X11 or Wayland). Then the same screen at scale 2 (_CGSDisplaySetScreenWindowScale) in a window twice its size: the
// display keeps the screen's size, and each pixel of the screen is 2 by 2 pixels of the window. The pointer check needs a window system that can move the pointer (X11); elsewhere it is skipped.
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

static IMP originalDrawImage;
static size_t drawnWidth, drawnHeight;
static CGPoint drawnOrigin;

static CGError recordDrawImage(id window, SEL selector, CGImageRef image, CGPoint origin) {
    drawnWidth = CGImageGetWidth(image);
    drawnHeight = CGImageGetHeight(image);
    drawnOrigin = origin;
    return ((CGError (*)(id, SEL, CGImageRef, CGPoint)) originalDrawImage)(window, selector, image, origin);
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

    // Record what framebuffer presentation gives the retained screen window. Every update is a complete image: a backend may
    // lose pixels outside a partial update while the pointer is grabbed, but the classic screen is one retained surface.
    Method drawImage = class_getInstanceMethod(objc_getClass("CGSWindow"), sel_registerName("drawImage:atPoint:"));
    CHECK(30, drawImage != NULL);
    originalDrawImage = method_setImplementation(drawImage, (IMP) recordDrawImage);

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

    drawnWidth = drawnHeight = 0;
    base[5 * rowBytes + 5 * 4] ^= 0xFF;
    spin(0.5);
    CHECK(31, drawnWidth == 320 && drawnHeight == 200 && drawnOrigin.x == 0 && drawnOrigin.y == 0);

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

    // the displays of the window system come back
    CHECK(19, _CGSDisplaySetScreenWindow(display, cid, 0, CGSizeZero) == kCGErrorSuccess);
    CHECK(20, CGRectEqualToRect(CGDisplayBounds(display), real));
    CHECK(38, _CGSDisplayGetLogicalFrameOffset(display, &offset) == kCGErrorNoneAvailable);
    method_setImplementation(drawImage, originalDrawImage);
    CGSReleaseWindow(cid, wid);
    printf("PASS\n");
    return 0;
}
