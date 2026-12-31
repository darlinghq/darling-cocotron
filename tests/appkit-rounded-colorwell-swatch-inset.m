// Copyright (C) 2026 Lubos Dolezel
//
// In the macOS 27 look a bordered NSColorWell is a capsule with a 2.5 point translucent ink ring (22/255,
// black in light mode and white in dark mode; accent color when active) and a capsule swatch inside it.
// Expected values come from the public macOS 27.0.1 renders referenced in NSGraphicsStyle.m (NSColorWell).
//
// Build: clang -framework AppKit appkit-colorwell-swatch-inset.m
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSBitmapImageRep *bitmapRepOnePixelPerPoint(NSRect rect) {
    return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                   pixelsWide: (NSInteger) ceil(NSWidth(rect))
                                                   pixelsHigh: (NSInteger) ceil(NSHeight(rect))
                                                bitsPerSample: 8
                                              samplesPerPixel: 4
                                                     hasAlpha: YES
                                                     isPlanar: NO
                                               colorSpaceName: NSDeviceRGBColorSpace
                                                  bytesPerRow: 0
                                                 bitsPerPixel: 0] autorelease];
}

static void rgba(NSBitmapImageRep *rep, int x, int y, int *c) {
    NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    c[0] = (int) lround([color redComponent] * 255);
    c[1] = (int) lround([color greenComponent] * 255);
    c[2] = (int) lround([color blueComponent] * 255);
    c[3] = (int) lround([color alphaComponent] * 255);
}

static BOOL isRed(NSBitmapImageRep *rep, int x, int y) {
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    return [c alphaComponent] > 0.8 && [c redComponent] > 0.8 && [c greenComponent] < 0.3 && [c blueComponent] < 0.3;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSSize sizes[4] = {{19, 17}, {24, 20}, {44, 23}, {52, 28}};
        int c[4];

        for (int dark = 0; dark < 2; dark++) {
            [window setAppearance: [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];
            for (int s = 0; s < 4; s++) {
                NSColorWell *well = [[[NSColorWell alloc] initWithFrame: NSMakeRect(10, 10, sizes[s].width, sizes[s].height)] autorelease];
                [well setColor: [NSColor redColor]];
                [[window contentView] addSubview: well];

                NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([well bounds]);
                [well cacheDisplayInRect: [well bounds] toBitmapImageRep: rep];
                int w = (int) sizes[s].width, h = (int) sizes[s].height;
                int first = -1, last = -1, top = -1, bottom = -1;
                for (int x = 0; x < w; x++)
                    if (isRed(rep, x, h / 2)) {
                        if (first < 0)
                            first = x;
                        last = x;
                    }
                for (int y = 0; y < h; y++)
                    if (isRed(rep, w / 2, y)) {
                        if (top < 0)
                            top = y;
                        bottom = y;
                    }
                printf("%s well %d x %d: red columns %d..%d, rows %d..%d\n",
                       dark ? "dark" : "light", w, h, first, last + 1, top, bottom + 1);
                CHECK(first >= 0 && fabs(first - 2.5) <= 1.0);
                CHECK(fabs((last + 1) - (w - 2.5)) <= 1.0);
                CHECK(top >= 0 && fabs(top - 2.5) <= 1.0);
                CHECK(fabs((bottom + 1) - (h - 2.5)) <= 1.0);

                // Capsule corner is transparent.
                rgba(rep, 0, 0, c);
                CHECK(c[3] < 10);

                // Ring pixel uses translucent ink (22/255).
                rgba(rep, w / 2, 1, c);
                CHECK(c[3] >= 16 && c[3] <= 30);
                CHECK(dark ? (c[0] >= 245 && c[1] >= 245 && c[2] >= 245) : (c[0] <= 10 && c[1] <= 10 && c[2] <= 10));
                [well removeFromSuperview];
            }
        }

        // Active well uses accent color for its ring.
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        NSColorWell *activeWell = [[[NSColorWell alloc] initWithFrame: NSMakeRect(10, 10, 44, 23)] autorelease];
        [activeWell setColor: [NSColor redColor]];
        [[window contentView] addSubview: activeWell];
        [activeWell activate: YES];
        NSBitmapImageRep *arep = bitmapRepOnePixelPerPoint([activeWell bounds]);
        [activeWell cacheDisplayInRect: [activeWell bounds] toBitmapImageRep: arep];
        rgba(arep, 22, 1, c);
        CHECK(c[3] >= 200 && c[2] > c[0] + 100);
        [activeWell deactivate];
        [activeWell removeFromSuperview];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
