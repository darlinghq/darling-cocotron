// Copyright (C) 2026 Lubos Dolezel
//
// Which variant of an asset catalog's image and color sets is used: the appearance being drawn in (also the one of
// an NSImageView, and for one image object drawn in turn), the scale of the destination, the mac idiom and the
// sRGB gamut. The fixture tests/fixtures/assetcatalog/Assets-variants.car was compiled with actool (Xcode 26.5,
// --platform macosx --minimum-deployment-target 11.0) from fixtures/assetcatalog/make-xcassets-variants.py, which
// describes the sets; every variant is a solid color. Passes on macOS 26.7.3 (x86_64), and the choices are the
// ones observed there.
// Usage: appkit-asset-catalog-appearance <path of Assets-variants.car>
// Build: clang -framework AppKit appkit-asset-catalog-appearance.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static NSString *makeBundle(const char *car) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"CatalogVariants-%d.bundle", getpid()]];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [fm copyItemAtPath: [NSString stringWithUTF8String: car]
                toPath: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] error: NULL];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.assetcatalog.variants", @"CFBundleIdentifier", @"CatalogVariants", @"CFBundleName",
            @"BNDL", @"CFBundlePackageType", nil];
    [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    return dir;
}

enum { Red, Green, Blue, Yellow };
static const char *const colorNames[] = {"red", "green", "blue", "yellow"};

// Which of the four colors a pixel is (the dominant channels, so that color matching does not matter).
static int classify(int r, int g, int b) {
    if (r > 180 && g > 180 && b < 120)
        return Yellow;
    if (r > 180 && g < 120 && b < 120)
        return Red;
    if (g > 180 && r < 180 && b < 160)
        return Green;
    if (b > 180 && r < 120 && g < 120)
        return Blue;
    return -1;
}

static void expectDraw(NSImage *image, NSAppearanceName appearance, int scale, int expected, const char *what) {
    int side = 8 * scale;
    unsigned char *p = calloc(side * side, 4);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(p, side, side, 8, side * 4, space,
            (CGBitmapInfo) kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextScaleCTM(context, scale, scale);
    NSAppearance *previous = [NSAppearance currentAppearance];
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: appearance]];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: context flipped: NO]];
    [image drawInRect: NSMakeRect(0, 0, 8, 8)];
    [NSGraphicsContext restoreGraphicsState];
    [NSAppearance setCurrentAppearance: previous];
    const unsigned char *middle = p + (side / 2 * side + side / 2) * 4;
    if (classify(middle[0], middle[1], middle[2]) != expected) {
        fprintf(stderr, "FAIL %s, %s x%d: %d,%d,%d,%d, expected %s\n", what, [appearance UTF8String], scale, middle[0],
                middle[1], middle[2], middle[3], colorNames[expected]);
        failures++;
    }
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    free(p);
}

static void expectColor(NSColor *color, NSAppearanceName appearance, int expected, const char *what) {
    NSAppearance *previous = [NSAppearance currentAppearance];
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: appearance]];
    NSColor *rgb = [color colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    [NSAppearance setCurrentAppearance: previous];
    int got = rgb ? classify([rgb redComponent] * 255, [rgb greenComponent] * 255, [rgb blueComponent] * 255) : -1;
    if (got != expected) {
        fprintf(stderr, "FAIL color %s, %s: %s, expected %s\n", what, [appearance UTF8String],
                [[rgb description] UTF8String], colorNames[expected]);
        failures++;
    }
}

