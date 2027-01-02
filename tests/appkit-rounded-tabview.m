// Copyright (C) 2026 Lubos Dolezel
//
// NSTabView looks like the Aqua tab view of macOS 10.14 in the light appearance: the tabs are one
// segmented strip centred over the content box and straddling its top edge; the box is a lightly
// tinted rounded rectangle; the selected tab is blue in an active window; the labels are regular weight.
// The sample points were taken from renders of a 320x160 tab view with three tabs on Mac OS X 10.14.4
// (black-box observation; QUIRK-tagged drawing in NSGraphicsStyle (NSTabViewAqua) and NSTabView).
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

// One pixel per point on any display: -bitmapImageRepForCachingDisplayInRect: sizes the bitmap in backing pixels
// (twice the points with backing scale 2), and the checks below name pixels as points.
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

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// a window and application that report themselves as the active ones so that the active look is drawn without a user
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

static NSBitmapImageRep *snapshot(NSView *view) {
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([view bounds]);
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    return rep;
}

static void rgba(NSBitmapImageRep *rep, int x, int y, int *c) {
    NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    c[0] = lround([color redComponent] * 255);
    c[1] = lround([color greenComponent] * 255);
    c[2] = lround([color blueComponent] * 255);
    c[3] = lround([color alphaComponent] * 255);
}

// first and last coordinate of pixels with alpha >= threshold in a row (vertical == 0) or a column
static void inkSpan(NSBitmapImageRep *rep, int fixed, int vertical, int threshold, int *first, int *last) {
    int n = vertical ? (int) [rep pixelsHigh] : (int) [rep pixelsWide];
    *first = *last = -1;
    for (int i = 0; i < n; i++) {
        int c[4];
        rgba(rep, vertical ? fixed : i, vertical ? i : fixed, c);
        if (c[3] >= threshold) {
            if (*first < 0)
                *first = i;
            *last = i;
        }
    }
}

static NSTabView *makeTabView(NSWindow *window, NSControlSize size, NSArray *labels, NSInteger selected) {
    NSTabView *tabView = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 320, 160)];
    [[window contentView] addSubview: tabView];
    [tabView setControlSize: size];
    for (NSString *label in labels) {
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier: label];
        [item setLabel: label];
        [tabView addTabViewItem: item];
    }
    [tabView selectTabViewItemAtIndex: selected];
    return tabView;
}

int main(void)
{
    @autoreleasepool {
        [ActiveApp sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 160)
                                                            styleMask: NSWindowStyleMaskTitled
                                                              backing: NSBackingStoreBuffered
                                                                defer: NO];
        [window makeKeyAndOrderFront: nil];
        NSArray *labels = @[ @"Archive Formats", @"Extraction", @"Advanced" ];
        for (int dark = 0; dark < 2; dark++) {
            int ink = dark ? 255 : 0;
            [window setAppearance: [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];
            NSTabView *tabView = makeTabView(window, NSControlSizeRegular, labels, 0);
            NSBitmapImageRep *rep = snapshot(tabView);
            int c[4];

            CHECK([rep pixelsWide] == 320 && [rep pixelsHigh] == 160);

            // Strip is centred and straddles the box's top edge (macOS 27 flat translucent ink 20/255, selected ~50/255)
            // Full un-inset strip spans down to x=7 (vs x=8 with the old 0.5pt outline inset).
            int first, last;
            inkSpan(rep, 14, 0, 14, &first, &last);
            CHECK(first >= 7 && first <= 17);
            CHECK(abs(first - (319 - last)) <= 1);
            inkSpan(rep, 160, 1, 14, &first, &last);
            CHECK(abs(first - 7) <= 1 && abs(last - 25) <= 1);
            CHECK(first < 16 && last > 16);
            CHECK(NSEqualRects([tabView contentRect], NSMakeRect(10, 33, 300, 114)));

            // Selected tab: neutral ink ~50/255 (no blue); unselected tab: strip ink 20/255
            rgba(rep, 20, 8, c);
            CHECK(abs(c[0] - ink) <= 8 && abs(c[2] - ink) <= 8 && c[3] >= 40 && c[3] <= 62);
            rgba(rep, 20, 24, c);
            CHECK(abs(c[0] - ink) <= 8 && abs(c[2] - ink) <= 8 && c[3] >= 40 && c[3] <= 62);
            rgba(rep, 200, 9, c);
            CHECK(abs(c[0] - ink) <= 6 && abs(c[2] - ink) <= 6 && c[3] >= 14 && c[3] <= 26);

            // Box tint is ink 8/255 (with 0.5pt ring of 10/255); outside box and strip nothing is drawn
            rgba(rep, 3, 100, c);
            CHECK(c[3] == 0);
            rgba(rep, 20, 100, c);
            CHECK(c[3] >= 5 && c[3] <= 14 && abs(c[0] - ink) <= 15);
            rgba(rep, 160, 4, c);
            CHECK(c[3] == 0);
            rgba(rep, 6, 100, c);
            CHECK(c[3] < 5);
            rgba(rep, 7, 100, c);
            CHECK(c[3] >= 5);
            rgba(rep, 160, 148, c);
            CHECK(c[3] >= 5);
            rgba(rep, 160, 155, c);
            CHECK(c[3] == 0);

            // Selecting the second tab moves the ~50/255 ink to the middle tab
            [tabView selectTabViewItemAtIndex: 1];
            rep = snapshot(tabView);
            rgba(rep, 20, 9, c);
            CHECK(abs(c[0] - ink) <= 6 && c[3] >= 14 && c[3] <= 26);
            rgba(rep, 143, 9, c);
            CHECK(abs(c[0] - ink) <= 8 && abs(c[2] - ink) <= 8 && c[3] >= 40 && c[3] <= 62);
            [tabView removeFromSuperview];

            // Control sizes: strip height and box top follow the size
            static const struct { NSControlSize size; int top, bottom; } sizes[] = {
                { NSControlSizeSmall, 5, 20 }, { NSControlSizeMini, 3, 15 }
            };
            for (int i = 0; i < 2; i++) {
                tabView = makeTabView(window, sizes[i].size, @[ @"One", @"Two", @"Three" ], 0);
                rep = snapshot(tabView);
                inkSpan(rep, 160, 1, 14, &first, &last);
                CHECK(abs(first - sizes[i].top) <= 1 && abs(last - sizes[i].bottom) <= 1);
                [tabView removeFromSuperview];
            }
        }
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
