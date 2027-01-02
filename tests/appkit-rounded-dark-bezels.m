// Copyright (C) 2026 Lubos Dolezel
//
// Under NSAppearanceNameDarkAqua the bezels that NSButtonCell, NSPopUpButtonCell and textured NSSegmentedCell draw
// are dark: light-on-dark translucent bezels with light titles (a dark title on the light on-state bezel of textured
// and recessed buttons), and the Aqua appearance keeps its light bezels. Each style and state is rendered into a
// bitmap over a mid-dark backdrop with -cacheDisplayInRect:toBitmapImageRep:, the luminance of the bezel is sampled
// beside the title and the title's contrast with it is measured.
// Expected luminance ranges follow renders of the same buttons on macOS 10.14.4 (black-box observation; the dark
// bezels are QUIRK-tagged drawing in NSGraphicsStyle, NSButtonCell and NSSegmentedCell).
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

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

static int failures, checks;
#define CHECK(c, ...) do { checks++; if (!(c)) { fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)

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

@interface Backdrop : NSView
@end
@implementation Backdrop
- (void) drawRect: (NSRect) r {
    [[NSColor colorWithCalibratedWhite: 50 / 255.0 alpha: 1] setFill];
    NSRectFill([self bounds]);
}
@end

static NSWindow *aqua, *dark;

static double luma(NSBitmapImageRep *rep, int x, int y) {
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];

    return 0.299 * [c redComponent] + 0.587 * [c greenComponent] + 0.114 * [c blueComponent];
}

typedef struct { double bezel, minLuma, maxLuma; } Sample;

// renders view over the backdrop; returns the bitmap (the view sits at (8, 8) of a 16 point larger backdrop)
static NSBitmapImageRep *render(NSWindow *window, NSView *view) {
    NSRect vf = [view frame];
    Backdrop *box = [[Backdrop alloc] initWithFrame: NSMakeRect(0, 0, vf.size.width + 16, vf.size.height + 16)];

    [view setFrameOrigin: NSMakePoint(8, 8)];
    [box addSubview: view];
    [[window contentView] setSubviews: @[]];
    [window setContentSize: [box frame].size];
    [[window contentView] addSubview: box];
    [box displayIfNeeded];
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([box bounds]);
    [box cacheDisplayInRect: [box bounds] toBitmapImageRep: rep];
    [view removeFromSuperview];
    return rep;
}

// the bezel luminance at the left of the control, the darkest and brightest pixels of the title area
static Sample measure(NSBitmapImageRep *rep, int width, int height) {
    Sample s = {luma(rep, 8 + 12, 8 + height / 2), 1, 0};

    for (int x = 8 + width * 0.3; x < 8 + width * 0.7; x++)
        for (int y = 8 + height * 0.3; y < 8 + height * 0.7; y++) {
            double l = luma(rep, x, y);

            s.minLuma = MIN(s.minLuma, l);
            s.maxLuma = MAX(s.maxLuma, l);
        }
    return s;
}

enum { Normal, Pressed, Disabled, On };
static const char *stateNames[] = {"normal", "pressed", "disabled", "on"};

static NSButton *makeButton(NSInteger bezel, NSInteger type, int state, NSString *title) {
    NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 96, 32)];

    [b setButtonType: type];
    [b setBezelStyle: bezel];
    [b setTitle: title];
    if (state == Pressed) [[b cell] setHighlighted: YES];
    if (state == Disabled) [b setEnabled: NO];
    if (state == On) [b setState: NSOnState];
    return b;
}

// Checks one button style and state: the bezel luminance is in [lo, hi] in the dark appearance (and at least litMin
// in Aqua), and the title is lighter (titleLighter) or darker than the bezel by at least 0.25 in the dark appearance.
static void checkButton(const char *name, NSInteger bezel, NSInteger type, int state, double lo, double hi, double litMin,
                        int titleLighter)
{
    NSBitmapImageRep *d = render(dark, makeButton(bezel, type, state, @"Push"));
    NSBitmapImageRep *a = render(aqua, makeButton(bezel, type, state, @"Push"));
    Sample sd = measure(d, 96, 32), sa = measure(a, 96, 32);

    CHECK(sd.bezel >= lo && sd.bezel <= hi, "%s %s dark bezel luma %.2f not in [%.2f, %.2f]", name, stateNames[state], sd.bezel, lo, hi);
    if (litMin >= 0)
        CHECK(sa.bezel >= litMin, "%s %s Aqua bezel luma %.2f below %.2f", name, stateNames[state], sa.bezel, litMin);
    if (titleLighter > 0)
        CHECK(sd.maxLuma - sd.bezel >= 0.25, "%s %s dark title (max %.2f) not lighter than the bezel (%.2f)", name, stateNames[state], sd.maxLuma, sd.bezel);
    else if (titleLighter < 0)
        CHECK(sd.bezel - sd.minLuma >= 0.25, "%s %s dark title (min %.2f) not darker than the bezel (%.2f)", name, stateNames[state], sd.minLuma, sd.bezel);
}

