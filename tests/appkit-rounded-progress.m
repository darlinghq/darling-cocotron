// Copyright (C) 2026 Lubos Dolezel
//
// Progress indicators look like the macOS 27 ones in both light and dark appearances: a bar 8 points high
// centred in the view and inset 1 point from its sides, a translucent ink track, an accent-colored capsule
// fill (gray 170 in an inactive window), and an indeterminate capsule centered at rest over the track.
// Spinning indicators have 8 spokes (indeterminate) or a ring with a clockwise arc (determinate).
// Expected values come from the public macOS 27.0.1 renders referenced in NSGraphicsStyle.m.
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(c, ...) do { \
    if (!(c)) { \
        fprintf(stderr, "FAIL line %d: %s", __LINE__, #c); \
        fprintf(stderr, " " __VA_ARGS__); \
        fputc('\n', stderr); \
        failures++; \
    } \
} while (0)

static NSWindow *window, *inactiveWindow;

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

static NSBitmapImageRep *renderIn(NSWindow *win, double value, BOOL indeterminate, CGFloat height, NSControlSize size) {
    NSProgressIndicator *bar = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 200, height)] autorelease];
    [bar setStyle: NSProgressIndicatorStyleBar];
    [bar setIndeterminate: indeterminate];
    [bar setUsesThreadedAnimation: NO];
    [bar setMinValue: 0];
    [bar setMaxValue: 100];
    [bar setDoubleValue: value];
    [bar setControlSize: size];
    [[win contentView] addSubview: bar];
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([bar bounds]);
    [bar cacheDisplayInRect: [bar bounds] toBitmapImageRep: rep];
    [bar removeFromSuperview];
    return rep;
}

#define render(...) renderIn(window, __VA_ARGS__)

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

