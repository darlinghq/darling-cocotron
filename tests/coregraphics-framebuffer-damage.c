/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// What the program wrote into the display's block (CGDisplayBaseAddress), reported to the layer above with
// _CGSDisplaySetFramebufferDamageHandler: the rectangle of pixels that differs from what the last report said (the rows from the first
// to the last that changed, in them from the first to the last pixel), once for each change, and nothing for a palette or a depth that
// changes. For a program linked against an SDK before 10.6 (build with -Wl,-sdk_version,10.5; a later SDK has no such block and is
// refused with kCGErrorNoneAvailable). _CGSDisplayCollectFramebufferDamage reports the part of the block inside a rectangle at once.
// Needs a display. Exit code 0 is success, otherwise the number of the failed check.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

extern CGError _CGSDisplaySetFramebufferDepth(CGDirectDisplayID display, uint32_t bitsPerPixel);
extern CGError _CGSDisplaySetFramebufferPalette(CGDirectDisplayID display, const uint32_t *rgb, uint32_t count);
extern CGError _CGSDisplayCollectFramebufferDamage(CGDirectDisplayID display, CGRect area);
extern CGError _CGSDisplaySetFramebufferDamageHandler(CGDirectDisplayID display,
                                                     void (*handler)(CGDirectDisplayID display, CGRect damage, const void *before, size_t rowBytes));

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

static int gCalls;
static CGRect gDamage;

static int gBeforeChanged, gBeforeBetween, gBeforeRowBytes;

// what the block held before the change, at a pixel that changed and at one between the changed ones
static void handler(CGDirectDisplayID display, CGRect damage, const void *before, size_t rowBytes) {
    const unsigned char *rows = before;
    gCalls++;
    gDamage = damage;
    gBeforeRowBytes = (int) rowBytes;
    gBeforeChanged = rows[(size_t) damage.origin.y * rowBytes + (size_t) damage.origin.x];
    gBeforeBetween = rows[(size_t) (damage.origin.y + 1) * rowBytes + (size_t) damage.origin.x + 2];
}

static void spin(double seconds) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

int main(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    CHECK(1, _CGSDisplaySetFramebufferDamageHandler(display, handler) == kCGErrorSuccess);
    CHECK(2, _CGSDisplaySetFramebufferDepth(display, 8) == kCGErrorSuccess);
    unsigned char *memory = CGDisplayBaseAddress(display);
    size_t rowBytes = CGDisplayBytesPerRow(display);
    CHECK(3, memory != NULL && rowBytes >= 200);
    spin(0.5);
    CHECK(4, gCalls == 0);  // nothing was written

    // two writes in different rows: the rectangle that holds both, rows 50 to 53 and pixels 100 to 107
    memset(memory + 50 * rowBytes + 100, 7, 8);
    memset(memory + 53 * rowBytes + 103, 9, 2);
    spin(0.5);
    CHECK(5, gCalls == 1);
    CHECK(6, gDamage.origin.x == 100 && gDamage.origin.y == 50 && gDamage.size.width == 8 && gDamage.size.height == 4);
    CHECK(60, gBeforeRowBytes == (int) rowBytes && gBeforeChanged == 0 && gBeforeBetween == 0);  // the block was clear

    // the same pixels written again with the same values change nothing
    memset(memory + 50 * rowBytes + 100, 7, 8);
    spin(0.5);
    CHECK(7, gCalls == 1);

    // a change of the palette shows the block again as a whole, but the program wrote nothing
    uint32_t colors[256];
    for (int i = 0; i < 256; i++)
        colors[i] = (uint32_t) i * 0x010101;
    CHECK(8, _CGSDisplaySetFramebufferPalette(display, colors, 256) == kCGErrorSuccess);
    spin(0.5);
    CHECK(9, gCalls == 1);

    // a later write is reported by itself
    memory[10 * rowBytes + 20] = 1;
    spin(0.5);
    CHECK(10, gCalls == 2);
    CHECK(11, gDamage.origin.x == 20 && gDamage.origin.y == 10 && gDamage.size.width == 1 && gDamage.size.height == 1);

    // what the block held before is what the last report left: pixel (100, 50) was 7, and (101, 51) was never written
    memory[50 * rowBytes + 100] = 8;
    memory[52 * rowBytes + 100] = 1;
    spin(0.5);
    CHECK(14, gCalls == 3);
    CHECK(15, gDamage.origin.x == 100 && gDamage.origin.y == 50 && gDamage.size.width == 1 && gDamage.size.height == 3);
    CHECK(16, gBeforeChanged == 7 && gBeforeBetween == 0);  // (100, 50) was 7; the row between has (102, 51) at 0

    // a part of the block reported at once, without waiting for the frame: only what is inside the rectangle is told, and once
    memory[20 * rowBytes + 30] = 5;
    memory[40 * rowBytes + 30] = 6;
    CHECK(17, _CGSDisplayCollectFramebufferDamage(display, CGRectMake(0, 20, 100, 1)) == kCGErrorSuccess);
    CHECK(18, gCalls == 4);
    CHECK(19, gDamage.origin.x == 30 && gDamage.origin.y == 20 && gDamage.size.width == 1 && gDamage.size.height == 1);
    CHECK(20, gBeforeChanged == 0);
    _CGSDisplayCollectFramebufferDamage(display, CGRectMake(0, 20, 100, 1));
    CHECK(21, gCalls == 4);
    // a rectangle that has no change in it reports nothing; the frame finds the other change, and only that
    memory[60 * rowBytes + 5] = 1;
    _CGSDisplayCollectFramebufferDamage(display, CGRectMake(100, 100, 10, 10));
    CHECK(22, gCalls == 4);
    spin(0.5);
    CHECK(23, gCalls == 5);
    CHECK(24, gDamage.origin.x == 5 && gDamage.origin.y == 40 && gDamage.size.width == 26 && gDamage.size.height == 21);

    // no handler: no report
    CHECK(12, _CGSDisplaySetFramebufferDamageHandler(display, NULL) == kCGErrorSuccess);
    memory[11 * rowBytes + 20] = 1;
    spin(0.5);
    CHECK(13, gCalls == 5);
    printf("PASS\n");
    return 0;
}