static void testButtons(void) {
    // rounded push button: flat translucent ink (20/255 normal, 10/255 disabled, 50/255 pressed) over 50/255 backdrop
    // dark: 0.259 normal, 0.228 disabled, 0.354 pressed; aqua: 0.181 normal (darker than backdrop, black ink)
    checkButton("rounded", NSRoundedBezelStyle, NSMomentaryPushInButton, Normal, 0.23, 0.30, -1, 1);
    checkButton("rounded", NSRoundedBezelStyle, NSMomentaryPushInButton, Disabled, 0.21, 0.26, -1, 0);
    {
        NSBitmapImageRep *a = render(aqua, makeButton(NSRoundedBezelStyle, NSMomentaryPushInButton, Normal, @"Push"));
        Sample sa = measure(a, 96, 32);

        CHECK(sa.bezel >= 0.14 && sa.bezel < 50 / 255.0 - 0.005, "rounded normal Aqua bezel luma %.3f (expected translucent black ink)", sa.bezel);
    }
    // pressed: stronger translucent ink (NOT blue) in both appearances, with light title in dark mode
    {
        NSBitmapImageRep *d = render(dark, makeButton(NSRoundedBezelStyle, NSMomentaryPushInButton, Pressed, @"Push"));
        NSColor *c = [[d colorAtX: 20 y: 8 + 16] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        Sample s = measure(d, 96, 32);

        CHECK(s.bezel >= 0.31 && s.bezel <= 0.41, "rounded pressed dark bezel luma %.2f not in [0.31, 0.41]", s.bezel);
        CHECK(fabs([c blueComponent] - [c redComponent]) < 0.05, "rounded pressed dark should be neutral ink, not blue");
        CHECK(s.maxLuma - s.bezel >= 0.25, "rounded pressed dark title not light (%.2f on %.2f)", s.maxLuma, s.bezel);
    }
    checkButton("regularsquare", NSRegularSquareBezelStyle, NSMomentaryPushInButton, Normal, 0.23, 0.30, -1, 1);
    checkButton("regularsquare", NSRegularSquareBezelStyle, NSMomentaryPushInButton, Pressed, 0.31, 0.41, -1, 1);
    checkButton("regularsquare", NSRegularSquareBezelStyle, NSMomentaryPushInButton, Disabled, 0.21, 0.26, -1, 0);
    {
        NSBitmapImageRep *a = render(aqua, makeButton(NSRegularSquareBezelStyle, NSMomentaryPushInButton, Normal, @"Push"));
        Sample sa = measure(a, 96, 32);

        CHECK(sa.bezel >= 0.14 && sa.bezel < 50 / 255.0 - 0.005, "regularsquare normal Aqua bezel luma %.3f (expected translucent black ink)", sa.bezel);
    }
    checkButton("shadowless", NSShadowlessSquareBezelStyle, NSMomentaryPushInButton, Normal, 0.23, 0.30, -1, 1);
    checkButton("shadowless", NSShadowlessSquareBezelStyle, NSMomentaryPushInButton, Pressed, 0.31, 0.41, -1, 1);
    checkButton("shadowless", NSShadowlessSquareBezelStyle, NSMomentaryPushInButton, Disabled, 0.21, 0.26, -1, 0);
    {
        NSBitmapImageRep *a = render(aqua, makeButton(NSShadowlessSquareBezelStyle, NSMomentaryPushInButton, Normal, @"Push"));
        Sample sa = measure(a, 96, 32);

        CHECK(sa.bezel >= 0.14 && sa.bezel < 50 / 255.0 - 0.005, "shadowless normal Aqua bezel luma %.3f (expected translucent black ink)", sa.bezel);
    }
    if (dyld_get_program_sdk_version() >= 0x001a0000) {
        // SDK 26+ textured rounded buttons keep the measured macOS 26.1 flat 5% outline/fill look.
        checkButton("textured", NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, Normal, 0.18, 0.22, -1, 1);
        checkButton("textured", NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, Pressed, 0.22, 0.26, -1, 1);
        checkButton("textured", NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, Disabled, 0.18, 0.22, -1, 0);
        checkButton("textured", NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, On, 0.22, 0.26, -1, 1);
        NSBitmapImageRep *d = render(dark, makeButton(NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, Normal, @"Push"));
        double edge = MAX(luma(d, 8 + 1, 8 + 16), luma(d, 8 + 2, 8 + 16));
        CHECK(edge > 50 / 255.0 + 0.015, "textured SDK 26+ dark outline luma %.3f not brighter than backdrop", edge);
    } else {
        checkButton("textured", NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, Normal, 0.23, 0.30, -1, 1);
        checkButton("textured", NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, Pressed, 0.31, 0.41, -1, 1);
        checkButton("textured", NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, Disabled, 0.21, 0.26, -1, 0);
        checkButton("textured", NSTexturedRoundedBezelStyle, NSPushOnPushOffButton, On, 0.31, 0.41, -1, 1);
    }
    checkButton("texturedsquare", NSTexturedSquareBezelStyle, NSPushOnPushOffButton, Normal, 0.23, 0.30, -1, 1);
    checkButton("texturedsquare", NSTexturedSquareBezelStyle, NSPushOnPushOffButton, On, 0.31, 0.41, -1, 1);
    checkButton("recessed", NSRecessedBezelStyle, NSPushOnPushOffButton, Normal, 0.23, 0.30, -1, 1);
    checkButton("recessed", NSRecessedBezelStyle, NSPushOnPushOffButton, Pressed, 0.31, 0.41, -1, 1);
    checkButton("recessed", NSRecessedBezelStyle, NSPushOnPushOffButton, On, 0.27, 0.35, -1, 1);
    // round rect: flat translucent ink fill (same as push button); the title is light
    checkButton("roundrect", NSRoundRectBezelStyle, NSPushOnPushOffButton, Normal, 0.23, 0.30, -1, 1);
    checkButton("roundrect", NSRoundRectBezelStyle, NSPushOnPushOffButton, On, 0.31, 0.41, -1, 1);
    checkButton("roundrect", NSRoundRectBezelStyle, NSPushOnPushOffButton, Disabled, 0.21, 0.26, -1, 0);
}

static void testToggles(void) {
    for (int radio = 0; radio < 2; radio++)
        for (int on = 0; on < 2; on++) {
            NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 96, 20)];
            [b setButtonType: radio ? NSRadioButton : NSSwitchButton];
            [b setTitle: @"Title"];
            if (on) [b setState: NSOnState];
            NSBitmapImageRep *d = render(dark, b);
            // the box of the 14 or 16 point box sits 2 points in from the left; sample off its centre, left of the mark
            double l = luma(d, 8 + 2 + 3, 8 + 10);

            if (!on)
                CHECK(l >= 0.22 && l <= 0.36, "%s off dark box luma %.2f", radio ? "radio" : "checkbox", l);
            // the title is light in the dark appearance
            double maxTitle = 0;
            for (int x = 8 + 22; x < 8 + 60; x++)
                for (int y = 8 + 4; y < 8 + 16; y++)
                    maxTitle = MAX(maxTitle, luma(d, x, y));
            CHECK(maxTitle > 0.7, "%s dark title not light (%.2f)", radio ? "radio" : "checkbox", maxTitle);
            if (!on) {
                NSButton *b2 = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 96, 20)];
                [b2 setButtonType: radio ? NSRadioButton : NSSwitchButton];
                [b2 setTitle: @"Title"];
                NSBitmapImageRep *a = render(aqua, b2);
                double al = luma(a, 8 + 2 + 3, 8 + 10);
                CHECK(al < 50 / 255.0 - 0.008 && al > 0.12, "%s off Aqua box luma %.3f (expected translucent black ink over 50/255 backdrop)", radio ? "radio" : "checkbox", al);
            }
        }
}

