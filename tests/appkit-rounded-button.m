// Copyright (C) 2026 Lubos Dolezel
//
// Check boxes and radio buttons look like the macOS 27 ones in both light and dark appearances: a flat
// translucent ink box when off (black in light, white in dark), the accent colour with a white mark when
// on or mixed (an ink in an inactive window), and translucent ink when disabled. Rounded push button checks
// below continue to test the current rounded push button behaviour.
// Expected values come from the public macOS 27.0.1 renders referenced in NSGraphicsStyle.m (NSButtonAqua).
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

static NSBitmapImageRep *renderIn(NSWindow *window, NSButtonType type, NSControlSize size, NSInteger state, BOOL pressed, BOOL enabled) {
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 60, 18)];
    [[window contentView] addSubview: button];
    [button setButtonType: type];
    [button setTitle: @""];
    [[button cell] setControlSize: size];
    if (type == NSButtonTypeSwitch)
        [button setAllowsMixedState: YES];
    [button setState: state];
    [button setEnabled: enabled];
    [[button cell] setHighlighted: pressed];
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([button bounds]);
    [button cacheDisplayInRect: [button bounds] toBitmapImageRep: rep];
    [button removeFromSuperview];
    return rep;
}

#define render(...) renderIn(window, __VA_ARGS__)

static void rgba(NSBitmapImageRep *rep, int x, int y, int *c) {
    NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    c[0] = lround([color redComponent] * 255);
    c[1] = lround([color greenComponent] * 255);
    c[2] = lround([color blueComponent] * 255);
    c[3] = lround([color alphaComponent] * 255);
}

static BOOL near(int *c, int r, int g, int b, int tolerance) {
    return c[3] == 255 && abs(c[0] - r) <= tolerance && abs(c[1] - g) <= tolerance && abs(c[2] - b) <= tolerance;
}

// number of pixels in the row with at least minAlpha alpha
static int inkCoverage(NSBitmapImageRep *rep, int y, int minAlpha) {
    int n = 0, c[4];
    for (int x = 0; x < (int) [rep pixelsWide]; x++) {
        rgba(rep, x, y, c);
        if (c[3] >= minAlpha)
            n++;
    }
    return n;
}

