/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// Switching the framebuffer depth with the display mode (CGDisplaySwitchToMode with BitsPerPixel 16 and 32), for a program
// linked against an SDK before 10.6 (build with -Wl,-sdk_version,10.5; a later SDK gets no such block, and with -DDEFAULT_SDK
// the test checks that it cannot switch to 16). A depth-only switch of the current size is not a no-op, the switch and the
// readers of the depth (CGDisplayCurrentMode, CGDisplayBitsPerPixel, CGDisplayBytesPerRow) agree, the block keeps its address,
// CGDisplayRelease and CGReleaseAllDisplays put the depth back, and a depth that does not fit the caller's memory is refused
// with nothing changed. Needs a display. Checks 52-56 switch to a listed size larger than the current one (the block must
// be replaced) and are skipped when there is none; CG_DEPTH_TEST_REQUIRE_SECOND_SIZE=1 makes that a failure. Plain Xvfb lists
// one mode: start x11-add-modes.c with X11_ADD_MODES_START=800x480 and the modes 1024x600 800x480 on an Xvfb of 1280x720 or more.
// Checks 87-92 run first and switch to a listed mode at its own BitsPerPixel, which keeps the depth whatever the screen's;
// CG_DEPTH_TEST_LISTED_ONLY=1 stops after them, for a depth-30 or depth-16 Xvfb screen where the 32-bit checks do not apply.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern CGError _CGSDisplaySetFramebufferDepth(CGDirectDisplayID display, uint32_t bitsPerPixel);
extern CGError _CGSDisplaySetFramebufferMemory(CGDirectDisplayID display, void *memory, size_t length);

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

static int gSetMode;
static int gRequireSecondSize;

static void reconfigured(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *info) {
    if (flags & kCGDisplaySetModeFlag)
        gSetMode++;
}

static CGError switchDepth(CGDirectDisplayID display, int bits) {
    CFMutableDictionaryRef mode = CFDictionaryCreateMutableCopy(NULL, 0, CGDisplayCurrentMode(display));
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberIntType, &bits);
    CFDictionarySetValue(mode, kCGDisplayBitsPerPixel, number);
    CGError error = CGDisplaySwitchToMode(display, mode);
    CFRelease(number);
    CFRelease(mode);
    return error;
}

// The largest listed mode that is bigger than the current one (so the block the process has is too small for it), with its
// size, or NULL.
static CFDictionaryRef largerMode(CGDirectDisplayID display, int *w, int *h) {
    CFArrayRef modes = CGDisplayAvailableModes(display);
    CFDictionaryRef best = NULL;
    long bestArea = (long) CGDisplayPixelsWide(display) * (long) CGDisplayPixelsHigh(display);
    for (CFIndex i = 0; modes != NULL && i < CFArrayGetCount(modes); i++) {
        CFDictionaryRef mode = CFArrayGetValueAtIndex(modes, i);
        int mw = 0, mh = 0;
        CFNumberGetValue(CFDictionaryGetValue(mode, kCGDisplayWidth), kCFNumberIntType, &mw);
        CFNumberGetValue(CFDictionaryGetValue(mode, kCGDisplayHeight), kCFNumberIntType, &mh);
        if ((long) mw * mh > bestArea) {
            bestArea = (long) mw * mh;
            best = mode;
            *w = mw;
            *h = mh;
        }
    }
    return best;
}

static int currentModeBits(CGDirectDisplayID display, CFStringRef key) {
    int value = 0;
    CFNumberRef number = CFDictionaryGetValue(CGDisplayCurrentMode(display), key);
    if (number != NULL)
        CFNumberGetValue(number, kCFNumberIntType, &value);
    return value;
}

