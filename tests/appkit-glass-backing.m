// Copyright (C) 2026 Lubos Dolezel
// CFLAGS: -framework AppKit
//
// An NSGlassEffectView backs what lies on it: the regular glass covers its rounded shape, the clear one lets what is
// behind show, and a tint colors either. It makes no window. Exit status: the number of failed checks.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok)
        failures++;
}

// The color of the view, which has 100 x 60 points, at a point from the top left.
static NSColor *colorAt(NSView *view, NSInteger x, NSInteger y) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    NSInteger scale = [rep pixelsWide] / 100;
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    return [[rep colorAtX: x * scale y: y * scale] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSGlassEffectView *glass = [[[NSGlassEffectView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease];
        [glass setCornerRadius: 20];

        expect([colorAt(glass, 50, 30) alphaComponent] > 0.99, "the regular glass covers its middle");
        expect([colorAt(glass, 50, 1) alphaComponent] > 0.99 && [colorAt(glass, 1, 30) alphaComponent] > 0.99,
               "and its edges");
        expect([colorAt(glass, 1, 1) alphaComponent] < 0.01 && [colorAt(glass, 98, 58) alphaComponent] < 0.01,
               "the corners are rounded off");
        expect(![glass isOpaque], "it is not opaque");

        [glass setCornerRadius: 1000];
        expect([colorAt(glass, 50, 30) alphaComponent] > 0.99 && [colorAt(glass, 1, 1) alphaComponent] < 0.01,
               "a radius larger than the view is limited to it");
        [glass setCornerRadius: 0];
        expect([colorAt(glass, 1, 1) alphaComponent] > 0.99, "without a radius the corners are covered");

        [glass setTintColor: [NSColor redColor]];
        NSColor *tinted = colorAt(glass, 50, 30);
        expect([tinted redComponent] > 0.9 && [tinted greenComponent] < 0.3, "a tint colors the glass");

        [glass setTintColor: nil];
        [glass setStyle: NSGlassEffectViewStyleClear];
        expect([colorAt(glass, 50, 30) alphaComponent] < 0.01, "the clear glass is clear");
    }
    printf("%d failed\n", failures);
    return failures;
}
