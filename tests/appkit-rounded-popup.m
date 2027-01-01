// Copyright (C) 2026 Lubos Dolezel
//
// Pop-up and pull-down buttons look like the macOS 27 ones in both light and dark appearances: a flat
// translucent ink bezel (20/255 normal, 50/255 pressed, 10/255 disabled) with no coloured end cap, and
// up/down chevrons (a single down chevron for a pull-down) near the right edge in text ink (216/255 enabled,
// 73/255 disabled). Expected values come from the public macOS 27.0.1 renders referenced in NSGraphicsStyle.m.
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL gActive = YES;

@interface ActiveWindow : NSWindow
@end
@implementation ActiveWindow
- (BOOL) isKeyWindow { return gActive; }
- (BOOL) isMainWindow { return gActive; }
@end

@interface ActiveApp : NSApplication
@end
@implementation ActiveApp
- (BOOL) isActive { return gActive; }
@end

static NSWindow *window;

static NSBitmapImageRep *render(BOOL pullsDown, NSControlSize size, BOOL enabled, BOOL pressed) {
    NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 26) pullsDown: pullsDown];
    [[window contentView] addSubview: popup];
    if (pullsDown)
        [popup addItemWithTitle: @"Action"];
    [popup addItemsWithTitles: @[ @"First", @"Second" ]];
    [[popup cell] setControlSize: size];
    [popup setFont: [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: size]]];
    [popup sizeToFit];
    [popup setFrameSize: NSMakeSize(120, [popup frame].size.height)];
    [popup setEnabled: enabled];
    [[popup cell] setHighlighted: pressed];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: (NSInteger) ceil(NSWidth([popup bounds]))
                                                                     pixelsHigh: (NSInteger) ceil(NSHeight([popup bounds]))
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSDeviceRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];
    [popup cacheDisplayInRect: [popup bounds] toBitmapImageRep: rep];
    [popup removeFromSuperview];
    return rep;
}

static void rgba(NSBitmapImageRep *rep, int x, int y, int *c) {
    NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    c[0] = lround([color redComponent] * 255);
    c[1] = lround([color greenComponent] * 255);
    c[2] = lround([color blueComponent] * 255);
    c[3] = lround([color alphaComponent] * 255);
}

// the bezel's right edge in the middle row, and the middle row (first and last row with alpha >= 6
// in a column left of the chevrons)
static void bezelExtent(NSBitmapImageRep *rep, int *right, int *midRow) {
    int c[4], top = -1, bottom = -1;
    *right = -1;
    for (int y = 0; y < (int) [rep pixelsHigh]; y++) {
        rgba(rep, 60, y, c);
        if (c[3] >= 6) {
            if (top < 0)
                top = y;
            bottom = y;
        }
    }
    *midRow = (top + bottom) / 2;
    for (int x = 0; x < (int) [rep pixelsWide]; x++) {
        rgba(rep, x, *midRow, c);
        if (c[3] >= 6)
            *right = x;
    }
}

static NSBitmapImageRep *renderBorderless(BOOL pullsDown, NSControlSize size, BOOL enabled) {
    NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 26) pullsDown: pullsDown];
    [[window contentView] addSubview: popup];
    [popup setBordered: NO];
    if (pullsDown)
        [popup addItemWithTitle: @"Action"];
    [popup addItemsWithTitles: @[ @"First", @"Second" ]];
    [[popup cell] setControlSize: size];
    [popup setFont: [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: size]]];
    [popup sizeToFit];
    [popup setFrameSize: NSMakeSize(120, [popup frame].size.height)];
    [popup setEnabled: enabled];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: (NSInteger) ceil(NSWidth([popup bounds]))
                                                                     pixelsHigh: (NSInteger) ceil(NSHeight([popup bounds]))
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSDeviceRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];
    [popup cacheDisplayInRect: [popup bounds] toBitmapImageRep: rep];
    [popup removeFromSuperview];
    return rep;
}

static BOOL chevronInkMatches(NSBitmapImageRep *rep, int x0, int y0, int x1, int y1, int ink) {
    int c[4], seen = 0;
    for (int y = y0; y <= y1; y++)
        for (int x = x0; x <= x1; x++) {
            rgba(rep, x, y, c);
            if (c[3] >= 35) {
                seen++;
                if (abs(c[0] - ink) > 10 || abs(c[1] - ink) > 10 || abs(c[2] - ink) > 10)
                    return NO;
            }
        }
    return seen > 0;
}

static int maxAlpha(NSBitmapImageRep *rep, int x0, int y0, int x1, int y1) {
    int best = 0, c[4];
    for (int y = y0; y <= y1; y++)
        for (int x = x0; x <= x1; x++) {
            rgba(rep, x, y, c);
            if (c[3] > best)
                best = c[3];
        }
    return best;
}

