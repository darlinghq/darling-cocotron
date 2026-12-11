// Copyright (C) 2026 Darling Developers
//
// Xcode's DVTSplitView sends -[NSSplitView setDividerColor:] (seen as an unrecognized selector in a run of
// Xcode on Darling); the name is from runtime observation, the public header has dividerColor read-only. The
// color is stored, -dividerColor returns it, and -drawDividerInRect: fills with it. Needs no window server.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSSplitView *sv = [[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        SEL set = sel_registerName("setDividerColor:");
        NSColor *red = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];

        if (![sv respondsToSelector: set]) {
            fprintf(stderr, "FAIL: unrecognized selector setDividerColor:\n"); failures++;
        } else {
            [sv setDividerStyle: NSSplitViewDividerStyleThick];
            CHECK([[sv dividerColor] isEqual: [NSColor clearColor]]);
            ((void (*)(id, SEL, id)) objc_msgSend)(sv, set, red);
            CHECK([[sv dividerColor] isEqual: red]);

            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 20 pixelsHigh: 20
                bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSCalibratedRGBColorSpace
                bytesPerRow: 0 bitsPerPixel: 0];
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
            [sv drawDividerInRect: NSMakeRect(0, 0, 20, 20)];
            [NSGraphicsContext restoreGraphicsState];
            NSColor *px = [[rep colorAtX: 1 y: 1] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            CHECK([px redComponent] > 0.9 && [px greenComponent] < 0.1 && [px alphaComponent] > 0.9);

            ((void (*)(id, SEL, id)) objc_msgSend)(sv, set, nil);
            CHECK([[sv dividerColor] isEqual: [NSColor clearColor]]);
        }
    }
    if (failures == 0) fprintf(stderr, "PASS\n");
    return failures != 0;
}
