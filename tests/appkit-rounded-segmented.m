// Copyright (C) 2026 Lubos Dolezel
//
// A rounded segmented control looks like the macOS 27 one in both light and dark appearances: one flat
// translucent ink strip (20/255, 20 points high at regular size), a selected segment bringing the ink to
// ~50/255 (no accent colour, same in inactive windows), dividers (~75/255) only between unselected segments,
// and disabled strips at 10/255 (selected ~25/255). Labels stay in controlTextColor.
// Expected values come from the public macOS 27.0.1 renders referenced in NSGraphicsStyle.m.
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface ActiveWindow : NSWindow
@end
@implementation ActiveWindow
- (BOOL) isKeyWindow { return YES; }
- (BOOL) isMainWindow { return YES; }
- (CGFloat) backingScaleFactor { return 1; } // the values below are for one pixel per point
@end
@interface ActiveApp : NSApplication
@end
@implementation ActiveApp
- (BOOL) isActive { return YES; }
@end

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
    c[0] = lround([color redComponent] * 255);
    c[1] = lround([color greenComponent] * 255);
    c[2] = lround([color blueComponent] * 255);
    c[3] = lround([color alphaComponent] * 255);
}

int main(void)
{
    @autoreleasepool {
        [ActiveApp sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                           styleMask: NSWindowStyleMaskTitled
                                                             backing: NSBackingStoreBuffered
                                                               defer: NO];
        [window makeKeyAndOrderFront: nil];

        for (int dark = 0; dark < 2; dark++) {
            int ink = dark ? 255 : 0;
            [window setAppearance: [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];

            NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
            [control setSegmentCount: 3];
            [control setSegmentStyle: NSSegmentStyleRounded];
            [control setLabel: @"One" forSegment: 0];
            [control setLabel: @"Two" forSegment: 1];
            [control setLabel: @"Three" forSegment: 2];
            [control setTrackingMode: NSSegmentSwitchTrackingSelectOne];
            [control setSelectedSegment: 1];
            [[window contentView] addSubview: control];
            [control sizeToFit];
            NSRect frame = [control frame];
            CHECK(frame.size.width > 100 && frame.size.width < 200);
            NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([control bounds]);
            [control cacheDisplayInRect: [control bounds] toBitmapImageRep: rep];
            int w = (int) [rep pixelsWide], h = (int) [rep pixelsHigh], c[4];

            // Strip is 20 points high with translucent ink 20/255
            int top = -1, bottom = -1;
            for (int y = 0; y < h; y++) {
                rgba(rep, 10, y, c);
                if (c[3] >= 12) {
                    if (top < 0)
                        top = y;
                    bottom = y;
                }
            }
            CHECK(top >= 0 && bottom - top >= 18 && bottom - top <= 20);
            rgba(rep, 10, top + 4, c);
            CHECK(abs(c[0] - ink) <= 5 && abs(c[2] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);

            // Selected second segment: neutral translucent ink ~50/255 (no blue)
            int selFirst = -1, selLast = -1;
            for (int x = 0; x < w; x++) {
                rgba(rep, x, top + 2, c);
                if (c[3] >= 40 && c[3] <= 62 && abs(c[0] - ink) <= 8 && abs(c[2] - ink) <= 8) {
                    if (selFirst < 0)
                        selFirst = x;
                    selLast = x;
                }
            }
            CHECK(selFirst > 30 && selFirst < 70);
            CHECK(selLast - selFirst > 35 && selLast - selFirst < 75);

            // Last segment stays at strip ink 20/255
            rgba(rep, MIN(selLast + 6, w - 3), top + 2, c);
            CHECK(abs(c[0] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);

            // Select first segment: divider appears between second and third segments (ink ~75/255)
            [control setSelectedSegment: 0];
            rep = bitmapRepOnePixelPerPoint([control bounds]);
            [control cacheDisplayInRect: [control bounds] toBitmapImageRep: rep];
            int dividers = 0;
            for (int x = selLast - 4; x <= selLast + 4 && x < w - 2; x++) {
                rgba(rep, x, top + (bottom - top) / 2, c);
                if (c[3] >= 55 && c[3] <= 95 && abs(c[0] - ink) <= 8)
                    dividers++;
            }
            CHECK(dividers >= 1);

            // Disabled: strip ink 10/255, selected ~25/255
            [control setEnabled: NO];
            [control setSelectedSegment: 1];
            rep = bitmapRepOnePixelPerPoint([control bounds]);
            [control cacheDisplayInRect: [control bounds] toBitmapImageRep: rep];
            rgba(rep, 10, top + 4, c);
            CHECK(c[3] >= 5 && c[3] <= 16 && abs(c[0] - ink) <= 10);
            rgba(rep, (selFirst + selLast) / 2, top + 2, c);
            CHECK(c[3] >= 18 && c[3] <= 34 && abs(c[0] - ink) <= 10);

            [control removeFromSuperview];
        }
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