static void testPopUp(void) {
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 96, 26) pullsDown: NO];
    [p addItemsWithTitles: @[@"Pop", @"Two"]];
    NSBitmapImageRep *d = render(dark, p);
    // left of the title, in the body of the bezel (20/255 white over 50/255 backdrop = ~0.259)
    double l = luma(d, 8 + 8, 8 + 13);
    CHECK(l >= 0.23 && l <= 0.30, "popup dark bezel luma %.2f", l);
    // the chevrons are light on the dark translucent bezel
    double brightest = 0;
    for (int x = 8 + 96 - 18; x < 8 + 96 - 8; x++)
        for (int y = 8 + 4; y < 8 + 22; y++)
            brightest = MAX(brightest, luma(d, x, y));
    CHECK(brightest > 0.65, "popup dark chevrons luma %.2f", brightest);

    NSPopUpButton *t = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 96, 26) pullsDown: NO];
    [t setBezelStyle: NSTexturedRoundedBezelStyle];
    [t addItemsWithTitles: @[@"Pop", @"Two"]];
    d = render(dark, t);
    l = luma(d, 8 + 4, 8 + 13);
    CHECK(l >= 0.23 && l <= 0.30, "textured popup dark bezel luma %.2f", l);
    brightest = 0;
    for (int x = 8 + 96 - 18; x < 8 + 96 - 3; x++)
        for (int y = 8 + 4; y < 8 + 22; y++)
            brightest = MAX(brightest, luma(d, x, y));
    CHECK(brightest - l > 0.3, "textured popup dark chevrons are not light on the bezel (%.2f on %.2f)", brightest, l);

    NSPopUpButton *b = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 96, 26) pullsDown: NO];
    [b setBordered: NO];
    [b addItemsWithTitles: @[@"Pop", @"Two"]];
    d = render(dark, b);
    brightest = 0;
    for (int x = 8 + 96 - 20; x < 8 + 96 - 2; x++)
        for (int y = 8 + 4; y < 8 + 22; y++)
            brightest = MAX(brightest, luma(d, x, y));
    CHECK(brightest > 0.65, "borderless popup dark chevrons luma %.2f", brightest);
}

