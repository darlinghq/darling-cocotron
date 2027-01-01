// SPDX-License-Identifier: MIT
// Copyright (C) 2026 The Anyon contributors
// CFLAGS: -framework AppKit
// Verify NSSwitch rendering in the macOS 27 look (light and dark appearances):
// - translucent ink track when off (black in light, white in dark)
// - capsule knob wider than its height, with an outer shadow
// - accent-colored track when on in an active key window, neutral ink 36 when inactive
// - disabled switch draws track at half strength and a translucent knob
// - compact/mini frame (32 x 16) uses the 1.5 pt inset capsule knob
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

static BOOL gActive = YES;

@interface SwitchActiveWindow : NSWindow
@end
@implementation SwitchActiveWindow
- (BOOL) isKeyWindow { return gActive; }
- (BOOL) isMainWindow { return gActive; }
@end

@interface SwitchActiveApp : NSApplication
@end
@implementation SwitchActiveApp
- (BOOL) isActive { return gActive; }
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
    c[0] = (int) lround([color redComponent] * 255);
    c[1] = (int) lround([color greenComponent] * 255);
    c[2] = (int) lround([color blueComponent] * 255);
    c[3] = (int) lround([color alphaComponent] * 255);
}

static NSBitmapImageRep *renderSwitch(NSWindow *window, NSRect frame, BOOL on, BOOL enabled) {
    NSSwitch *sw = [[NSSwitch alloc] initWithFrame: frame];
    [sw setState: on ? NSControlStateValueOn : NSControlStateValueOff];
    [sw setEnabled: enabled];
    [[window contentView] addSubview: sw];
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([sw bounds]);
    [sw cacheDisplayInRect: [sw bounds] toBitmapImageRep: rep];
    [sw removeFromSuperview];
    [sw release];
    return rep;
}

static int knobWidthAtRow(NSBitmapImageRep *rep, int y, int minChannel, int minAlpha) {
    int count = 0, c[4];
    for (int x = 0; x < (int) [rep pixelsWide]; x++) {
        rgba(rep, x, y, c);
        if (c[3] >= minAlpha && c[0] >= minChannel && c[1] >= minChannel && c[2] >= minChannel)
            count++;
    }
    return count;
}

