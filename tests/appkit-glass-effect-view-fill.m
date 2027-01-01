// Copyright (C) 2027 Darling Developers
// CFLAGS: -framework Foundation -framework AppKit
//
// A regular NSGlassEffectView paints a rounded fill behind its content, so a clear window holding one is not see
// through. The clear style paints nothing. The fill is Darling's approximation: macOS composites glass outside the
// view's drawing, so the checks marked "Darling" are not expected to hold there. Needs a window server.
// Exit status: the number of failed checks.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface MarkView : NSView
@end
@implementation MarkView
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithSRGBRed: 0 green: 1 blue: 0 alpha: 1] setFill];
    NSRectFill(NSMakeRect(NSMidX([self bounds]) - 10, NSMidY([self bounds]) - 10, 20, 20));
}
@end

typedef struct {
    CGFloat r, g, b, a;
} Pixel;

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok)
        failures++;
}

// The pixel of the rendered view at a point counted from its top left corner.
static Pixel pixel(NSView *view, CGFloat x, CGFloat y) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    CGFloat scale = [rep pixelsWide] / NSWidth([view bounds]);
    NSColor *color = [[rep colorAtX: (NSInteger) (x * scale) y: (NSInteger) (y * scale)]
        colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    Pixel result = {0, 0, 0, 0};
    [color getRed: &result.r green: &result.g blue: &result.b alpha: &result.a];
    return result;
}

static BOOL same(Pixel a, Pixel b) {
    return fabs(a.r - b.r) < 0.02 && fabs(a.g - b.g) < 0.02 && fabs(a.b - b.b) < 0.02 && fabs(a.a - b.a) < 0.02;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSRect frame = NSMakeRect(0, 0, 200, 100);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setOpaque: NO];
        [window setBackgroundColor: [NSColor clearColor]];
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        NSView *root = [window contentView];
        NSGlassEffectView *glass = [[[NSGlassEffectView alloc] initWithFrame: frame] autorelease];
        [glass setCornerRadius: 20];
        [root addSubview: glass];

        expect(![glass isOpaque], "the glass is not opaque");
        Pixel light = pixel(root, 100, 50);
        expect(light.a > 0.99, "Darling: the regular style fills the centre");
        expect(pixel(root, 1, 1).a < 0.01, "a corner outside the radius stays clear");

        [glass setCornerRadius: 0];
        expect(pixel(root, 1, 1).a > 0.99, "Darling: without a radius the corner is filled");
        [glass setCornerRadius: 1000];
        expect(pixel(root, 100, 50).a > 0.99 && pixel(root, 1, 1).a < 0.01, "Darling: a large radius rounds the ends");
        [glass setCornerRadius: 20];

        [glass setTintColor: [NSColor clearColor]];
        expect(same(pixel(root, 100, 50), light), "a clear tint changes nothing");
        [glass setTintColor: [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1]];
        Pixel tinted = pixel(root, 100, 50);
        expect(tinted.r > 0.9 && tinted.g < 0.2 && tinted.b < 0.2 && tinted.a > 0.99, "Darling: an opaque tint shows");
        expect(pixel(root, 1, 1).a < 0.01, "the tint keeps the rounded shape");

        [glass setStyle: NSGlassEffectViewStyleClear];
        expect(pixel(root, 100, 50).a < 0.01, "the clear style stays clear, also with a tint");
        [glass setStyle: NSGlassEffectViewStyleRegular];
        [glass setTintColor: nil];

        [glass setNeedsDisplay: NO];
        [glass setStyle: NSGlassEffectViewStyleClear];
        expect([glass needsDisplay], "Darling: setting the style invalidates");
        [glass setStyle: NSGlassEffectViewStyleRegular];
        [glass setNeedsDisplay: NO];
        [glass setTintColor: [NSColor blueColor]];
        expect([glass needsDisplay], "Darling: setting the tint invalidates");
        [glass setTintColor: nil];
        [glass setNeedsDisplay: NO];
        [glass setCornerRadius: 12];
        expect([glass needsDisplay], "Darling: setting the radius invalidates");

        [glass setContentView: [[[MarkView alloc] initWithFrame: frame] autorelease]];
        Pixel mark = pixel(root, 100, 50);
        expect(mark.g > 0.9 && mark.r < 0.2 && mark.a > 0.99, "the content draws on top");
        expect(same(pixel(root, 40, 50), light), "Darling: the fill is around the content's drawing");
        [glass setContentView: nil];

        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
        Pixel dark = pixel(root, 100, 50);
        expect(dark.a > 0.99 && light.r - dark.r > 0.3, "Darling: the dark appearance fills darker");
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures;
}
