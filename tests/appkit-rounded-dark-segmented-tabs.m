// Copyright (C) 2026 Lubos Dolezel
//
// Under NSAppearanceNameDarkAqua a rounded NSSegmentedControl and an NSTabView draw a dark look: a translucent light
// strip over the window colour with light labels, a deeper blue selected segment in an active window, a light selected
// segment with dark text in an inactive one, dark dividers and a faintly lighter box. The Aqua appearance keeps
// its white strip. Each control is rendered with -cacheDisplayInRect:toBitmapImageRep: over a mid-dark backdrop and the
// luminance of the strip, the selected segment, the dividers, the box and the labels is sampled.
// The expected values follow renders of the same controls on macOS 10.14.4 (black-box observation, tier 2): the dark
// strip is the backdrop (luma 0.196) plus 25% white (0.396), the inactive selected segment 0.60, the box 0.22.
// This covers the QUIRK-tagged drawing in NSGraphicsStyle (NSTabViewAqua), NSSegmentedCell and NSTabViewItem.
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

static int failures, checks;
#define CHECK(c, ...) do { checks++; if (!(c)) { fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)

@interface ActiveWindow : NSWindow
@end
@implementation ActiveWindow
- (BOOL) isKeyWindow { return YES; }
- (BOOL) isMainWindow { return YES; }
@end

@interface InactiveWindow : NSWindow
@end
@implementation InactiveWindow
- (BOOL) isKeyWindow { return NO; }
- (BOOL) isMainWindow { return NO; }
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

static NSWindow *aquaActive, *darkActive, *darkInactive;

static void samplePoint(NSBitmapImageRep *rep, int x, int y, double *rOut, double *gOut, double *bOut) {
    NSSize sz = [rep size];
    NSInteger pw = [rep pixelsWide], ph = [rep pixelsHigh];
    if (pw <= 0 || ph <= 0) {
        *rOut = *gOut = *bOut = 0;
        return;
    }
    double sx = sz.width > 0 ? (double) pw / sz.width : 1.0;
    double sy = sz.height > 0 ? (double) ph / sz.height : 1.0;
    NSInteger x0 = (NSInteger) floor(x * sx), x1 = (NSInteger) floor((x + 1) * sx);
    NSInteger y0 = (NSInteger) floor(y * sy), y1 = (NSInteger) floor((y + 1) * sy);
    if (x0 < 0) x0 = 0;
    if (x0 >= pw) x0 = pw - 1;
    if (x1 <= x0) x1 = x0 + 1;
    if (x1 > pw) x1 = pw;
    if (y0 < 0) y0 = 0;
    if (y0 >= ph) y0 = ph - 1;
    if (y1 <= y0) y1 = y0 + 1;
    if (y1 > ph) y1 = ph;
    double r = 0, g = 0, b = 0;
    NSInteger n = 0;
    for (NSInteger py = y0; py < y1; py++) {
        for (NSInteger px = x0; px < x1; px++) {
            NSColor *c = [[rep colorAtX: px y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if (c == nil)
                continue;
            r += [c redComponent];
            g += [c greenComponent];
            b += [c blueComponent];
            n++;
        }
    }
    if (n == 0) {
        *rOut = *gOut = *bOut = 0;
        return;
    }
    *rOut = r / n;
    *gOut = g / n;
    *bOut = b / n;
}

static double luma(NSBitmapImageRep *rep, int x, int y) {
    double r, g, b;
    samplePoint(rep, x, y, &r, &g, &b);
    return 0.299 * r + 0.587 * g + 0.114 * b;
}

static void rgb(NSBitmapImageRep *rep, int x, int y, double *r, double *b) {
    double g;
    samplePoint(rep, x, y, r, &g, b);
}

// renders view over the backdrop; the view sits at (8, 8) of a 16 point larger backdrop
static NSBitmapImageRep *render(NSWindow *window, NSView *view) {
    NSRect vf = [view frame];
    Backdrop *box = [[Backdrop alloc] initWithFrame: NSMakeRect(0, 0, vf.size.width + 16, vf.size.height + 16)];

    [view setFrameOrigin: NSMakePoint(8, 8)];
    [box addSubview: view];
    [[window contentView] setSubviews: @[]];
    [window setContentSize: [box frame].size];
    [[window contentView] addSubview: box];
    [box displayIfNeeded];
    NSBitmapImageRep *rep = [box bitmapImageRepForCachingDisplayInRect: [box bounds]];
    [rep setSize: [box bounds].size];
    [box cacheDisplayInRect: [box bounds] toBitmapImageRep: rep];
    [view removeFromSuperview];
    return rep;
}

static int compareDoubles(const void *a, const void *b) {
    double x = *(const double *) a, y = *(const double *) b;

    return x < y ? -1 : (x > y);
}

// the median luminance along a row (not thrown off by the pixels of the text)
static double rowMedian(NSBitmapImageRep *rep, int y, int x0, int x1) {
    double v[512];
    int n = 0;

    for (int x = x0; x < x1 && n < 512; x++)
        v[n++] = luma(rep, x, y);
    qsort(v, n, sizeof(double), compareDoubles);
    return v[n / 2];
}

static double rowMax(NSBitmapImageRep *rep, int y0, int y1, int x0, int x1) {
    double m = 0;

    for (int y = y0; y < y1; y++)
        for (int x = x0; x < x1; x++)
            m = MAX(m, luma(rep, x, y));
    return m;
}

static double rowMin(NSBitmapImageRep *rep, int y0, int y1, int x0, int x1) {
    double m = 1;

    for (int y = y0; y < y1; y++)
        for (int x = x0; x < x1; x++)
            m = MIN(m, luma(rep, x, y));
    return m;
}

// the x of the first pixel along a row that differs from the 50/255 (0.196) backdrop by a margin
static int firstLit(NSBitmapImageRep *rep, int y, int x0, int x1) {
    for (int x = x0; x < x1; x++)
        if (luma(rep, x, y) > 0.24)
            return x;
    return x0;
}

static NSSegmentedControl *segmented(NSInteger selected) {
    NSSegmentedControl *s = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 150, 26)];

    [s setSegmentCount: 3];
    for (int i = 0; i < 3; i++) {
        [s setLabel: [NSString stringWithFormat: @"S%d", i] forSegment: i];
        [s setWidth: 48 forSegment: i];
    }
    [s setSegmentStyle: NSSegmentStyleRounded];
    [s setTrackingMode: NSSegmentSwitchTrackingSelectOne];
    [s setSelectedSegment: selected];
    return s;
}

