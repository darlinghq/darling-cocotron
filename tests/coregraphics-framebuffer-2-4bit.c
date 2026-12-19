/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// The 2-bit and 4-bit blocks of CGDisplayBaseAddress (_CGSDisplaySetFramebufferDepth with 2 and 4), for a program linked
// against an SDK before 10.6 (build with -Wl,-sdk_version,10.5; a later SDK gets no such block). The pixels are indexes
// into a palette, packed with the leftmost pixel in the high bits of a byte, and a row is a whole number of 16-bit words
// (Inside Macintosh: Imaging With QuickDraw, bit maps and pixel maps). What the presenter draws from them (the index
// through the palette that _CGSDisplaySetFramebufferPalette sets) is checked by the QuickDraw test of the screen depths. Needs
// a display. Exit code 0 is success, otherwise the number of the failed check.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

extern CGError _CGSDisplaySetFramebufferDepth(CGDirectDisplayID display, uint32_t bitsPerPixel);
extern CGError _CGSDisplaySetFramebufferPalette(CGDirectDisplayID display, const uint32_t *rgb, uint32_t count);

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

int main(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    size_t width = CGDisplayPixelsWide(display), height = CGDisplayPixelsHigh(display);
    unsigned char *base = CGDisplayBaseAddress(display);
    CHECK(1, base != NULL);
    CHECK(2, _CGSDisplaySetFramebufferDepth(display, 3) == kCGErrorIllegalArgument);
    for (uint32_t depth = 2; depth <= 4; depth += 2) {
        CHECK(3, _CGSDisplaySetFramebufferDepth(display, depth) == kCGErrorSuccess);
        CHECK(4, CGDisplayBaseAddress(display) == base);
        size_t rowBytes = (width * depth + 15) / 16 * 2;
        CHECK(5, CGDisplayBitsPerPixel(display) == depth && CGDisplaySamplesPerPixel(display) == 1 &&
                     CGDisplayBitsPerSample(display) == depth);
        CHECK(6, CGDisplayBytesPerRow(display) == rowBytes);
        CHECK(7, CGDisplayAddressForPosition(display, 0, 3) == base + 3 * rowBytes);
        CHECK(8, CGDisplayAddressForPosition(display, 16 / depth, 3) == base + 3 * rowBytes + 2);
        // the block holds the rows of the display at this depth, and was cleared
        CHECK(9, base[0] == 0 && base[rowBytes * height - 1] == 0);
        base[rowBytes * height - 1] = 0x5A;
        CHECK(10, base[rowBytes * height - 1] == 0x5A);
        // the palette takes as many entries as the depth has indexes
        uint32_t colors[16];
        for (unsigned i = 0; i < 16; i++)
            colors[i] = i * 0x111111u;
        CHECK(11, _CGSDisplaySetFramebufferPalette(display, colors, 1u << depth) == kCGErrorSuccess);
    }
    // back to the display's own depth: the same block, the row size of the display
    CHECK(12, _CGSDisplaySetFramebufferDepth(display, 0) == kCGErrorSuccess);
    CHECK(13, CGDisplayBaseAddress(display) == base && CGDisplayBytesPerRow(display) == width * CGDisplayBitsPerPixel(display) / 8);
    printf("PASS\n");
    return 0;
}
