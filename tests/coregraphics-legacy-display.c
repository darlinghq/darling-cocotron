/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// The legacy CGDisplay calls of CGDirectDisplay.h: mode dictionaries, best
// mode lookup, framebuffer queries, beam position and palette support.
// Needs a display (run on the X server of the guest). Expected values
// were observed on Mac OS X 10.14.4 (i386 and x86_64). Exit code 0 is success,
// otherwise the number of the failed check. Set CG_TEST_NO_FRAMEBUFFER_ACCESS
// to skip reading and writing through CGDisplayBaseAddress (on a real Mac the
// address need not be mapped for the process).
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// (CoreGraphics SPI) a count that changes when the framebuffer was written into, 0 when the system cannot tell
extern uint64_t _CGSDisplayFramebufferWrites(CGDirectDisplayID display);

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

static long number(CFDictionaryRef dict, CFStringRef key, int *found) {
    CFNumberRef value = dict ? CFDictionaryGetValue(dict, key) : NULL;
    long result = 0;
    *found = value && CFGetTypeID(value) == CFNumberGetTypeID() &&
             CFNumberGetValue(value, kCFNumberLongType, &result);
    return result;
}

int main(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    if (display == kCGNullDirectDisplay) {
        printf("no display\n");
        return 2;
    }
    int found;

    // kCGDirectMainDisplay stands for the main display.
    CHECK(1, kCGDirectMainDisplay == display);

    // The current mode and the list of modes carry the documented keys.
    CFDictionaryRef current = CGDisplayCurrentMode(display);
    CHECK(2, current != NULL);
    long width = number(current, kCGDisplayWidth, &found);
    CHECK(3, found && width > 0 && (size_t) width == CGDisplayPixelsWide(display));
    long height = number(current, kCGDisplayHeight, &found);
    CHECK(4, found && height > 0 && (size_t) height == CGDisplayPixelsHigh(display));
    long bpp = number(current, kCGDisplayBitsPerPixel, &found);
    CHECK(5, found && (bpp == 32 || bpp == 16 || bpp == 8));
    long samples = number(current, kCGDisplaySamplesPerPixel, &found);
    CHECK(6, found && samples == (bpp > 8 ? 3 : 1));
    long perSample = number(current, kCGDisplayBitsPerSample, &found);
    CHECK(7, found && perSample == (bpp >= 24 ? 8 : (bpp == 16 ? 5 : 8)));
    long rate = number(current, kCGDisplayRefreshRate, &found);
    CHECK(8, found && rate >= 0);
    long bytesPerRow = number(current, kCGDisplayBytesPerRow, &found);
    CHECK(9, found && bytesPerRow > 0 && (size_t) bytesPerRow == CGDisplayBytesPerRow(display));
    CHECK(10, CGDisplayBitsPerPixel(display) == (size_t) bpp && CGDisplaySamplesPerPixel(display) == (size_t) samples &&
              CGDisplayBitsPerSample(display) == (size_t) perSample);
    CFArrayRef modes = CGDisplayAvailableModes(display);
    CHECK(11, modes != NULL && CFArrayGetCount(modes) >= 1);
    for (CFIndex i = 0; i < CFArrayGetCount(modes); i++) {
        CFDictionaryRef mode = CFArrayGetValueAtIndex(modes, i);
        long index = number(mode, kCGDisplayMode, &found);
        CHECK(12, found && index == (long) i);
        number(mode, kCGDisplayWidth, &found);
        CHECK(13, found);
        number(mode, kCGDisplayBitsPerPixel, &found);
        CHECK(14, found);
        // programs hand the value to CFBooleanGetValue without looking
        CFTypeRef usable = CFDictionaryGetValue(mode, kCGDisplayModeUsableForDesktopGUI);
        CHECK(63, usable != NULL && CFGetTypeID(usable) == CFBooleanGetTypeID());
        // A program that takes only modes safe for the hardware reads it as a number (observed on macOS 10.14.4: a
        // CFBoolean, true).
        int safe = 0;
        CFNumberRef safeValue = (CFNumberRef) CFDictionaryGetValue(mode, kCGDisplayModeIsSafeForHardware);
        CHECK(64, safeValue != NULL && CFNumberGetValue(safeValue, kCFNumberIntType, &safe) && safe == 1);
        CHECK(65, CFDictionaryGetValue(mode, kCGDisplayModeIsSafeForHardware) == kCFBooleanTrue);
    }

    // Best mode: a request for the current mode is an exact match.
    boolean_t exact = 77;
    CFDictionaryRef best = CGDisplayBestModeForParameters(display, bpp, width, height, &exact);
    CHECK(15, best != NULL && exact == 1);
    CHECK(16, number(best, kCGDisplayWidth, &found) == width && number(best, kCGDisplayHeight, &found) == height);
    exact = 77;
    best = CGDisplayBestModeForParametersAndRefreshRate(display, bpp, width, height, 0, &exact);
    CHECK(17, best != NULL && exact == 1);
    // The exact flag may be left out.
    CHECK(18, CGDisplayBestModeForParameters(display, bpp, width, height, NULL) != NULL);
    // A request that no mode matches still gets the closest mode, not an exact one.
    exact = 77;
    best = CGDisplayBestModeForParameters(display, bpp, width + 1, height + 1, &exact);
    CHECK(19, best != NULL && exact == 0);
    exact = 77;
    best = CGDisplayBestModeForParameters(display, bpp, 100000, 100000, &exact);
    CHECK(20, best != NULL && exact == 0);
    exact = 77;
    best = CGDisplayBestModeForParameters(display, bpp, 1, 1, &exact);
    CHECK(21, best != NULL && exact == 0);
    // No mode has a pixel depth of 3: a shallower request is met by a deeper mode.
    exact = 77;
    best = CGDisplayBestModeForParameters(display, 3, width, height, &exact);
    CHECK(22, best != NULL && exact == 0 && number(best, kCGDisplayBitsPerPixel, &found) >= 8);
    // An unknown display has no modes and leaves the flag alone.
    exact = 77;
    CHECK(23, CGDisplayBestModeForParameters(0x7fffff01, 32, 640, 480, &exact) == NULL && exact == 77);
    // The refresh rate of a mode that reports none (flat panels) matches any request.
    if (rate == 0) {
        exact = 77;
        best = CGDisplayBestModeForParametersAndRefreshRate(display, bpp, width, height, 75.0, &exact);
        CHECK(24, best != NULL && exact == 1);
    }

    // Switching to the current mode works, to nothing does not.
    CHECK(25, CGDisplaySwitchToMode(display, current) == kCGErrorSuccess);
    CHECK(26, CGDisplaySwitchToMode(display, CGDisplayBestModeForParameters(display, bpp, width, height, NULL)) == kCGErrorSuccess);

    // Framebuffer queries.
    void *base = CGDisplayBaseAddress(display);
    CHECK(27, base != NULL && CGDisplayBaseAddress(display) == base);
    CHECK(28, CGDisplayBytesPerRow(0x7fffff01) == 0 && CGDisplayBitsPerPixel(0x7fffff01) == 0);
    if (!getenv("CG_TEST_NO_FRAMEBUFFER_ACCESS")) {
        // A whole mode's worth of pixels can be written, and addresses follow the row size.
        long pixelsHigh = number(current, CFSTR("kCGDisplayPixelsHigh"), &found);
        CHECK(29, found && pixelsHigh > 0);
        unsigned char *bytes = base;
        bytes[(size_t) bytesPerRow * pixelsHigh - 1] = 0x5A;
        CHECK(30, bytes[(size_t) bytesPerRow * pixelsHigh - 1] == 0x5A);
        CHECK(31, CGDisplayAddressForPosition(display, 3, 2) == bytes + 2 * (size_t) bytesPerRow + 3 * (bpp / 8));
        CHECK(32, CGDisplayAddressForPosition(display, -1, 0) == NULL && CGDisplayAddressForPosition(display, 0, -1) == NULL);
        CHECK(33, CGDisplayAddressForPosition(display, 0, 0) == base);

        // The count of writes into the block changes with a write, and only then. The presenter and the other users of the
        // count do not change it. 0 throughout where the system cannot tell.
        uint64_t writes = _CGSDisplayFramebufferWrites(display);
        CHECK(60, _CGSDisplayFramebufferWrites(display) == writes);
        bytes[0] ^= 1;
        CHECK(61, writes == 0 || _CGSDisplayFramebufferWrites(display) != writes);
        writes = _CGSDisplayFramebufferWrites(display);
        CHECK(62, _CGSDisplayFramebufferWrites(display) == writes);
    }

    // The beam position is 0 and no palette can be set.
    CHECK(34, CGDisplayBeamPosition(display) == 0);
    CHECK(35, CGDisplayCanSetPalette(display) == 0);
    CGDirectPaletteRef palette = CGPaletteCreateDefaultColorPalette();
    CHECK(36, palette != NULL);
    CHECK(37, CGDisplaySetPalette(display, palette) == kCGErrorNoneAvailable);
    CGPaletteRelease(palette);
    CHECK(38, CGPaletteCreateWithDisplay(display) == NULL);

    // Every mode of the legacy list carries the IOKit flags: valid, safe and always shown (kDisplayModeValidFlag 1,
    // kDisplayModeSafeFlag 2, kDisplayModeDefaultFlag 4, kDisplayModeAlwaysShowFlag 8), and the default mode, which is the
    // current one here, also the default flag. The machine with a single mode reported 0xF for it (macOS 26.7.3 x86_64);
    // that only the default mode carries the default flag is an inference. CGDisplayModeGetIOFlags agrees.
    CFIndex defaults = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(modes); i++) {
        long flags = number(CFArrayGetValueAtIndex(modes, i), kCGDisplayIOFlags, &found);
        CHECK(39, found && (flags & 0xB) == 0xB);
        if (flags & 4)
            defaults++;
        if (number(CFArrayGetValueAtIndex(modes, i), kCGDisplayMode, &found) == number(current, kCGDisplayMode, &found))
            CHECK(42, (flags & 4) != 0);
    }
    CHECK(43, defaults == 1);
    if (CFArrayGetCount(modes) == 1)
        CHECK(44, number(current, kCGDisplayIOFlags, &found) == 0xF && found);
    CFArrayRef all = CGDisplayCopyAllDisplayModes(display, NULL);
    CHECK(40, all != NULL && CFArrayGetCount(all) >= 1);
    defaults = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
        uint32_t flags = CGDisplayModeGetIOFlags((CGDisplayModeRef) CFArrayGetValueAtIndex(all, i));
        CHECK(41, (flags & 0xB) == 0xB);
        if (flags & 4)
            defaults++;
    }
    CHECK(45, defaults == 1);
    CGDisplayModeRef currentModern = CGDisplayCopyDisplayMode(display);
    CHECK(46, currentModern != NULL && (CGDisplayModeGetIOFlags(currentModern) & 0xF) == 0xF);
    CGDisplayModeRelease(currentModern);
    CFRelease(all);

    printf("PASS\n");
    return 0;
}
