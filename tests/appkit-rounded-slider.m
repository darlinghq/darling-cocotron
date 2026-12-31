// Copyright (C) 2026 Lubos Dolezel
//
// A slider without tick marks looks like the macOS 27 one in both light and dark appearances: a 6 point capsule
// track, accent-coloured up to the knob (an ink of 58 in an inactive window) and translucent ink 25/255 after it,
// with a white capsule knob (20x16 points at regular size). Disabled sliders use translucent ink (37/255 fill,
// 13/255 track). Compact layout knob rects (21, 15, 12) are preserved.
// Expected values come from the public macOS 27.0.1 renders referenced in NSGraphicsStyle.m.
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

static NSWindow *window, *inactiveWindow;

static NSBitmapImageRep *renderIn(NSWindow *win, NSControlSize size, BOOL enabled, NSSlider **sliderOut) {
    NSSlider *slider = [[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 160, 24)];
    [slider setMinValue: 0];
    [slider setMaxValue: 10];
    [slider setDoubleValue: 4];
    [[slider cell] setControlSize: size];
    [slider setEnabled: enabled];
    [[win contentView] addSubview: slider];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: 160
                                                                     pixelsHigh: 24
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSDeviceRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];
    [slider cacheDisplayInRect: [slider bounds] toBitmapImageRep: rep];
    if (sliderOut)
        *sliderOut = slider;
    else
        [slider removeFromSuperview];
    return rep;
}

#define render(...) renderIn(window, __VA_ARGS__)

static void rgba(NSBitmapImageRep *rep, int x, int y, int *c) {
    NSInteger pw = [rep pixelsWide], ph = [rep pixelsHigh];
    if (pw <= 0 || ph <= 0) {
        c[0] = c[1] = c[2] = c[3] = -1;
        return;
    }
    NSInteger px = (NSInteger) floor(x * ((double) pw / 160.0));
    NSInteger py = (NSInteger) floor(y * ((double) ph / 24.0));
    if (px < 0) px = 0;
    if (px >= pw) px = pw - 1;
    if (py < 0) py = 0;
    if (py >= ph) py = ph - 1;
    NSColor *color = [[rep colorAtX: px y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    if (color == nil) {
        c[0] = c[1] = c[2] = c[3] = -1;
        return;
    }
    c[0] = lround([color redComponent] * 255);
    c[1] = lround([color greenComponent] * 255);
    c[2] = lround([color blueComponent] * 255);
    c[3] = lround([color alphaComponent] * 255);
}

static void expectedToggleAccent(BOOL dark, int *out) {
    NSColor *rgb = [[NSColor controlAccentColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    CGFloat ink = dark ? 1.0 : 0.0;
    out[0] = (int) lround(([rgb redComponent] + (ink - [rgb redComponent]) * 0.024) * 255);
    out[1] = (int) lround(([rgb greenComponent] + (ink - [rgb greenComponent]) * 0.024) * 255);
    out[2] = (int) lround(([rgb blueComponent] + (ink - [rgb blueComponent]) * 0.024) * 255);
}

int main(void)
{
    @autoreleasepool {
        [ActiveApp sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                 styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO];
        [window makeKeyAndOrderFront: nil];
        inactiveWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
        int c[4];
        NSSlider *slider;

        for (int dark = 0; dark < 2; dark++) {
            NSAppearance *appearance = [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            int ink = dark ? 255 : 0, accent[3];
            expectedToggleAccent(dark, accent);
            [window setAppearance: appearance];
            [inactiveWindow setAppearance: appearance];

            NSBitmapImageRep *rep = render(NSControlSizeRegular, YES, &slider);
            CHECK([[slider cell] knobRectFlipped: NO].size.width == 21 && [[slider cell] knobRectFlipped: NO].size.height == 21);
            [slider removeFromSuperview];

            // Track: 6 points thick (rows 8..13), accent before the knob, translucent ink 25 after it
            int top = -1, bottom = -1;
            for (int y = 0; y < 24; y++) {
                rgba(rep, 30, y, c);
                if (c[3] > 200) {
                    if (top < 0)
                        top = y;
                    bottom = y;
                }
            }
            CHECK(top == 8 && bottom == 13);
            rgba(rep, 30, 11, c);
            CHECK(c[3] == 255 && abs(c[0] - accent[0]) <= 10 && abs(c[1] - accent[1]) <= 10 && abs(c[2] - accent[2]) <= 10);
            rgba(rep, 120, 11, c);
            CHECK(c[3] >= 18 && c[3] <= 32 && abs(c[0] - ink) <= 8);

            // Capsule knob: white (0.87 white in dark mode), 20 points wide centered around x=66
            int knobWhite = dark ? 222 : 255;
            rgba(rep, 66, 11, c);
            CHECK(c[3] == 255 && abs(c[0] - knobWhite) <= 10 && abs(c[2] - knobWhite) <= 10);
            int first = -1, last = -1;
            for (int x = 40; x < 100; x++) {
                rgba(rep, x, 11, c);
                if (c[3] == 255 && abs(c[0] - knobWhite) <= 12 && abs(c[2] - knobWhite) <= 12) {
                    if (first < 0)
                        first = x;
                    last = x;
                }
            }
            CHECK(last - first + 1 >= 18 && last - first + 1 <= 21);
            CHECK(abs((first + last) / 2 - 66) <= 2);

            // no accent colour in a window that is not the key window (macOS 27.3)
            gActive = NO;
            rep = renderIn(inactiveWindow, NSControlSizeRegular, YES, NULL);
            rgba(rep, 30, 11, c);
            CHECK(abs(c[3] - 58) <= 6 && abs(c[0] - ink) <= 8 && abs(c[2] - ink) <= 8);
            gActive = YES;

            // a slider with tick marks shows its value on the track, too (macOS 27.3)
            render(NSControlSizeRegular, YES, &slider);
            [slider setNumberOfTickMarks: 5];
            rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 160 pixelsHigh: 24 bitsPerSample: 8
                                                       samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                        colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0
                                                          bitsPerPixel: 0] autorelease];
            [slider cacheDisplayInRect: [slider bounds] toBitmapImageRep: rep];
            rgba(rep, 30, 9, c);
            CHECK(c[3] == 255 && abs(c[0] - accent[0]) <= 10 && abs(c[2] - accent[2]) <= 10);
            rgba(rep, 120, 9, c);
            CHECK(c[3] >= 18 && c[3] <= 32 && abs(c[0] - ink) <= 8);
            [slider removeFromSuperview];

            // Disabled: no blue; fill uses ink 37, unfilled uses ink 13
            rep = render(NSControlSizeRegular, NO, NULL);
            rgba(rep, 30, 11, c);
            CHECK(c[3] >= 30 && c[3] <= 45 && abs(c[2] - c[0]) <= 10);
            rgba(rep, 120, 11, c);
            CHECK(c[3] >= 8 && c[3] <= 19 && abs(c[0] - ink) <= 10);
        }

        // Compact knob rectangle sizes preserved for small and mini
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        render(NSControlSizeSmall, YES, &slider);
        CHECK([[slider cell] knobRectFlipped: NO].size.width == 15);
        [slider removeFromSuperview];
        render(NSControlSizeMini, YES, &slider);
        CHECK([[slider cell] knobRectFlipped: NO].size.width == 12);
        [slider removeFromSuperview];
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
