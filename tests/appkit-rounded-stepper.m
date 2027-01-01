// Copyright (C) 2026 Lubos Dolezel
//
// A stepper looks like the macOS 27 one in both light and dark appearances: one flat rounded rectangle
// filled with translucent ink (20/255), a horizontal divider line across its middle, and two chevrons
// (137/255). Pressing a half overlays translucent ink (~50/255 combined). -sizeToFit gives the stepper's
// compact size (19 x 27, 15 x 22, 13 x 15). Expected values come from the public macOS 27.0.1 renders
// referenced in NSGraphicsStyle.m (NSStepperAqua).
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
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

static NSBitmapImageRep *renderIn(NSWindow *window, NSStepper *stepper) {
    [[window contentView] addSubview: stepper];
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([stepper bounds]);
    [stepper cacheDisplayInRect: [stepper bounds] toBitmapImageRep: rep];
    [stepper removeFromSuperview];
    return rep;
}

static BOOL isInk(int *c, BOOL dark) {
    return dark ? (c[0] >= 250 && c[1] >= 250 && c[2] >= 250) : (c[0] <= 5 && c[1] <= 5 && c[2] <= 5);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        static const struct { NSControlSize size; int w, h, bodyW, bodyH, inset, top; } sizes[] = {
            { NSControlSizeRegular, 19, 27, 13, 22, 3, 3 },
            { NSControlSizeSmall, 15, 22, 11, 19, 2, 1 },
            { NSControlSizeMini, 13, 15, 9, 15, 2, 0 }
        };

        for (int dark = 0; dark < 2; dark++) {
            const char *mode = dark ? "dark" : "light";
            [window setAppearance: [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];

            for (int i = 0; i < 3; i++) {
                NSStepper *stepper = [[[NSStepper alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
                [[stepper cell] setControlSize: sizes[i].size];
                [stepper sizeToFit];
                CHECK([stepper frame].size.width == sizes[i].w && [stepper frame].size.height == sizes[i].h,
                      "(%s size %d got %gx%g)", mode, i, [stepper frame].size.width, [stepper frame].size.height);
                NSBitmapImageRep *rep = renderIn(window, stepper);
                int c[4], mid = sizes[i].h / 2;

                // Capsule fill (ink 20/255) away from divider and chevrons; transparent outside.
                rgba(rep, sizes[i].inset + 1, mid, c);
                CHECK(isInk(c, dark) && c[3] >= 14 && c[3] <= 26,
                      "(%s size %d fill rgba=%d,%d,%d,%d)", mode, i, c[0], c[1], c[2], c[3]);
                rgba(rep, 0, mid, c);
                CHECK(c[3] == 0, "(%s size %d outside alpha=%d)", mode, i, c[3]);

                // Width of the capsule across the middle row.
                int first = -1, last = -1;
                for (int x = 0; x < sizes[i].w; x++) {
                    rgba(rep, x, mid, c);
                    if (c[3] >= 14) {
                        if (first < 0)
                            first = x;
                        last = x;
                    }
                }
                CHECK(first >= 0 && last - first + 1 >= sizes[i].bodyW - 1 && last - first + 1 <= sizes[i].bodyW + 1,
                      "(%s size %d width=%d expected %d+-1)", mode, i, last - first + 1, sizes[i].bodyW);

                // Chevron pixels in both halves (combined alpha ~146).
                int upper = 0, lower = 0;
                for (int x = 0; x < sizes[i].w; x++)
                    for (int y = 0; y < sizes[i].h; y++) {
                        rgba(rep, x, y, c);
                        if (c[3] >= 90 && (dark ? (c[0] >= 245 && c[1] >= 245 && c[2] >= 245) : (c[0] <= 10 && c[1] <= 10 && c[2] <= 10))) {
                            if (y < mid)
                                upper++;
                            else
                                lower++;
                        }
                    }
                CHECK(upper >= 4 && lower >= 4, "(%s size %d chevrons upper=%d lower=%d)", mode, i, upper, lower);
            }

            // Pressed lower half has stronger ink (~50/255) than unpressed upper half (~20/255).
            NSStepper *pressed = [[[NSStepper alloc] initWithFrame: NSMakeRect(0, 0, 19, 27)] autorelease];
            [[pressed cell] setHighlighted: YES];
            NSBitmapImageRep *prep = renderIn(window, pressed);
            int upC[4], loC[4];
            rgba(prep, 5, 8, upC);
            rgba(prep, 5, 20, loC);
            CHECK(isInk(upC, dark) && upC[3] >= 14 && upC[3] <= 26, "(%s pressed upper rgba=%d,%d,%d,%d)", mode, upC[0], upC[1], upC[2], upC[3]);
            CHECK(isInk(loC, dark) && loC[3] >= 40 && loC[3] <= 60, "(%s pressed lower rgba=%d,%d,%d,%d)", mode, loC[0], loC[1], loC[2], loC[3]);

            // Disabled stepper: fainter fill (10/255) and no strong chevron pixels (>= 110).
            NSStepper *disabled = [[[NSStepper alloc] initWithFrame: NSMakeRect(0, 0, 19, 27)] autorelease];
            [disabled setEnabled: NO];
            NSBitmapImageRep *drep = renderIn(window, disabled);
            int c[4], strong = 0;
            rgba(drep, 4, 13, c);
            CHECK(isInk(c, dark) && c[3] >= 6 && c[3] <= 15, "(%s disabled fill rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
            for (int x = 0; x < 19; x++)
                for (int y = 0; y < 27; y++) {
                    rgba(drep, x, y, c);
                    strong += c[3] >= 110;
                }
            CHECK(strong == 0, "(%s disabled strong=%d)", mode, strong);
        }
    }
    if (failures) {
        fprintf(stderr, "FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