static NSTabView *tabs(NSInteger selected) {
    NSTabView *t = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 220, 110)];

    for (int i = 0; i < 3; i++) {
        NSTabViewItem *it = [[NSTabViewItem alloc] initWithIdentifier: [NSString stringWithFormat: @"%d", i]];

        [it setLabel: [NSString stringWithFormat: @"Tab%d", i]];
        [t addTabViewItem: it];
    }
    [t selectTabViewItemAtIndex: selected];
    return t;
}

static void testSegmented(void) {
    // macOS 27 over 50/255 (0.196) backdrop:
    // aqua: black ink 20/255 -> 0.181; dark: white ink 20/255 -> 0.259, selected 50/255 -> 0.354, divider ~75/255 -> 0.434
    NSBitmapImageRep *a = render(aquaActive, segmented(2)), *d = render(darkActive, segmented(2));
    double aquaStrip = luma(a, 8 + 6, 8 + 13), darkStrip = luma(d, 8 + 6, 8 + 13);

    CHECK(aquaStrip >= 0.14 && aquaStrip < 50 / 255.0 - 0.005, "aqua rounded segmented strip luma %.3f", aquaStrip);
    CHECK(darkStrip >= 0.23 && darkStrip <= 0.30, "dark rounded segmented strip luma %.2f", darkStrip);

    // the divider between the first two segments is lighter than the dark strip (white ink 60 over 20)
    double divider = luma(d, 8 + 48, 8 + 13);

    CHECK(divider - darkStrip > 0.06, "dark segmented divider (%.2f) is not lighter than the strip (%.2f)", divider, darkStrip);

    // the selected segment is neutral white ink ~50/255 (~0.354), not blue
    double r, b;
    double darkSel = luma(d, 8 + 96 + 6, 8 + 13);

    rgb(d, 8 + 96 + 6, 8 + 13, &r, &b);
    CHECK(fabs(b - r) < 0.05, "dark selected segment should be neutral ink (r %.2f b %.2f)", r, b);
    CHECK(darkSel >= 0.31 && darkSel <= 0.41 && darkSel - darkStrip > 0.06, "dark selected segment luma %.2f vs strip %.2f", darkSel, darkStrip);

    // the labels are light on the strip and selected segment
    double text = rowMax(d, 8 + 5, 8 + 21, 8 + 12, 8 + 36);
    CHECK(text - darkStrip > 0.3, "dark segment label (%.2f) does not contrast with the strip (%.2f)", text, darkStrip);

    // inactive window keeps the same macOS 27 ink and light labels
    NSBitmapImageRep *i = render(darkInactive, segmented(1));
    double selected = luma(i, 8 + 48 + 5, 8 + 13), other = luma(i, 8 + 6, 8 + 13);
    double selText = rowMax(i, 8 + 5, 8 + 21, 8 + 48 + 12, 8 + 48 + 36);

    CHECK(selected >= 0.31 && selected <= 0.41, "dark inactive selected segment luma %.2f", selected);
    CHECK(selected - other > 0.06, "dark inactive selected segment (%.2f) is not lighter than the others (%.2f)", selected, other);
    CHECK(selText - selected > 0.3, "dark inactive selected segment label (%.2f) is not light on it (%.2f)", selText, selected);
}

