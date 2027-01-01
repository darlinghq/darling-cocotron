// Copyright (C) 2026 Lubos Dolezel
//
// The bezel of a rounded push button keeps its height in frames of other heights than the standard one: it is
// centred, and the frame clips what falls outside it. Pins the QUIRK of -[NSButtonCell _bezelFrameForFrame:flipped:].
// Reference: macOS 10.14.4 for regular, small and mini. For large and extra-large, check that the ink
// follows the macOS 26.7.3 intrinsic heights in appkit-button-metrics-events.m with our regular insets.
// Rows are counted from the top of the button.
//
// Build: clang -fobjc-arc -framework AppKit appkit-push-button-bezel-height.m
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>
#include <unistd.h>

static int failures;

// The first and the last row with pixels that are not (nearly) white.
static void inkRows(NSBitmapImageRep *rep, NSInteger *first, NSInteger *last) {
    *first = -1; *last = -1;
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace deviceRGBColorSpace]];
            if ([c alphaComponent] > 0.05 && ([c redComponent] < 0.97 || [c greenComponent] < 0.97 || [c blueComponent] < 0.97)) {
                if (*first < 0) *first = y;
                *last = y;
                break;
            }
        }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSControlSize sizes[] = {NSControlSizeRegular, NSControlSizeSmall, NSControlSizeMini,
                                 NSControlSizeLarge, NSControlSizeExtraLarge};
        int bezel[] = {21, 18, 15, 28, 36}, standard[] = {32, 27, 16, 39, 47}, inset[] = {4, 3, 0, 4, 4};
        int heights[] = {14, 18, 22, 24, 26, 28, 32, 36, 39, 47, 48};
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 140, 80)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];

        for (int k = 0; k < sizeof(sizes) / sizeof(sizes[0]); k++) {
            for (int i = 0; i < sizeof(heights) / sizeof(heights[0]); i++) {
                int h = heights[i];
                NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, h)];
                [b setBezelStyle: NSBezelStyleRounded];
                [b setButtonType: NSButtonTypeMomentaryPushIn];
                [b setTitle: @""];
                [[b cell] setControlSize: sizes[k]];
                [[w contentView] addSubview: b];
                // one pixel per point on any display
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 80 pixelsHigh: h
                        bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                        colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
                [b cacheDisplayInRect: [b bounds] toBitmapImageRep: rep];
                [b removeFromSuperview];

                int bezelTop = (int) floor((h - standard[k]) / 2.0) + inset[k];
                int top = MAX(0, bezelTop);
                int bottom = MIN(h - 1, bezelTop + bezel[k] - 1);
                NSInteger first, last;
                inkRows(rep, &first, &last);
                // The shadow line below the bezel may be too light to count as ink.
                if (first != top || last < bottom - 1 || last > bottom + 1) {
                    fprintf(stderr, "FAIL size %d height %d: ink rows %ld..%ld, bezel expected at %d..%d\n", k, h,
                            (long) first, (long) last, top, bottom);
                    failures++;
                }
            }
        }
        printf("%s (%d failures)\n", failures ? "FAILED" : "PASS", failures);
        fflush(stdout);
        _exit(failures ? 1 : 0);
    }
}