static void testSegments(void) {
    NSSegmentedControl *s = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 150, 26)];
    [s setSegmentCount: 3];
    for (int i = 0; i < 3; i++) {
        [s setLabel: [NSString stringWithFormat: @"S%d", i] forSegment: i];
        [s setWidth: 48 forSegment: i];
    }
    [s setSegmentStyle: NSSegmentStyleTexturedRounded];
    [s setTrackingMode: NSSegmentSwitchTrackingSelectOne];
    [s setSelectedSegment: 1];
    NSBitmapImageRep *d = render(dark, s);
    double unselected = luma(d, 8 + 4, 8 + 13), selected = luma(d, 8 + 48 + 6, 8 + 13);

    CHECK(unselected >= 0.23 && unselected <= 0.30, "textured segment dark bezel luma %.2f", unselected);
    CHECK(selected >= 0.31 && selected <= 0.41 && selected > unselected + 0.06, "selected textured segment is not lighter (%.2f vs %.2f)", selected, unselected);
    // both selected and unselected labels stay light on the translucent dark strip
    double maxSel = 0, maxOther = 0;
    for (int x = 8 + 48 + 14; x < 8 + 48 + 34; x++)
        for (int y = 8 + 6; y < 8 + 20; y++)
            maxSel = MAX(maxSel, luma(d, x, y));
    for (int x = 8 + 14; x < 8 + 34; x++)
        for (int y = 8 + 6; y < 8 + 20; y++)
            maxOther = MAX(maxOther, luma(d, x, y));
    CHECK(maxSel - selected > 0.25, "selected segment label not light (%.2f on %.2f)", maxSel, selected);
    CHECK(maxOther - unselected > 0.25, "segment label not light (%.2f on %.2f)", maxOther, unselected);
}

int main(void) {
    @autoreleasepool {
        [ActiveApp sharedApplication];
        aqua = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100) styleMask: NSTitledWindowMask
                                                 backing: NSBackingStoreBuffered defer: NO];
        dark = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100) styleMask: NSTitledWindowMask
                                                 backing: NSBackingStoreBuffered defer: NO];
        [aqua setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        [dark setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
        testButtons();
        testToggles();
        testPopUp();
        testSegments();
    }
    printf("%s: %d checks, %d failures\n", failures ? "FAIL" : "PASS", checks, failures);
    return failures != 0;
}