static void expectedAccent(BOOL dark, int *out) {
    NSColor *rgb = [[NSColor controlAccentColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    CGFloat ink = dark ? 1.0 : 0.0;
    out[0] = (int) lround(([rgb redComponent] + (ink - [rgb redComponent]) * 0.024) * 255);
    out[1] = (int) lround(([rgb greenComponent] + (ink - [rgb greenComponent]) * 0.024) * 255);
    out[2] = (int) lround(([rgb blueComponent] + (ink - [rgb blueComponent]) * 0.024) * 255);
    out[3] = 255;
}

// rows of the column and columns of the row that have ink (alpha > 10)
static void extent(NSBitmapImageRep *rep, int fixed, int vertical, int *first, int *last) {
    int n = vertical ? (int) [rep pixelsHigh] : (int) [rep pixelsWide], c[4];
    *first = *last = -1;
    for (int i = 0; i < n; i++) {
        rgba(rep, vertical ? fixed : i, vertical ? i : fixed, c);
        if (c[3] > 10) {
            if (*first < 0)
                *first = i;
            *last = i;
        }
    }
}

@interface ActiveWindow : NSWindow
@end
@implementation ActiveWindow
- (BOOL) isKeyWindow { return YES; }
- (BOOL) isMainWindow { return YES; }
@end

@interface ActiveApp : NSApplication
@end
@implementation ActiveApp
- (BOOL) isActive { return YES; }
@end

int main(void)
{
    @autoreleasepool {
        [ActiveApp sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        inactiveWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
        [window makeKeyAndOrderFront: nil];
        int c[4], first, last, accent[4];

        for (int dark = 0; dark < 2; dark++) {
            const char *mode = dark ? "dark" : "light";
            NSAppearance *appearance = [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            [window setAppearance: appearance];
            [inactiveWindow setAppearance: appearance];
            expectedAccent(dark, accent);

            NSBitmapImageRep *rep = render(60, NO, 20, NSControlSizeRegular);
            // 8 points high, centred (rows 6 to 13); from x 1 to x 198
            extent(rep, 100, 1, &first, &last);
            CHECK(first == 6 && last == 13, "(%s bar rows %d..%d)", mode, first, last);
            extent(rep, 9, 0, &first, &last);
            CHECK(first >= 0 && first <= 2 && last >= 197 && last <= 198, "(%s bar cols %d..%d)", mode, first, last);

            // Active fill matches accent; track after it is translucent ink.
            rgba(rep, 60, 9, c);
            CHECK(c[3] >= 250 && abs(c[0] - accent[0]) <= 8 && abs(c[1] - accent[1]) <= 8 && abs(c[2] - accent[2]) <= 8,
                  "(%s fill rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
            rgba(rep, 115, 9, c);
            CHECK(c[3] >= 250 && abs(c[0] - accent[0]) <= 8 && abs(c[1] - accent[1]) <= 8 && abs(c[2] - accent[2]) <= 8,
                  "(%s fill end rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
            rgba(rep, 124, 9, c);
            CHECK(isInk(c, dark) && c[3] >= 11 && c[3] <= 26, "(%s track rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
            // Left end rounded.
            rgba(rep, 1, 6, c);
            CHECK(c[3] < 255, "(%s left corner alpha=%d)", mode, c[3]);

            // Full bar right end rounded; empty bar is track only.
            rep = render(100, NO, 20, NSControlSizeRegular);
            rgba(rep, 197, 9, c);
            CHECK(c[3] >= 250 && abs(c[0] - accent[0]) <= 8 && abs(c[1] - accent[1]) <= 8 && abs(c[2] - accent[2]) <= 8,
                  "(%s full rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
            rgba(rep, 198, 6, c);
            CHECK(c[3] < 255, "(%s right corner alpha=%d)", mode, c[3]);
            rep = render(0, NO, 20, NSControlSizeRegular);
            rgba(rep, 50, 9, c);
            CHECK(isInk(c, dark) && c[3] >= 11 && c[3] <= 26, "(%s empty track rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);

            // Small control size: still 8 points high, centred (rows 2 to 9).
            rep = render(60, NO, 12, NSControlSizeSmall);
            extent(rep, 100, 1, &first, &last);
            CHECK(first == 2 && last == 9, "(%s small rows %d..%d)", mode, first, last);

            // Inactive window: neutral gray 170 fill.
            rep = renderIn(inactiveWindow, 60, NO, 20, NSControlSizeRegular);
            rgba(rep, 60, 9, c);
            CHECK(c[3] >= 250 && abs(c[0] - 170) <= 6 && abs(c[1] - 170) <= 6 && abs(c[2] - 170) <= 6,
                  "(%s inactive fill rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);

            // Indeterminate bar at rest: centered 40% capsule over translucent track.
            CHECK([[[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease] isDisplayedWhenStopped]);
            rep = render(0, YES, 20, NSControlSizeRegular);
            rgba(rep, 100, 9, c);
            CHECK(c[3] >= 250 && abs(c[0] - accent[0]) <= 8 && abs(c[1] - accent[1]) <= 8 && abs(c[2] - accent[2]) <= 8,
                  "(%s indet mid rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
            rgba(rep, 10, 9, c);
            CHECK(isInk(c, dark) && c[3] >= 11 && c[3] <= 35, "(%s indet left rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
            rgba(rep, 188, 9, c);
            CHECK(isInk(c, dark) && c[3] >= 11 && c[3] <= 35, "(%s indet right rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);

            // Spinning indicators (32, 16, 10): 8 spokes spanning the square.
            static const struct { NSControlSize size; int side; } spinners[] = {
                { NSControlSizeRegular, 32 }, { NSControlSizeSmall, 16 }, { NSControlSizeMini, 10 }
            };
            for (int i = 0; i < 3; i++) {
                NSProgressIndicator *spinner = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
                [spinner setStyle: NSProgressIndicatorStyleSpinning];
                [spinner setIndeterminate: YES];
                [spinner setUsesThreadedAnimation: NO];
                [spinner setControlSize: spinners[i].size];
                [spinner sizeToFit];
                [[window contentView] addSubview: spinner];
                CHECK([spinner frame].size.width == spinners[i].side && [spinner frame].size.height == spinners[i].side,
                      "(%s spinner size %d)", mode, i);
                NSBitmapImageRep *srep = bitmapRepOnePixelPerPoint([spinner bounds]);
                [spinner cacheDisplayInRect: [spinner bounds] toBitmapImageRep: srep];
                [spinner removeFromSuperview];
                int minX = 1000, maxX = -1, lead = 0;
                for (int x = 0; x < spinners[i].side; x++)
                    for (int y = 0; y < spinners[i].side; y++) {
                        rgba(srep, x, y, c);
                        if (c[3] > 5) {
                            minX = MIN(minX, x);
                            maxX = MAX(maxX, x);
                        }
                        if (dark)
                            lead += c[3] >= 90 && c[0] >= 245 && c[1] >= 245 && c[2] >= 245;
                        else
                            lead += c[3] >= 55 && c[0] <= 10 && c[1] <= 10 && c[2] <= 10;
                    }
                CHECK(minX <= 1 && maxX >= spinners[i].side - 2, "(%s spinner %d span %d..%d)", mode, spinners[i].side, minX, maxX);
                CHECK(lead >= 1, "(%s spinner %d lead=%d)", mode, spinners[i].side, lead);
            }

            // Determinate spinning indicator (32 x 32, value 50): ring + clockwise right-half arc.
            NSProgressIndicator *pie = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 32, 32)] autorelease];
            [pie setStyle: NSProgressIndicatorStyleSpinning];
            [pie setControlSize: NSControlSizeRegular];
            [pie setIndeterminate: NO];
            [pie setMinValue: 0];
            [pie setMaxValue: 100];
            [pie setDoubleValue: 50];
            [[window contentView] addSubview: pie];
            NSBitmapImageRep *prep = bitmapRepOnePixelPerPoint([pie bounds]);
            [pie cacheDisplayInRect: [pie bounds] toBitmapImageRep: prep];
            [pie removeFromSuperview];
            int rightMax = 0, leftMax = 0;
            for (int x = 26; x <= 31; x++) {
                rgba(prep, x, 16, c);
                rightMax = MAX(rightMax, c[3]);
            }
            for (int x = 0; x <= 5; x++) {
                rgba(prep, x, 16, c);
                leftMax = MAX(leftMax, c[3]);
            }
            CHECK(rightMax >= (dark ? 100 : 50), "(%s pie rightMax=%d)", mode, rightMax);
            CHECK(leftMax >= 8 && leftMax <= 25, "(%s pie leftMax=%d)", mode, leftMax);
        }
    }
    if (failures) {
        fprintf(stderr, "FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