static void checkAppearance(NSWindow *activeWin, NSWindow *inactiveWin, BOOL dark) {
    const char *mode = dark ? "dark" : "light";
    NSAppearance *app = [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    [activeWin setAppearance: app];
    [inactiveWin setAppearance: app];

    NSColor *accentColor = [[NSColor controlAccentColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    int ar = (int) lround([accentColor redComponent] * 255);
    int ag = (int) lround([accentColor greenComponent] * 255);
    int ab = (int) lround([accentColor blueComponent] * 255);

    int c[4], trackC[4], shadowC[4];
    int knobLo = dark ? 216 : 250;
    int knobHi = dark ? 228 : 255;

    // 1. Off switch (54 x 24; track 38 x 21 at x=8..46).
    gActive = YES;
    NSBitmapImageRep *rep = renderSwitch(activeWin, NSMakeRect(0, 0, 54, 24), NO, YES);
    rgba(rep, 42, 12, trackC);
    if (dark) {
        CHECK(trackC[0] >= 250 && trackC[1] >= 250 && trackC[2] >= 250 && trackC[3] >= 20 && trackC[3] <= 30,
              "(%s off track rgba=%d,%d,%d,%d)", mode, trackC[0], trackC[1], trackC[2], trackC[3]);
    } else {
        CHECK(trackC[0] <= 5 && trackC[1] <= 5 && trackC[2] <= 5 && trackC[3] >= 20 && trackC[3] <= 30,
              "(%s off track rgba=%d,%d,%d,%d)", mode, trackC[0], trackC[1], trackC[2], trackC[3]);
    }
    rgba(rep, 21, 12, c);
    CHECK(c[3] >= 250 && c[0] >= knobLo && c[0] <= knobHi && c[1] >= knobLo && c[1] <= knobHi && c[2] >= knobLo && c[2] <= knobHi,
          "(%s off knob rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
    int kw = knobWidthAtRow(rep, 12, dark ? 210 : 245, 250);
    CHECK(kw >= 20 && kw <= 24, "(%s off knob width=%d expected 20..24)", mode, kw);
    // Outer shadow right beside knob increases alpha over the bare track.
    rgba(rep, 33, 12, shadowC);
    CHECK(shadowC[3] > trackC[3] + 2,
          "(%s off shadow alpha=%d vs track alpha=%d)", mode, shadowC[3], trackC[3]);

    // 2. On switch in active key window.
    rep = renderSwitch(activeWin, NSMakeRect(0, 0, 54, 24), YES, YES);
    rgba(rep, 12, 12, c);
    CHECK(c[3] >= 250 && abs(c[0] - ar) <= 6 && abs(c[1] - ag) <= 6 && abs(c[2] - ab) <= 6,
          "(%s on active track rgba=%d,%d,%d,%d expected ~%d,%d,%d)", mode, c[0], c[1], c[2], c[3], ar, ag, ab);
    rgba(rep, 35, 12, c);
    CHECK(c[3] >= 250 && c[0] >= knobLo && c[0] <= knobHi && c[1] >= knobLo && c[1] <= knobHi && c[2] >= knobLo && c[2] <= knobHi,
          "(%s on active knob rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);

    // 3. On switch in inactive window: neutral ink 36, not accent blue.
    gActive = NO;
    rep = renderSwitch(inactiveWin, NSMakeRect(0, 0, 54, 24), YES, YES);
    rgba(rep, 12, 12, c);
    if (dark) {
        CHECK(c[0] >= 250 && c[1] >= 250 && c[2] >= 250 && c[3] >= 30 && c[3] <= 42,
              "(%s on inactive track rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
    } else {
        CHECK(c[0] <= 5 && c[1] <= 5 && c[2] <= 5 && c[3] >= 30 && c[3] <= 42,
              "(%s on inactive track rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
    }
    gActive = YES;

    // 4. Disabled switch: on track at half opacity; off knob translucent (~0.6).
    rep = renderSwitch(activeWin, NSMakeRect(0, 0, 54, 24), YES, NO);
    rgba(rep, 12, 12, c);
    CHECK(c[3] >= 118 && c[3] <= 138, "(%s disabled on track alpha=%d)", mode, c[3]);
    rep = renderSwitch(activeWin, NSMakeRect(0, 0, 54, 24), NO, NO);
    rgba(rep, 21, 12, c);
    CHECK(c[3] >= 140 && c[3] <= 178, "(%s disabled off knob alpha=%d)", mode, c[3]);

    // 5. Compact/mini frame (32 x 16, on, active).
    rep = renderSwitch(activeWin, NSMakeRect(0, 0, 32, 16), YES, YES);
    rgba(rep, 4, 8, c);
    CHECK(c[3] >= 250 && abs(c[0] - ar) <= 6 && abs(c[1] - ag) <= 6 && abs(c[2] - ab) <= 6,
          "(%s mini on track rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
    rgba(rep, 21, 8, c);
    CHECK(c[3] >= 250 && c[0] >= knobLo && c[0] <= knobHi && c[1] >= knobLo && c[1] <= knobHi && c[2] >= knobLo && c[2] <= knobHi,
          "(%s mini on knob rgba=%d,%d,%d,%d)", mode, c[0], c[1], c[2], c[3]);
    int mkw = knobWidthAtRow(rep, 8, dark ? 210 : 245, 250);
    CHECK(mkw >= 17 && mkw <= 21, "(%s mini knob width=%d expected 17..21)", mode, mkw);
}

int main(void) {
    @autoreleasepool {
        [SwitchActiveApp sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *activeWin = [[SwitchActiveWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 60)
                                                                    styleMask: NSWindowStyleMaskTitled
                                                                      backing: NSBackingStoreBuffered
                                                                        defer: NO];
        NSWindow *inactiveWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 60)
                                                            styleMask: NSWindowStyleMaskTitled
                                                              backing: NSBackingStoreBuffered
                                                                defer: NO];
        [activeWin makeKeyAndOrderFront: nil];
        checkAppearance(activeWin, inactiveWin, NO);
        checkAppearance(activeWin, inactiveWin, YES);
    }
    if (failures) {
        fprintf(stderr, "FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