static void expectedToggleAccent(BOOL dark, CGFloat mixAmount, int *out) {
    NSColor *rgb = [[NSColor controlAccentColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    CGFloat ink = dark ? 1.0 : 0.0;
    out[0] = (int) lround(([rgb redComponent] + (ink - [rgb redComponent]) * mixAmount) * 255);
    out[1] = (int) lround(([rgb greenComponent] + (ink - [rgb greenComponent]) * mixAmount) * 255);
    out[2] = (int) lround(([rgb blueComponent] + (ink - [rgb blueComponent]) * mixAmount) * 255);
    out[3] = 255;
}

// https://developer.apple.com/documentation/appkit/nsbutton/bezelcolor
// A custom bezel changes the drawing, not just the property. Sample the fill away from the title.
static NSBitmapImageRep *drawTinted(NSButton *button, int *fill) {
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([button bounds]);
    [button cacheDisplayInRect: [button bounds] toBitmapImageRep: rep];
    rgba(rep, 16, 15, fill);
    return rep;
}

static int contrastingPixels(NSBitmapImageRep *rep, BOOL lightText) {
    int count = 0, c[4];
    for (int y = 8; y < 22; y++)
        for (int x = 25; x < 65; x++) {
            rgba(rep, x, y, c);
            if (c[3] > 240 && (lightText ? MIN(c[0], MIN(c[1], c[2])) > 200
                                         : MAX(c[0], MAX(c[1], c[2])) < 55))
                count++;
        }
    return count;
}

static void testRoundedBezelColor(void) {
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 90, 32)];
    [button setButtonType: NSButtonTypeMomentaryPushIn];
    [button setBezelStyle: NSBezelStyleRounded];
    [button setTitle: @"Test"];
    [[window contentView] addSubview: button];
    NSImage *glyph = [[NSImage alloc] initWithSize: NSMakeSize(12, 12)];
    [glyph lockFocus];
    [[NSColor redColor] setFill];
    NSRectFill(NSMakeRect(0, 0, 12, 12));
    [glyph unlockFocus];
    [glyph setTemplate: YES];
    int c[4], original[4];
    for (int dark = 0; dark < 2; dark++) {
        [button setAppearance: [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];
        drawTinted(button, original);
        [button setBezelColor: [NSColor blueColor]];
        NSBitmapImageRep *rep = drawTinted(button, c);
        CHECK(near(c, 0, 0, 255, 3));
        CHECK(contrastingPixels(rep, YES) > 8);
        [button setBezelColor: [NSColor greenColor]];
        [[button cell] setHighlighted: YES];
        drawTinted(button, c);
        CHECK(c[1] > 140 && c[1] > c[2] + 120 && (c[0] > 10 || c[1] < 245));
        [[button cell] setHighlighted: NO];
        [button setBezelColor: [NSColor blueColor]];
        [button setEnabled: NO];
        drawTinted(button, c);
        CHECK(c[2] > 245 && c[0] < 10 && c[3] > 165 && c[3] < 185);
        [button setEnabled: YES];
        [button setBezelColor: [NSColor yellowColor]];
        rep = drawTinted(button, c);
        CHECK(near(c, 255, 255, 0, 3));
        CHECK(contrastingPixels(rep, NO) > 8);
        [button setImage: glyph];
        [button setImagePosition: NSImageOnly];
        rgba(drawTinted(button, c), 45, 15, c);
        CHECK(near(c, 0, 0, 0, 3));
        [button setBezelColor: [NSColor blueColor]];
        rgba(drawTinted(button, c), 45, 15, c);
        CHECK(near(c, 255, 255, 255, 3));
        [button setImage: nil];
        [button setImagePosition: NSNoImage];
        [button setBezelColor: nil];
        drawTinted(button, c);
        for (int i = 0; i < 4; i++)
            CHECK(c[i] == original[i]);
    }
    [button removeFromSuperview];
}

static NSBitmapImageRep *renderPushState(BOOL defaulted, BOOL pressed, BOOL enabled, BOOL on) {
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 32)];
    [[window contentView] addSubview: button];
    [button setBezelStyle: NSBezelStyleRounded];
    [button setButtonType: on ? NSButtonTypePushOnPushOff : NSButtonTypeMomentaryPushIn];
    [button setState: on ? NSControlStateValueOn : NSControlStateValueOff];
    [button setTitle: @"Button"];
    [button sizeToFit];
    [button setFrameSize: NSMakeSize(80, [button frame].size.height)];
    [button setEnabled: enabled];
    if (defaulted) {
        [button setKeyEquivalent: @"\r"];
        [window setDefaultButtonCell: [button cell]];
    }
    [[button cell] setHighlighted: pressed];
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([button bounds]);
    [button cacheDisplayInRect: [button bounds] toBitmapImageRep: rep];
    [window setDefaultButtonCell: nil];
    [button removeFromSuperview];
    return rep;
}

static NSBitmapImageRep *renderPush(BOOL defaulted, BOOL pressed, BOOL enabled) {
    return renderPushState(defaulted, pressed, enabled, NO);
}

// first and last row with alpha of at least 12 in the column
static void pushRows(NSBitmapImageRep *rep, int x, int *top, int *bottom) {
    int c[4];
    *top = *bottom = -1;
    for (int y = 0; y < (int) [rep pixelsHigh]; y++) {
        rgba(rep, x, y, c);
        if (c[3] >= 12) {
            if (*top < 0)
                *top = y;
            *bottom = y;
        }
    }
}

