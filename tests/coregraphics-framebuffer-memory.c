/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// The memory of the display's block given by the caller (_CGSDisplaySetFramebufferMemory), for a program linked against an SDK
// before 10.6 (build with -Wl,-sdk_version,10.5; a later SDK gets no such block) that can address only the low part of memory:
// the layer above puts the 1-bit block where the program reaches it. Needs a display. Exit code 0 is success, otherwise the
// number of the failed check.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>

extern CGError _CGSDisplaySetFramebufferDepth(CGDirectDisplayID display, uint32_t bitsPerPixel);
extern CGError _CGSDisplaySetFramebufferMemory(CGDirectDisplayID display, void *memory, size_t length);

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

int main(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    size_t width = CGDisplayPixelsWide(display), height = CGDisplayPixelsHigh(display);
    size_t rowBytes = (width + 15) / 16 * 2, smallest = rowBytes * height;
    unsigned char *memory = mmap(NULL, smallest, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
    CHECK(1, memory != MAP_FAILED);
    memset(memory, 0xFF, smallest);

    // refused: no memory, too little memory
    CHECK(2, _CGSDisplaySetFramebufferMemory(display, NULL, smallest) == kCGErrorIllegalArgument);
    CHECK(3, _CGSDisplaySetFramebufferMemory(display, memory, smallest - 1) == kCGErrorIllegalArgument);
    CHECK(4, memory[0] == 0xFF);  // nothing was touched

    // accepted: the block is cleared and is the memory of the caller
    CHECK(5, _CGSDisplaySetFramebufferMemory(display, memory, smallest) == kCGErrorSuccess);
    CHECK(6, memory[0] == 0 && memory[smallest - 1] == 0);
    // at the depth of the display the rows do not fit: there is no block
    CHECK(7, CGDisplayBaseAddress(display) == NULL);
    CHECK(8, _CGSDisplaySetFramebufferDepth(display, 8) == kCGErrorRangeCheck);
    CHECK(9, _CGSDisplaySetFramebufferDepth(display, 32) == kCGErrorRangeCheck);
    CHECK(10, _CGSDisplaySetFramebufferDepth(display, 1) == kCGErrorSuccess);
    CHECK(11, CGDisplayBaseAddress(display) == (void *) memory);
    CHECK(12, CGDisplayBytesPerRow(display) == rowBytes);
    CHECK(13, CGDisplayAddressForPosition(display, 9, 3) == memory + 3 * rowBytes + 1);
    memory[smallest - 1] = 0x5A;
    CHECK(14, CGDisplayBaseAddress(display) == (void *) memory && memory[smallest - 1] == 0x5A);
    // a depth that does not fit leaves the block as it was
    CHECK(15, _CGSDisplaySetFramebufferDepth(display, 16) == kCGErrorRangeCheck);
    CHECK(16, CGDisplayBaseAddress(display) == (void *) memory && CGDisplayBytesPerRow(display) == rowBytes);
    printf("PASS\n");
    return 0;
}
