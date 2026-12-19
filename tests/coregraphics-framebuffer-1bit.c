/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// The 1-bit block of CGDisplayBaseAddress (_CGSDisplaySetFramebufferDepth with 1), for a program linked against an SDK
// before 10.6 (build with -Wl,-sdk_version,10.5; a later SDK gets no such block). At 1 bit a row is a whole number of
// 16-bit words (Inside Macintosh: Imaging With QuickDraw, bit maps) and the pixels are packed, leftmost in the high bit.
// What the presenter draws from it (a set bit is black) is checked by the QuickDraw test qd_screen_1bit. Needs a
// display. Exit code 0 is success, otherwise the number of the failed check.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

extern CGError _CGSDisplaySetFramebufferDepth(CGDirectDisplayID display, uint32_t bitsPerPixel);

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

int main(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    size_t width = CGDisplayPixelsWide(display), height = CGDisplayPixelsHigh(display);
    unsigned char *base = CGDisplayBaseAddress(display);
    CHECK(1, base != NULL);
    CHECK(2, _CGSDisplaySetFramebufferDepth(display, 3) == kCGErrorIllegalArgument);
    CHECK(3, _CGSDisplaySetFramebufferDepth(display, 1) == kCGErrorSuccess);
    CHECK(4, CGDisplayBaseAddress(display) == base);
    size_t rowBytes = (width + 15) / 16 * 2;
    CHECK(5, CGDisplayBitsPerPixel(display) == 1 && CGDisplaySamplesPerPixel(display) == 1 && CGDisplayBitsPerSample(display) == 1);
    CHECK(6, CGDisplayBytesPerRow(display) == rowBytes);
    CHECK(7, CGDisplayAddressForPosition(display, 0, 3) == base + 3 * rowBytes);
    CHECK(8, CGDisplayAddressForPosition(display, 9, 3) == base + 3 * rowBytes + 1);
    CHECK(9, CGDisplayAddressForPosition(display, 7, 0) == base);
    // the block holds the rows of the display at 1 bit, and was cleared
    CHECK(10, base[0] == 0 && base[rowBytes * height - 1] == 0);
    base[rowBytes * height - 1] = 0x5A;
    CHECK(11, base[rowBytes * height - 1] == 0x5A);
    // back to the display's own depth: the same block, the row size of the display
    CHECK(12, _CGSDisplaySetFramebufferDepth(display, 0) == kCGErrorSuccess);
    CHECK(13, CGDisplayBaseAddress(display) == base && CGDisplayBytesPerRow(display) == width * CGDisplayBitsPerPixel(display) / 8);
    printf("PASS\n");
    return 0;
}