int main(void)
{
    @autoreleasepool {
        [ActiveApp sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        [window makeKeyAndOrderFront: nil];
        inactiveWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
        int c[4];

        testRoundedBezelColor();

        // Check boxes and radio buttons in both light and dark appearances (macOS 27 flat look).
        for (int dark = 0; dark < 2; dark++) {
            NSAppearance *appearance = [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            int accent[4], pressedAccent[4];
            expectedToggleAccent(dark, 0.024, accent);
            expectedToggleAccent(dark, 0.2, pressedAccent);
            [window setAppearance: appearance];
            [inactiveWindow setAppearance: appearance];

            // check box, off: translucent ink (25/255), 14 points wide; pressed off uses stronger ink (50/255)
            NSBitmapImageRep *rep = render(NSButtonTypeSwitch, NSControlSizeRegular, NSControlStateValueOff, NO, YES);
            CHECK([rep pixelsWide] == 60 && [rep pixelsHigh] == 18);
            rgba(rep, 8, 9, c);
            CHECK(c[3] >= 20 && c[3] <= 30 && (dark ? (c[0] >= 250 && c[1] >= 250 && c[2] >= 250) : (c[0] <= 5 && c[1] <= 5 && c[2] <= 5)));
            rgba(rep, 2, 9, c);
            CHECK(c[3] >= 20 && c[3] <= 30);
            CHECK(inkCoverage(rep, 9, 15) == 14);
            rep = render(NSButtonTypeSwitch, NSControlSizeRegular, NSControlStateValueOff, YES, YES);
            rgba(rep, 8, 9, c);
            CHECK(c[3] >= 44 && c[3] <= 56 && (dark ? (c[0] >= 250 && c[1] >= 250 && c[2] >= 250) : (c[0] <= 5 && c[1] <= 5 && c[2] <= 5)));

            // on: accent mixed 2.4% toward ink, white checkmark; pressed shifts 20% toward ink
            rep = render(NSButtonTypeSwitch, NSControlSizeRegular, NSControlStateValueOn, NO, YES);
            rgba(rep, 4, 4, c);
            CHECK(near(c, accent[0], accent[1], accent[2], 8));
            int whiteMarks = 0;
            for (int y = 4; y <= 14; y++)
                for (int x = 4; x <= 12; x++) {
                    rgba(rep, x, y, c);
                    if (c[3] > 240 && c[0] > 220 && c[1] > 220 && c[2] > 220)
                        whiteMarks++;
                }
            CHECK(whiteMarks >= 4);
            rep = render(NSButtonTypeSwitch, NSControlSizeRegular, NSControlStateValueOn, YES, YES);
            rgba(rep, 4, 4, c);
            CHECK(near(c, pressedAccent[0], pressedAccent[1], pressedAccent[2], 10));

            // mixed: accent with a white bar
            rep = render(NSButtonTypeSwitch, NSControlSizeRegular, NSControlStateValueMixed, NO, YES);
            rgba(rep, 4, 4, c);
            CHECK(near(c, accent[0], accent[1], accent[2], 8));
            rgba(rep, 8, 9, c);
            CHECK(c[3] > 240 && c[0] > 220 && c[1] > 220 && c[2] > 220);

            // control sizes: 12 and 10 points
            CHECK(inkCoverage(render(NSButtonTypeSwitch, NSControlSizeSmall, NSControlStateValueOff, NO, YES), 9, 15) == 12);
            CHECK(inkCoverage(render(NSButtonTypeSwitch, NSControlSizeMini, NSControlStateValueOff, NO, YES), 9, 15) == 10);

            // radio button: 16 point circle (14/10 for small/mini), accent with white dot when on, ink 25 when off
            rep = render(NSButtonTypeRadio, NSControlSizeRegular, NSControlStateValueOn, NO, YES);
            rgba(rep, 4, 9, c);
            CHECK(near(c, accent[0], accent[1], accent[2], 8));
            rgba(rep, 8, 9, c);
            CHECK(near(c, 255, 255, 255, 12));
            CHECK(inkCoverage(rep, 9, 128) == 16);
            rep = render(NSButtonTypeRadio, NSControlSizeRegular, NSControlStateValueOff, NO, YES);
            rgba(rep, 8, 9, c);
            CHECK(c[3] >= 20 && c[3] <= 30 && (dark ? (c[0] >= 250 && c[1] >= 250 && c[2] >= 250) : (c[0] <= 5 && c[1] <= 5 && c[2] <= 5)));
            CHECK(inkCoverage(rep, 9, 15) == 16);
            CHECK(inkCoverage(render(NSButtonTypeRadio, NSControlSizeSmall, NSControlStateValueOff, NO, YES), 9, 15) == 14);
            CHECK(inkCoverage(render(NSButtonTypeRadio, NSControlSizeMini, NSControlStateValueOff, NO, YES), 9, 15) == 10);

            // disabled: off uses ink 13, on uses ink 18 beside the mark
            rep = render(NSButtonTypeSwitch, NSControlSizeRegular, NSControlStateValueOff, NO, NO);
            rgba(rep, 8, 9, c);
            CHECK(c[3] >= 9 && c[3] <= 17);
            rep = render(NSButtonTypeSwitch, NSControlSizeRegular, NSControlStateValueOn, NO, NO);
            rgba(rep, 4, 4, c);
            CHECK(c[3] >= 14 && c[3] <= 23);
            int disabledMark = 0;
            for (int y = 4; y <= 14; y++)
                for (int x = 4; x <= 12; x++) {
                    rgba(rep, x, y, c);
                    if (c[3] >= 50)
                        disabledMark++;
                }
            CHECK(disabledMark >= 4);

            // without the accent colour in a window that is not the key window (macOS 27.3)
            gActive = NO;
            rep = renderIn(inactiveWindow, NSButtonTypeSwitch, NSControlSizeRegular, NSControlStateValueOn, NO, YES);
            rgba(rep, 4, 4, c);
            CHECK(abs(c[0] - (dark ? 255 : 0)) <= 8 && abs(c[2] - c[0]) <= 4 && abs(c[3] - 36) <= 6);
            gActive = YES;
        }
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        [inactiveWindow setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];

        // the title starts clear of the box: column 17 (the box ends at 15 or 16, the title and its ink start at 18 or later) are empty
        for (int radio = 0; radio < 2; radio++) {
            NSButton *titled = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];
            [[window contentView] addSubview: titled];
            [titled setButtonType: radio ? NSButtonTypeRadio : NSButtonTypeSwitch];
            [titled setTitle: @"Option"];
            NSBitmapImageRep *tr = bitmapRepOnePixelPerPoint([titled bounds]);
            [titled cacheDisplayInRect: [titled bounds] toBitmapImageRep: tr];
            [titled removeFromSuperview];
            int inkAfter = 0;
            for (int x = 17; x < 18; x++)
                for (int y = 0; y < 20; y++) {
                    rgba(tr, x, y, c);
                    inkAfter += c[3] > 30;
                }
            CHECK(inkAfter == 0);
            int firstInk = -1;
            for (int x = 18; x < 40 && firstInk < 0; x++)
                for (int y = 0; y < 20; y++) {
                    rgba(tr, x, y, c);
                    if (c[3] > 30) { firstInk = x; break; }
                }
            CHECK(firstInk >= 18 && firstInk <= 22);
        }

        // a button with the Return key equivalent becomes the window's default button on its own (observed on
        // Mac OS X 10.14.4 and macOS 26.7.3); one added to the window later does not take over, one given the key equivalent in the window does
        {
            NSWindow *plain = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                          styleMask: NSWindowStyleMaskTitled
                                                            backing: NSBackingStoreBuffered
                                                              defer: NO];
            NSButton *ok = [NSButton buttonWithTitle: @"OK" target: nil action: nil];
            [ok setKeyEquivalent: @"\r"];
            [[plain contentView] addSubview: ok];
            CHECK([plain defaultButtonCell] == [ok cell]);
            NSButton *other = [NSButton buttonWithTitle: @"Other" target: nil action: nil];
            [[plain contentView] addSubview: other];
            [other setKeyEquivalent: @"\r"];
            CHECK([plain defaultButtonCell] == [other cell]);
            NSButton *early = [NSButton buttonWithTitle: @"Early" target: nil action: nil];
            [early setKeyEquivalent: @"\r"];
            [[plain contentView] addSubview: early];
            CHECK([plain defaultButtonCell] == [other cell]);
            NSButton *late = [NSButton buttonWithTitle: @"Late" target: nil action: nil];
            NSWindow *second = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                           styleMask: NSWindowStyleMaskTitled
                                                             backing: NSBackingStoreBuffered
                                                               defer: NO];
            [[second contentView] addSubview: late];
            CHECK([second defaultButtonCell] == nil);
            [late setKeyEquivalent: @"\r"];
            CHECK([second defaultButtonCell] == [late cell]);
        }

        // rounded push button (macOS 27): flat translucent ink (20 normal, 50 pressed, 10 disabled),
        // flat accent color when default in a key window or when toggled on (alpha ~176/255 when disabled),
        // no outline and no shadow row.
        for (int dark = 0; dark < 2; dark++) {
            NSAppearance *appearance = [NSAppearance appearanceNamed: dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            int ink = dark ? 255 : 0;
            int accent[4];
            expectedToggleAccent(dark, 0.0, accent);
            [window setAppearance: appearance];
            [inactiveWindow setAppearance: appearance];

            int top, bottom;
            NSBitmapImageRep *rep = renderPush(NO, NO, YES);
            pushRows(rep, 10, &top, &bottom);
            CHECK(top >= 0 && bottom - top >= 18 && bottom - top <= 22);
            // Flat fill: edge row matches interior row (no outline or shadow row)
            rgba(rep, 10, top + 5, c);
            CHECK(abs(c[0] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);
            rgba(rep, 10, top + 1, c);
            CHECK(abs(c[0] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);

            // Default button in key window: flat accent fill + white title contrast
            rep = renderPush(YES, NO, YES);
            pushRows(rep, 10, &top, &bottom);
            rgba(rep, 10, top + 2, c);
            CHECK(near(c, accent[0], accent[1], accent[2], 8));
            rgba(rep, 10, bottom - 2, c);
            CHECK(near(c, accent[0], accent[1], accent[2], 8));
            int whiteTitle = 0;
            for (int y = top + 2; y < bottom - 2; y++)
                for (int x = 20; x < 60; x++) {
                    rgba(rep, x, y, c);
                    if (c[3] > 200 && c[0] > 220 && c[1] > 220 && c[2] > 220)
                        whiteTitle++;
                }
            CHECK(whiteTitle >= 8);

            // Pressed plain push button: translucent ink 50/255 (NOT blue)
            rep = renderPush(NO, YES, YES);
            pushRows(rep, 10, &top, &bottom);
            rgba(rep, 10, top + 5, c);
            CHECK(abs(c[0] - ink) <= 6 && abs(c[2] - ink) <= 6 && c[3] >= 42 && c[3] <= 58);

            // Disabled plain push button: translucent ink 10/255
            rep = renderPush(NO, NO, NO);
            pushRows(rep, 10, &top, &bottom);
            rgba(rep, 10, top + 5, c);
            CHECK(abs(c[0] - ink) <= 10 && c[3] >= 5 && c[3] <= 16);

            // On-state push button: accent fill; disabled on-state: accent at alpha ~176/255
            rep = renderPushState(NO, NO, YES, YES);
            pushRows(rep, 10, &top, &bottom);
            rgba(rep, 10, top + 5, c);
            if (!near(c, accent[0], accent[1], accent[2], 8))
                fprintf(stderr, "  dark=%d on-push got (%d,%d,%d,%d) want (%d,%d,%d,255)\n", dark, c[0], c[1], c[2], c[3], accent[0], accent[1], accent[2]);
            CHECK(near(c, accent[0], accent[1], accent[2], 8));
            rep = renderPushState(NO, NO, NO, YES);
            pushRows(rep, 10, &top, &bottom);
            rgba(rep, 10, top + 5, c);
            CHECK(c[3] >= 165 && c[3] <= 188 && abs(c[2] - accent[2]) <= 12);

            // Default button in inactive window: plain translucent ink 20/255
            gActive = NO;
            NSWindow *saved = window;
            window = inactiveWindow;
            rep = renderPush(YES, NO, YES);
            pushRows(rep, 10, &top, &bottom);
            rgba(rep, 10, top + 5, c);
            CHECK(abs(c[0] - ink) <= 5 && c[3] >= 14 && c[3] <= 26);
            // one that is on has a stronger ink there, no accent colour (macOS 27.3)
            rep = renderPushState(NO, NO, YES, YES);
            pushRows(rep, 10, &top, &bottom);
            rgba(rep, 10, top + 5, c);
            CHECK(abs(c[0] - ink) <= 5 && abs(c[3] - 32) <= 4);
            window = saved;
            gActive = YES;
        }
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        [inactiveWindow setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