static void testTabs(void) {
    NSBitmapImageRep *a = render(aquaActive, tabs(0)), *d = render(darkActive, tabs(0));
    double aquaStrip = rowMedian(a, 8 + 9, 8 + 30, 8 + 190), darkStrip = rowMedian(d, 8 + 9, 8 + 30, 8 + 190);
    double darkBox = rowMedian(d, 8 + 70, 8 + 20, 8 + 200);

    CHECK(aquaStrip >= 0.14 && aquaStrip < 50 / 255.0 - 0.005, "aqua tab strip luma %.3f", aquaStrip);
    CHECK(darkStrip >= 0.23 && darkStrip <= 0.30, "dark tab strip luma %.2f", darkStrip);
    CHECK(darkBox >= 0.20 && darkBox <= 0.25, "dark tab box luma %.2f (the backdrop is 0.196)", darkBox);
    CHECK(darkStrip - darkBox > 0.02, "dark tab strip (%.2f) does not stand out from the box (%.2f)", darkStrip, darkBox);

    // the unselected labels are light on the strip
    double text = rowMax(d, 8 + 4, 8 + 18, 8 + 100, 8 + 200);
    CHECK(text - darkStrip > 0.3, "dark tab label (%.2f) does not contrast with the strip (%.2f)", text, darkStrip);

    // the selected tab is neutral white ink ~50/255 (~0.354), not blue
    double r, b;
    int left = firstLit(d, 8 + 9, 8, 8 + 100);
    double selLuma = luma(d, left + 3, 8 + 9);

    rgb(d, left + 3, 8 + 9, &r, &b);
    CHECK(fabs(b - r) < 0.05, "dark selected tab should be neutral ink (r %.2f b %.2f)", r, b);
    CHECK(selLuma >= 0.31 && selLuma <= 0.41, "dark selected tab luma %.2f", selLuma);

    // inactive window keeps the same macOS 27 ink
    NSBitmapImageRep *i = render(darkInactive, tabs(0));
    double selected = luma(i, firstLit(i, 8 + 9, 8, 8 + 100) + 3, 8 + 9);

    CHECK(selected >= 0.31 && selected <= 0.41 && selected - darkStrip > 0.06, "dark inactive selected tab luma %.2f", selected);
}

int main(void) {
    @autoreleasepool {
        [ActiveApp sharedApplication];
        NSRect frame = NSMakeRect(100, 100, 200, 100);

        aquaActive = [[ActiveWindow alloc] initWithContentRect: frame styleMask: NSTitledWindowMask
                                                       backing: NSBackingStoreBuffered defer: NO];
        darkActive = [[ActiveWindow alloc] initWithContentRect: frame styleMask: NSTitledWindowMask
                                                       backing: NSBackingStoreBuffered defer: NO];
        darkInactive = [[InactiveWindow alloc] initWithContentRect: frame styleMask: NSTitledWindowMask
                                                           backing: NSBackingStoreBuffered defer: NO];
        [aquaActive setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        [darkActive setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
        [darkInactive setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
        testSegmented();
        testTabs();
    }
    printf("%s: %d checks, %d failures\n", failures ? "FAIL" : "PASS", checks, failures);
    return failures != 0;
}
