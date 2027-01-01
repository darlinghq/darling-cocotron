// Copyright (C) 2026 Lubos Dolezel
//
// Primary and secondary boxes look like the macOS 27 group box in both light and dark appearances:
// a flat translucent ink (8/255) rounded rectangle with a 12 point corner radius and no outline, inset
// 3 points from the sides and starting below the title, with a title that uses controlTextColor so it
// stays legible in dark mode.
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { \
    if (!(c)) { \
        fprintf(stderr, "FAIL line %d: %s", __LINE__, #c); \
        fprintf(stderr, " " __VA_ARGS__); \
        fputc('\n', stderr); \
        failures++; \
    } \
} while (0)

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

static BOOL isInk(int *c, BOOL dark) {
    return dark ? (c[0] >= 250 && c[1] >= 250 && c[2] >= 250) : (c[0] <= 5 && c[1] <= 5 && c[2] <= 5);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 240, 140)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        int c[4];

        for (int dark = 0; dark < 2; dark++) {
            const char *mode = dark ? "dark" : "light";
            [window setAppearance: [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];

            for (int secondary = 0; secondary < 2; secondary++) {
                NSBox *box = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
                [box setBoxType: secondary ? NSBoxSecondary : NSBoxPrimary];
                [box setTitle: @"Title"];
                [[window contentView] addSubview: box];
                NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([box bounds]);
                [box cacheDisplayInRect: [box bounds] toBitmapImageRep: rep];
                [box removeFromSuperview];

                CHECK(![box isTransparent] && [box borderType] == NSGrooveBorder && [box titlePosition] == NSAtTop);
                CHECK([[box titleFont] pointSize] == 11);
                CHECK(NSEqualSizes([box contentViewMargins], NSMakeSize(5, 5)));
                CHECK(NSEqualRects([[box contentView] frame], NSMakeRect(8, 8, 184, 77)));

                // Flat translucent ink (8/255) without outline; transparent outside.
                rgba(rep, 100, 50, c);
                CHECK(isInk(c, dark) && c[3] >= 5 && c[3] <= 12, "(%s sec=%d center rgba=%d,%d,%d,%d)", mode, secondary, c[0], c[1], c[2], c[3]);
                rgba(rep, 1, 50, c);
                CHECK(c[3] == 0, "(%s sec=%d left outside a=%d)", mode, secondary, c[3]);
                rgba(rep, 198, 50, c);
                CHECK(c[3] == 0, "(%s sec=%d right outside a=%d)", mode, secondary, c[3]);
                rgba(rep, 3, 50, c);
                CHECK(isInk(c, dark) && c[3] >= 5 && c[3] <= 12, "(%s sec=%d left edge rgba=%d,%d,%d,%d)", mode, secondary, c[0], c[1], c[2], c[3]);
                rgba(rep, 196, 50, c);
                CHECK(isInk(c, dark) && c[3] >= 5 && c[3] <= 12, "(%s sec=%d right edge rgba=%d,%d,%d,%d)", mode, secondary, c[0], c[1], c[2], c[3]);

                // 12 point rounded corner: (3,96) and (5,94) are outside; (15,95) and (150,95) are inside.
                rgba(rep, 3, 96, c);
                CHECK(c[3] == 0, "(%s sec=%d corner 3,96 a=%d)", mode, secondary, c[3]);
                rgba(rep, 5, 94, c);
                CHECK(c[3] == 0, "(%s sec=%d corner 5,94 a=%d)", mode, secondary, c[3]);
                rgba(rep, 15, 95, c);
                CHECK(isInk(c, dark) && c[3] >= 5 && c[3] <= 12, "(%s sec=%d inside 15,95 rgba=%d,%d,%d,%d)", mode, secondary, c[0], c[1], c[2], c[3]);
                rgba(rep, 150, 95, c);
                CHECK(isInk(c, dark) && c[3] >= 5 && c[3] <= 12, "(%s sec=%d inside 150,95 rgba=%d,%d,%d,%d)", mode, secondary, c[0], c[1], c[2], c[3]);

                // Vertical span at x=150: starts 12..16 from top, ends 94..96.
                int first = -1, last = -1;
                for (int y = 0; y < 100; y++) {
                    rgba(rep, 150, y, c);
                    if (c[3] > 0) {
                        if (first < 0)
                            first = y;
                        last = y;
                    }
                }
                CHECK(first >= 12 && first <= 16, "(%s sec=%d first=%d)", mode, secondary, first);
                CHECK(last >= 94 && last <= 96, "(%s sec=%d last=%d)", mode, secondary, last);

                // Title text stays legible in both appearances.
                int titlePixels = 0;
                for (int y = 0; y <= 14; y++)
                    for (int x = 4; x <= 45; x++) {
                        rgba(rep, x, y, c);
                        if (c[3] >= 128) {
                            if (dark ? (c[0] > 180 && c[1] > 180 && c[2] > 180)
                                     : (c[0] < 80 && c[1] < 80 && c[2] < 80))
                                titlePixels++;
                        }
                    }
                CHECK(titlePixels >= 6, "(%s sec=%d titlePixels=%d)", mode, secondary, titlePixels);
            }
        }
    }
    if (failures) {
        fprintf(stderr, "FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