int main(void)
{
    @autoreleasepool {
        [ActiveApp sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        [window makeKeyAndOrderFront: nil];
        NSWindow *inactiveWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                               styleMask: NSWindowStyleMaskTitled
                                                                 backing: NSBackingStoreBuffered
                                                                   defer: NO];
        int c[4], right, mid;

        // a new pop-up button has the rounded bezel style
        CHECK([[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 26) pullsDown: NO] bezelStyle] == NSBezelStyleRounded);

        for (int dark = 0; dark < 2; dark++) {
            NSAppearance *appearance = [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            int ink = dark ? 255 : 0;
            [window setAppearance: appearance];
            [inactiveWindow setAppearance: appearance];

            for (int pullsDown = 0; pullsDown < 2; pullsDown++) {
                NSBitmapImageRep *rep = render(pullsDown, NSControlSizeRegular, YES, NO);
                bezelExtent(rep, &right, &mid);
                CHECK(right > 100 && right < 120);
                // Unified translucent ink bezel, no blue end cap
                rgba(rep, right - 3, mid, c);
                CHECK(abs(c[0] - ink) <= 5 && abs(c[2] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);
                rgba(rep, right - 24, mid, c);
                CHECK(abs(c[0] - ink) <= 5 && abs(c[2] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);

                // Chevrons near right edge (around right - 18 .. right - 10)
                int upper = maxAlpha(rep, right - 20, mid - 7, right - 9, mid - 2);
                int middle = maxAlpha(rep, right - 17, mid - 1, right - 11, mid + 1);
                int lower = maxAlpha(rep, right - 20, mid + 2, right - 9, mid + 7);
                if (pullsDown) {
                    int above = maxAlpha(rep, right - 20, mid - 7, right - 9, mid - 4);
                    int below = maxAlpha(rep, right - 20, mid + 4, right - 9, mid + 7);
                    CHECK(middle > 120 && above < 60 && below < 60);
                } else {
                    CHECK(upper > 120 && lower > 120 && middle < 60);
                }

                // Pressed: stronger translucent ink (50/255), still neutral
                rep = render(pullsDown, NSControlSizeRegular, YES, YES);
                bezelExtent(rep, &right, &mid);
                rgba(rep, right - 24, mid, c);
                CHECK(abs(c[0] - ink) <= 6 && abs(c[2] - ink) <= 6 && c[3] >= 42 && c[3] <= 58);

                // Disabled: fainter bezel (10/255) and dimmer chevrons
                rep = render(pullsDown, NSControlSizeRegular, NO, NO);
                bezelExtent(rep, &right, &mid);
                rgba(rep, right - 24, mid, c);
                CHECK(abs(c[0] - ink) <= 10 && c[3] >= 5 && c[3] <= 16);
                int disChevron = maxAlpha(rep, right - 20, mid - 7, right - 9, mid + 7);
                CHECK(disChevron >= 35 && disChevron <= 100);
            }

            // Inactive window looks the same: unified translucent ink with visible chevrons
            gActive = NO;
            NSWindow *activeWindow = window;
            window = inactiveWindow;
            NSBitmapImageRep *inactive = render(NO, NSControlSizeRegular, YES, NO);
            bezelExtent(inactive, &right, &mid);
            rgba(inactive, right - 3, mid, c);
            CHECK(abs(c[0] - ink) <= 5 && abs(c[2] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);
            CHECK(maxAlpha(inactive, right - 20, mid - 7, right - 9, mid - 2) > 120);
            gActive = YES;
            window = activeWindow;

            // Small and mini control sizes keep unified ink and visible chevrons
            for (int sz = 0; sz < 2; sz++) {
                NSControlSize cs = sz == 0 ? NSControlSizeSmall : NSControlSizeMini;
                NSBitmapImageRep *rep = render(NO, cs, YES, NO);
                bezelExtent(rep, &right, &mid);
                rgba(rep, right - 3, mid, c);
                CHECK(abs(c[0] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);
                CHECK(maxAlpha(rep, right - 18, mid - 6, right - 6, mid + 6) > 120);
            }

            // Borderless pop-up and pull-down draw dynamic chevrons without a bezel
            for (int pullsDown = 0; pullsDown < 2; pullsDown++) {
                NSBitmapImageRep *rep = renderBorderless(pullsDown, NSControlSizeRegular, YES);
                int bmid = (int) [rep pixelsHigh] / 2;
                rgba(rep, 60, bmid, c);
                CHECK(c[3] == 0);
                int upper = maxAlpha(rep, 96, bmid - 7, 118, bmid - 2);
                int middle = maxAlpha(rep, 96, bmid - 1, 118, bmid);
                int lower = maxAlpha(rep, 96, bmid + 1, 118, bmid + 6);
                if (pullsDown) {
                    int above = maxAlpha(rep, 96, bmid - 7, 118, bmid - 5);
                    int below = maxAlpha(rep, 96, bmid + 4, 118, bmid + 6);
                    CHECK(middle > 120 && above < 60 && below < 60);
                } else {
                    CHECK(upper > 120 && lower > 120 && middle < 60);
                }
                CHECK(chevronInkMatches(rep, 96, 0, 118, (int) [rep pixelsHigh] - 1, ink));

                rep = renderBorderless(pullsDown, NSControlSizeRegular, NO);
                bmid = (int) [rep pixelsHigh] / 2;
                int disChevron = maxAlpha(rep, 96, bmid - 7, 118, bmid + 6);
                CHECK(disChevron >= 35 && disChevron <= 100);
                CHECK(chevronInkMatches(rep, 96, 0, 118, (int) [rep pixelsHigh] - 1, ink));
            }
        }
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