// The color of the middle of an image view that shows the image, drawn into a bitmap, with the view's superview
// in the given appearance.
static void expectView(NSImage *image, NSAppearanceName appearance, int expected, const char *what) {
    NSView *holder = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 8, 8)] autorelease];
    NSImageView *view = [[[NSImageView alloc] initWithFrame: [holder frame]] autorelease];
    [view setImage: image];
    [view setImageScaling: NSImageScaleAxesIndependently];
    [holder addSubview: view];
    [holder setAppearance: [NSAppearance appearanceNamed: appearance]];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    NSColor *color = [[rep colorAtX: [rep pixelsWide] / 2 y: [rep pixelsHigh] / 2]
            colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    int got = color ? classify([color redComponent] * 255, [color greenComponent] * 255, [color blueComponent] * 255) : -1;
    if (got != expected) {
        fprintf(stderr, "FAIL view %s, %s: %s, expected %s\n", what, [appearance UTF8String],
                [[color description] UTF8String], colorNames[expected]);
        failures++;
    }
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    [NSApp setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
    if (argc < 2) {
        fprintf(stderr, "usage: appkit-asset-catalog-appearance <Assets-variants.car>\n");
        return 2;
    }
    NSString *dir = makeBundle(argv[1]);
    NSBundle *bundle = [NSBundle bundleWithPath: dir];
    NSAppearanceName aqua = NSAppearanceNameAqua, dark = NSAppearanceNameDarkAqua;
    NSAppearanceName vibrantDark = NSAppearanceNameVibrantDark;
    NSAppearanceName highAqua = NSAppearanceNameAccessibilityHighContrastAqua;
    NSAppearanceName highDark = NSAppearanceNameAccessibilityHighContrastDarkAqua;

    NSImage *image = [bundle imageForResource: @"Dark"];
    expectDraw(image, aqua, 1, Red, "Dark");
    expectDraw(image, aqua, 2, Green, "Dark");
    expectDraw(image, dark, 1, Blue, "Dark");
    expectDraw(image, dark, 2, Yellow, "Dark");
    expectDraw(image, vibrantDark, 1, Blue, "Dark");
    // the same object again
    expectDraw(image, aqua, 1, Red, "Dark again");
    expectView(image, dark, Blue, "Dark");
    expectView(image, aqua, Red, "Dark");

    // the light appearance's variant before any's
    image = [bundle imageForResource: @"LightDark"];
    expectDraw(image, aqua, 1, Green, "LightDark");
    expectDraw(image, dark, 1, Blue, "LightDark");

    // the appearance before the scale
    image = [bundle imageForResource: @"Mixed"];
    expectDraw(image, aqua, 1, Red, "Mixed");
    expectDraw(image, aqua, 2, Green, "Mixed");
    expectDraw(image, dark, 2, Blue, "Mixed");

    // increased contrast variants are for users who increased the contrast
    image = [bundle imageForResource: @"Contrast"];
    expectDraw(image, aqua, 1, Red, "Contrast");
    expectDraw(image, dark, 1, Blue, "Contrast");
    expectDraw(image, highAqua, 1, Red, "Contrast");
    expectDraw(image, highDark, 1, Blue, "Contrast");

    image = [bundle imageForResource: @"Idiom"];
    expectDraw(image, aqua, 1, Green, "Idiom");
    image = [bundle imageForResource: @"Gamut"];
    expectDraw(image, aqua, 1, Red, "Gamut");
    image = [bundle imageForResource: @"Scales"];
    expectDraw(image, aqua, 1, Red, "Scales");
    expectDraw(image, aqua, 2, Green, "Scales");
    expectDraw(image, aqua, 3, Green, "Scales");
    image = [bundle imageForResource: @"OnlyTwo"];
    expectDraw(image, aqua, 1, Red, "OnlyTwo");

    NSColor *color = [NSColor colorNamed: @"CDark" bundle: bundle];
    expectColor(color, aqua, Red, "CDark");
    expectColor(color, dark, Blue, "CDark");
    color = [NSColor colorNamed: @"CLight" bundle: bundle];
    expectColor(color, aqua, Green, "CLight");
    expectColor(color, dark, Blue, "CLight");
    color = [NSColor colorNamed: @"CContrast" bundle: bundle];
    expectColor(color, aqua, Red, "CContrast");
    expectColor(color, dark, Blue, "CContrast");
    expectColor(color, highAqua, Red, "CContrast");
    color = [NSColor colorNamed: @"CIdiom" bundle: bundle];
    expectColor(color, aqua, Green, "CIdiom");

    [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    if (failures == 0)
        printf("PASS appkit-asset-catalog-appearance\n");
    [pool drain];
    return failures != 0;
}
