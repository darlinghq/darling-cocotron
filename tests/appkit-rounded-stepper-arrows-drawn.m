// Copyright (C) 2026 Lubos Dolezel
//
// A stepper draws a small upward arrow in its upper button and a downward arrow in its lower button
// (a few pixels wide and tall, widest at the base). It must not draw glyphs of a font that the platform
// lacks. Arrows are found by their dark pixels inside each half, away from the bezel and divider; their
// outer horizontal span is narrower at the tip than at the base, which holds for both solid triangles
// (macOS 10.14.4/26.7.3) and stroked chevrons (macOS 27).
//
// Build: clang -fobjc-arc -framework AppKit appkit-stepper-arrows-drawn.m
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The horizontal span of dark pixels on each row in x range [x0, x1) of rows [y0, y1), compositing
// translucent ink over white; returns the number of rows that have any.
static int darkRows(NSBitmapImageRep *rep, int x0, int x1, int y0, int y1, int spans[32]) {
    int rows = 0;
    for (int y = y0; y < y1; y++) {
        int first = -1, last = -1;
        for (int x = x0; x < x1; x++) {
            NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
            double a = [c alphaComponent];
            double l = (1.0 - a) + a * (([c redComponent] + [c greenComponent] + [c blueComponent]) / 3);
            if (l < 0.55) {
                if (first < 0) first = x;
                last = x;
            }
        }
        if (first >= 0 && rows < 32) spans[rows++] = last - first + 1;
    }
    return rows;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSStepper *stepper = [[NSStepper alloc] initWithFrame:NSMakeRect(0, 0, 19, 27)];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 60, 60) styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered defer:NO];
        [[window contentView] addSubview:stepper];
        NSBitmapImageRep *rep = [stepper bitmapImageRepForCachingDisplayInRect:[stepper bounds]];
        [stepper cacheDisplayInRect:[stepper bounds] toBitmapImageRep:rep];
        int w = (int)[rep pixelsWide], h = (int)[rep pixelsHigh];

        int upper[32], lower[32];
        // Bitmap row 0 is the top. Inner area of each half: clear of the bezel and of the divider.
        int upperRows = darkRows(rep, 5, w - 5, 4, h / 2 - 2, upper);
        int lowerRows = darkRows(rep, 5, w - 5, h / 2 + 2, h - 4, lower);
        if (getenv("VERBOSE")) {
            for (int i = 0; i < upperRows; i++) fprintf(stderr, "upper row %d: %d\n", i, upper[i]);
            for (int i = 0; i < lowerRows; i++) fprintf(stderr, "lower row %d: %d\n", i, lower[i]);
        }
        CHECK(upperRows >= 2 && upperRows <= 6);
        CHECK(lowerRows >= 2 && lowerRows <= 6);
        // Up arrow: the first (top) dark row is narrower than the last. Down arrow: the other way round.
        CHECK(upperRows >= 2 && upper[0] < upper[upperRows - 1]);
        CHECK(lowerRows >= 2 && lower[0] > lower[lowerRows - 1]);
        for (int i = 0; i < upperRows; i++) CHECK(upper[i] <= 9);
        for (int i = 0; i < lowerRows; i++) CHECK(lower[i] <= 9);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