int main(void) {
    gRequireSecondSize = getenv("CG_DEPTH_TEST_REQUIRE_SECOND_SIZE") != NULL;
    CGDirectDisplayID display = CGMainDisplayID();
    // A listed mode at its own depth is a keep, whatever depth the screen has; this runs first so a size change is undone
    // before the framebuffer block is fetched.
    CFDictionaryRef currentMode = CFDictionaryCreateCopy(NULL, CGDisplayCurrentMode(display));
    size_t bitsBefore = CGDisplayBitsPerPixel(display);
    size_t wideBefore = CGDisplayPixelsWide(display), highBefore = CGDisplayPixelsHigh(display);
    CHECK(87, CGDisplaySwitchToMode(display, currentMode) == kCGErrorSuccess);
    CHECK(88, CGDisplayBitsPerPixel(display) == bitsBefore);
    CFArrayRef listedModes = CGDisplayAvailableModes(display);
    CHECK(89, listedModes != NULL && CFArrayGetCount(listedModes) > 0);
    CHECK(90, CGDisplaySwitchToMode(display, CFArrayGetValueAtIndex(listedModes, 0)) == kCGErrorSuccess);
    CHECK(91, CGDisplayBitsPerPixel(display) == bitsBefore);
    CHECK(92, CGDisplaySwitchToMode(display, currentMode) == kCGErrorSuccess && CGDisplayPixelsWide(display) == wideBefore &&
              CGDisplayPixelsHigh(display) == highBefore);
    CFRelease(currentMode);
    if (getenv("CG_DEPTH_TEST_LISTED_ONLY") != NULL)
        return 0;
    size_t width = CGDisplayPixelsWide(display), height = CGDisplayPixelsHigh(display);
    unsigned char *base = CGDisplayBaseAddress(display);
    CHECK(1, base != NULL);
    CHECK(2, CGDisplayBitsPerPixel(display) == 32);
    CHECK(3, CGDisplayRegisterReconfigurationCallback(reconfigured, NULL) == kCGErrorSuccess);
#ifdef DEFAULT_SDK
    CHECK(4, switchDepth(display, 16) == kCGErrorFailure);
    CHECK(5, CGDisplayBitsPerPixel(display) == 32);
    return 0;
#endif
    // Only 32 and 16 bits can be switched to.
    CHECK(6, switchDepth(display, 8) == kCGErrorFailure);
    CHECK(7, switchDepth(display, 24 + 7) == kCGErrorFailure);
    CHECK(8, CGDisplayBitsPerPixel(display) == 32 && gSetMode == 0);

    // The size is the current one, so this is a switch of the depth alone.
    CHECK(9, switchDepth(display, 16) == kCGErrorSuccess);
    CHECK(10, gSetMode == 1);
    CHECK(11, CGDisplayBitsPerPixel(display) == 16);
    CHECK(12, CGDisplayBytesPerRow(display) == width * 2);
    CHECK(13, currentModeBits(display, kCGDisplayBitsPerPixel) == 16);
    CHECK(14, currentModeBits(display, kCGDisplayBitsPerSample) == 5);
    CHECK(15, currentModeBits(display, kCGDisplayBytesPerRow) == (int) (width * 2));
    CHECK(16, CGDisplayPixelsWide(display) == width && CGDisplayPixelsHigh(display) == height);
    CHECK(17, CGDisplayBaseAddress(display) == base);
    memset(base, 0x5a, height * width * 2);

    CHECK(18, switchDepth(display, 32) == kCGErrorSuccess);
    CHECK(19, CGDisplayBitsPerPixel(display) == 32 && CGDisplayBytesPerRow(display) == width * 4);
    CHECK(20, CGDisplayBaseAddress(display) == base && gSetMode == 2);

    // A release, or releasing every display, puts the depth back.
    CHECK(21, switchDepth(display, 16) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 16);
    CHECK(22, CGDisplayRelease(display) == kCGErrorSuccess);
    CHECK(23, CGDisplayBitsPerPixel(display) == 32 && currentModeBits(display, kCGDisplayBytesPerRow) == (int) (width * 4));
    CHECK(24, switchDepth(display, 16) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 16);
    CHECK(25, CGReleaseAllDisplays() == kCGErrorSuccess);
    CHECK(26, CGDisplayBitsPerPixel(display) == 32);

    // 24 bits is accepted as the display's own 32 (the legacy list reports 32 for 24).
    CHECK(40, switchDepth(display, 16) == kCGErrorSuccess && switchDepth(display, 24) == kCGErrorSuccess);
    CHECK(41, CGDisplayBitsPerPixel(display) == 32);

    // CGDisplaySetDisplayMode takes the same depth. A CGDisplayModeRef is a dictionary here; its depth key is "Depth".
    CGDisplayModeRef ref = CGDisplayCopyDisplayMode(display);
    CHECK(42, ref != NULL);
    CFMutableDictionaryRef edited = CFDictionaryCreateMutableCopy(NULL, 0, (CFDictionaryRef) ref);
    int sixteen = 16;
    CFNumberRef sixteenNumber = CFNumberCreate(NULL, kCFNumberIntType, &sixteen);
    CFDictionarySetValue(edited, CFSTR("Depth"), sixteenNumber);
    CHECK(43, CGDisplaySetDisplayMode(display, (CGDisplayModeRef) edited, NULL) == kCGErrorSuccess);
    CHECK(44, CGDisplayBitsPerPixel(display) == 16);
    CHECK(45, CGDisplayRelease(display) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 32);
    CFRelease(sixteenNumber);
    CFRelease(edited);
    CGDisplayModeRelease(ref);

    // A depth QuickDraw's SetDepth chose stays through a switch to a 32-bit mode; one an earlier switch chose does not.
    CHECK(46, _CGSDisplaySetFramebufferDepth(display, 8) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 8);
    CHECK(47, switchDepth(display, 32) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 8);
    CHECK(48, switchDepth(display, 16) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 16);
    CHECK(49, switchDepth(display, 32) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 32);
    CHECK(50, CGDisplayRelease(display) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 8);
    CHECK(51, _CGSDisplaySetFramebufferDepth(display, 0) == kCGErrorSuccess);

    // Invalid display IDs must not consume permanent gFramebuffers slots.
    for (int i = 0; i < 20; i++)
        CHECK(93, _CGSDisplaySetFramebufferDepth(0x7fffff01, 16) == kCGErrorIllegalArgument);
    CHECK(94, _CGSDisplaySetFramebufferDepth(display, 16) == kCGErrorSuccess && _CGSDisplaySetFramebufferDepth(display, 0) == kCGErrorSuccess);

    // The block and the rows follow the size the display will have, not the one it has. Needs a listed size larger than the
    // current one, so the block must be replaced: tests/x11-add-modes.c with X11_ADD_MODES_START set to a smaller size.
    int otherWidth = 0, otherHeight = 0;
    CFDictionaryRef listed = largerMode(display, &otherWidth, &otherHeight);
    if (listed == NULL) {
        printf("%s checks 52-56: the display lists no size larger than the current one\n", gRequireSecondSize ? "FAIL" : "SKIP");
        if (gRequireSecondSize)
            return 52;
    } else {
        // The listed mode itself: a dictionary edited in one size key names no mode (the pixel size keys would still be the old).
        CFMutableDictionaryRef target = CFDictionaryCreateMutableCopy(NULL, 0, listed);
        int bits = 16;
        CFNumberRef bitsNumber = CFNumberCreate(NULL, kCFNumberIntType, &bits);
        CFDictionarySetValue(target, kCGDisplayBitsPerPixel, bitsNumber);
        CHECK(52, CGDisplaySwitchToMode(display, target) == kCGErrorSuccess);
        CHECK(53, (int) CGDisplayPixelsWide(display) == otherWidth && CGDisplayBitsPerPixel(display) == 16);
        CHECK(54, CGDisplayBytesPerRow(display) == (size_t) otherWidth * 2 && CGDisplayBaseAddress(display) != NULL);
        memset(CGDisplayBaseAddress(display), 0x5a, (size_t) otherWidth * otherHeight * 2);
        CHECK(55, CGDisplayRelease(display) == kCGErrorSuccess);
        CHECK(56, CGDisplayPixelsWide(display) == width && CGDisplayBitsPerPixel(display) == 32);
        CFRelease(target);
        CFRelease(bitsNumber);
    }

    // Memory of the caller that cannot hold the rows of 16 bits: refused, and neither the depth nor the size changes.
    size_t length = width * height * 2;
    void *memory = calloc(1, length);
    CHECK(27, memory != NULL);
    CHECK(28, _CGSDisplaySetFramebufferMemory(display, memory, length - 1) == kCGErrorSuccess);
    int before = gSetMode;
    CHECK(29, switchDepth(display, 16) == kCGErrorFailure);
    CHECK(30, CGDisplayBitsPerPixel(display) == 32 && CGDisplayPixelsWide(display) == width && gSetMode == before);
    CHECK(31, _CGSDisplaySetFramebufferMemory(display, memory, length) == kCGErrorSuccess);
    CHECK(32, switchDepth(display, 16) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 16);
    CHECK(33, CGDisplayBaseAddress(display) == memory);
    CHECK(34, CGDisplayRelease(display) == kCGErrorSuccess && CGDisplayBitsPerPixel(display) == 32);
    // The caller's memory is too small for 32 bits, so the block reads as absent, as before the switch.
    CHECK(57, CGDisplayBaseAddress(display) == NULL);
    return 0;
}
