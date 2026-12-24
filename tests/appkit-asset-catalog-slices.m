// Copyright (C) 2026 Lubos Dolezel
//
// Sliced images of an asset catalog (their size is the caps and the stretched piece, with cap insets and a resizing
// mode) and images with lossy compression (16 bits per pixel). The fixture tests/fixtures/assetcatalog/
// Assets-slices.car was compiled with actool (Xcode 26.5, --platform macosx --minimum-deployment-target 11.0)
// from fixtures/assetcatalog/make-xcassets-slices.py. Passes on macOS 26.7.3 (x86_64), where the sizes, insets
// and modes were observed.
// Usage: appkit-asset-catalog-slices <path of Assets-slices.car>
// Build: clang -framework AppKit appkit-asset-catalog-slices.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString *makeBundle(const char *car) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"CatalogSlices-%d.bundle", getpid()]];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [fm copyItemAtPath: [NSString stringWithUTF8String: car]
                toPath: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] error: NULL];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.assetcatalog.slices", @"CFBundleIdentifier", @"CatalogSlices", @"CFBundleName",
            @"BNDL", @"CFBundlePackageType", nil];
    [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    return dir;
}

// The image drawn into an RGBA bitmap of the given size; pixel (x, y) from the top left.
static NSBitmapImageRep *render(NSImage *image, NSInteger w, NSInteger h) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: w * 4 bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSGraphicsContext currentContext] setImageInterpolation: NSImageInterpolationNone];
    [image drawInRect: NSMakeRect(0, 0, w, h)];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

static void checkPixel(NSBitmapImageRep *rep, const char *name, int x, int y, int r, int g, int b, int tolerance) {
    const unsigned char *p = [rep bitmapData] + y * [rep bytesPerRow] + x * 4;
    if (abs(p[0] - r) > tolerance || abs(p[1] - g) > tolerance || abs(p[2] - b) > tolerance || p[3] != 255) {
        fprintf(stderr, "FAIL %s (%d, %d): %d,%d,%d,%d, expected %d,%d,%d\n", name, x, y, p[0], p[1], p[2], p[3], r, g, b);
        failures++;
    }
}

// Whether the pixel is the color of region (column, row) of make-xcassets-slices.py.
static void checkRegion(NSBitmapImageRep *rep, const char *name, int x, int y, int column, int row) {
    checkPixel(rep, name, x, y, column * 120, row * 120, (column + row) % 2 ? 200 : 40, 8);
}

static void checkSliced(NSBundle *bundle, NSString *name, NSSize size, CGFloat top, CGFloat left, CGFloat bottom,
                        CGFloat right, NSImageResizingMode mode) {
    NSImage *image = [bundle imageForResource: name];
    const char *label = [name UTF8String];
    CHECK(image != nil);
    if (image == nil)
        return;
    NSEdgeInsets insets = [image capInsets];
    if (!NSEqualSizes([image size], size) || insets.top != top || insets.left != left || insets.bottom != bottom ||
        insets.right != right || [image resizingMode] != mode) {
        fprintf(stderr, "FAIL %s: size %gx%g insets %g %g %g %g mode %ld\n", label, [image size].width,
                [image size].height, insets.top, insets.left, insets.bottom, insets.right, (long) [image resizingMode]);
        failures++;
    }

    // Drawn larger, the caps keep their size and the middle fills the rest.
    int w = (int) size.width + 54, h = (int) size.height + 39;
    NSBitmapImageRep *rep = render(image, w, h);
    int columns[3] = {left ? 1 : w / 4, w / 2, right ? w - 2 : w * 3 / 4};
    int rows[3] = {top ? 1 : h / 4, h / 2, bottom ? h - 2 : h * 3 / 4};
    for (int row = 0; row < 3; row++)
        for (int column = 0; column < 3; column++)
            checkRegion(rep, label, columns[column], rows[row], left ? column : 1, top ? row : 1);
    if (left != 0) {
        checkRegion(rep, label, (int) left - 2, h / 2, 0, 1);
        checkRegion(rep, label, (int) left + 1, h / 2, 1, 1);
        checkRegion(rep, label, w - (int) right + 1, h / 2, 2, 1);
    }
    if (top != 0) {
        checkRegion(rep, label, w / 2, (int) top - 2, 1, 0);
        checkRegion(rep, label, w / 2, h - (int) bottom + 1, 1, 2);
    }
}

// The gradient of make-xcassets-slices.py, within what 5 bits per channel keep.
static void checkLossy(NSBundle *bundle, NSString *name, int w, int h) {
    NSImage *image = [bundle imageForResource: name];
    CHECK(image != nil && NSEqualSizes([image size], NSMakeSize(w, h)));
    if (image == nil)
        return;
    NSBitmapImageRep *rep = render(image, w, h);
    int before = failures;
    for (int y = 0; y < h && failures < before + 3; y++)
        for (int x = 0; x < w && failures < before + 3; x++)
            checkPixel(rep, [name UTF8String], x, y, (x * 2) & 255, (y * 2) & 255, (x + y) & 255, 12);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    if (argc < 2) {
        fprintf(stderr, "usage: appkit-asset-catalog-slices <Assets-slices.car>\n");
        return 2;
    }
    NSString *dir = makeBundle(argv[1]);
    NSBundle *bundle = [NSBundle bundleWithPath: dir];

    checkSliced(bundle, @"Nine", NSMakeSize(26, 21), 8, 10, 9, 12, NSImageResizingModeStretch);
    checkSliced(bundle, @"NineTile", NSMakeSize(21, 16), 5, 7, 6, 8, NSImageResizingModeTile);
    checkSliced(bundle, @"Across", NSMakeSize(26, 30), 0, 10, 0, 12, NSImageResizingModeStretch);
    checkSliced(bundle, @"Down", NSMakeSize(40, 20), 8, 0, 9, 0, NSImageResizingModeTile);
    checkSliced(bundle, @"BigNine", NSMakeSize(290, 195) , 20, 40, 25, 50, NSImageResizingModeStretch);
    checkLossy(bundle, @"Lossy", 32, 24);
    checkLossy(bundle, @"LossyBig", 128, 96);

    [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    if (failures == 0)
        printf("PASS appkit-asset-catalog-slices\n");
    [pool drain];
    return failures != 0;
}
