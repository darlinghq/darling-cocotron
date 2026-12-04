// Copyright (C) 2026 Lubos Dolezel
//
// A template image is drawn by the control showing it in a colour that suits the control's effective appearance
// (NSImage isTemplate: "the image is tinted with the appropriate color for the effective appearance"). Under
// NSAppearanceNameDarkAqua that is a light colour, so a template image in an image view or a borderless button is
// visible on a dark backdrop; under Aqua it is dark. A plain (not template) image keeps its own colours under both.
// The image is a red 10 x 10 square in a 16 x 16 image drawn over a mid-dark backdrop (the dark window background);
// the luminance and hue of the middle of the square are sampled from -cacheDisplayInRect:toBitmapImageRep:.
// Asserted: light ink on dark, dark ink on light, never the image's red, and (QUIRK, observed on both Macs) the dark
// ink stays within 0.55 to 0.75 luminance over the backdrop, i.e. about half opacity.
// The borderless button check already passes on HEAD: coverage of NSButtonCell, not a check of this fix.
// Runs unchanged on macOS 10.14.4 and 26.7.3 (both give ink of luminance about 0.66 under DarkAqua and 0.13 under Aqua).
//
// Build: clang -framework AppKit appkit-template-image-dark-appearance.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures, checks;
#define CHECK(c, ...) do { checks++; if (!(c)) { fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)

static const double kBackdrop = 50 / 255.0;

@interface Backdrop : NSView
@end
@implementation Backdrop
- (void) drawRect: (NSRect) r {
    [[NSColor colorWithCalibratedWhite: kBackdrop alpha: 1] setFill];
    NSRectFill([self bounds]);
}
@end

static NSImage *redSquare(BOOL isTemplate) {
    NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
    [image lockFocus];
    [[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1] set];
    NSRectFill(NSMakeRect(3, 3, 10, 10));
    [image unlockFocus];
    [image setTemplate: isTemplate];
    return image;
}

typedef struct { double r, g, b; } RGB;

// The colour of the middle of the view, drawn over the backdrop in a window with the given appearance.
static RGB render(NSAppearanceName appearanceName, NSView *view) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 40, 40)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setAppearance: [NSAppearance appearanceNamed: appearanceName]];
    Backdrop *box = [[Backdrop alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)];

    [view setFrameOrigin: NSMakePoint(4, 4)];
    [box addSubview: view];
    [window setContentSize: [box frame].size];
    [window setContentView: box];
    [box displayIfNeeded];
    NSBitmapImageRep *rep = [box bitmapImageRepForCachingDisplayInRect: [box bounds]];
    [box cacheDisplayInRect: [box bounds] toBitmapImageRep: rep];
    NSRect vf = [view frame];
    int x = (int) ((NSMidX(vf)) * [rep pixelsWide] / NSWidth([box bounds]));
    int y = (int) ((NSHeight([box bounds]) - NSMidY(vf)) * [rep pixelsHigh] / NSHeight([box bounds]));
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    RGB p = {[c redComponent], [c greenComponent], [c blueComponent]};

    [window close];
    return p;
}

static double luma(RGB p) {
    return 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
}

static NSImageView *imageView(NSImage *image) {
    NSImageView *view = [[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 32, 32)];
    [view setImage: image];
    [view setImageScaling: NSImageScaleNone];
    return view;
}

static NSButton *borderlessButton(NSImage *image) {
    NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 32, 32)];
    [b setBordered: NO];
    [b setImage: image];
    [b setImagePosition: NSImageOnly];
    [b setImageScaling: NSImageScaleNone];
    return b;
}

static void test_template_image_view_suits_appearance(void) {
    RGB dark = render(NSAppearanceNameDarkAqua, imageView(redSquare(YES)));
    RGB aqua = render(NSAppearanceNameAqua, imageView(redSquare(YES)));
    printf("image view, template: dark %.2f %.2f %.2f aqua %.2f %.2f %.2f\n", dark.r, dark.g, dark.b, aqua.r, aqua.g, aqua.b);

    // light ink on the dark backdrop: clearly brighter than the backdrop, never the red of the image
    CHECK(luma(dark) > kBackdrop + 0.25, "dark luma %.2f", luma(dark));
    CHECK(luma(dark) > 0.55 && luma(dark) < 0.75, "dark ink is about half opaque, luma %.2f", luma(dark));
    CHECK(fabs(dark.r - dark.g) < 0.1 && fabs(dark.g - dark.b) < 0.1, "dark ink is neutral");
    // dark ink under Aqua, as before
    CHECK(luma(aqua) < kBackdrop, "aqua luma %.2f", luma(aqua));
    CHECK(fabs(aqua.r - aqua.g) < 0.1 && fabs(aqua.g - aqua.b) < 0.1, "aqua ink is neutral");
}

// Already passes on HEAD; coverage of NSButtonCell, not a check of this fix (that is
// test_template_image_view_suits_appearance).
static void test_template_borderless_button_suits_appearance(void) {
    RGB dark = render(NSAppearanceNameDarkAqua, borderlessButton(redSquare(YES)));
    RGB aqua = render(NSAppearanceNameAqua, borderlessButton(redSquare(YES)));
    printf("borderless button, template: dark %.2f %.2f %.2f aqua %.2f %.2f %.2f\n", dark.r, dark.g, dark.b, aqua.r, aqua.g, aqua.b);

    CHECK(luma(dark) > kBackdrop + 0.25, "dark luma %.2f", luma(dark));
    CHECK(luma(aqua) < kBackdrop, "aqua luma %.2f", luma(aqua));
}

static void test_plain_image_keeps_colours_in_both_appearances(void) {
    NSAppearanceName names[2] = {NSAppearanceNameDarkAqua, NSAppearanceNameAqua};

    for (int i = 0; i < 2; i++) {
        RGB p = render(names[i], imageView(redSquare(NO)));
        printf("image view, plain, %s: %.2f %.2f %.2f\n", [names[i] UTF8String], p.r, p.g, p.b);
        CHECK(p.r > 0.9 && p.g < 0.2 && p.b < 0.1, "plain image is red under %s", [names[i] UTF8String]);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_template_image_view_suits_appearance();
        test_template_borderless_button_suits_appearance();
        test_plain_image_keeps_colours_in_both_appearances();
    }
    printf("%s (%d checks)\n", failures ? "FAIL" : "PASS", checks);
    return failures ? 1 : 0;
}
