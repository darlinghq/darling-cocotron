// Copyright (C) 2026 Lubos Dolezel
//
// Images of a compiled asset catalog in the forms of the "deepmap2" compression that keep the colours:
// predicted rows (with each row filter), pixels stored as they are, compressed pixels, a colour table, and large
// images in chunks and bands. The fixture tests/fixtures/assetcatalog/Assets-deepmap2-predicted.car was compiled
// with actool (Xcode 26.5, --platform macosx --minimum-deployment-target 26.0) from the image sets that
// fixtures/assetcatalog/make-xcassets-deepmap2-predicted.py writes. Every pixel is compared with the source image
// (premultiplied), within the small loss of the colour forms. Passes on macOS 26.7.3 (x86_64).
// Usage: appkit-asset-catalog-deepmap2-predicted <path of Assets-deepmap2-predicted.car>
// Build: clang -framework AppKit appkit-asset-catalog-deepmap2-predicted.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString *makeBundle(const char *car) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"CatalogPredicted-%d.bundle", getpid()]];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [fm copyItemAtPath: [NSString stringWithUTF8String: car]
                toPath: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] error: NULL];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.assetcatalog.predicted", @"CFBundleIdentifier", @"CatalogPredicted", @"CFBundleName",
            @"BNDL", @"CFBundlePackageType", nil];
    [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    return dir;
}

// The pixel formulas of make-xcassets-deepmap2-predicted.py: r, g, b, a of pixel (x, y), not premultiplied.
static uint32_t hashOf(int k, int x, int y) {
    return ((uint32_t) x * 73856093u) ^ ((uint32_t) y * 19349663u) ^ ((uint32_t) k * 83492791u);
}

static void softPixel(int x, int y, int *p) {
    uint32_t h = hashOf(1, x, y);
    p[0] = (x * 4 + (h & 255) % 5) & 255;
    p[1] = (y * 4 + ((h >> 8) & 255) % 5) & 255;
    p[2] = (x * 2 + y * 2 + ((h >> 16) & 255) % 5) & 255;
    p[3] = 200 + (x + y) % 50;
}

static void noisePixel(int x, int y, int *p) {
    uint32_t h = hashOf(2, x, y);
    p[0] = h & 255;
    p[1] = (h >> 8) & 255;
    p[2] = (h >> 16) & 255;
    p[3] = 255;
}

static void greyPixel(int x, int y, int *p) {
    p[0] = p[1] = p[2] = (x * 3 + y * 2 + (hashOf(3, x, y) & 255) % 4) & 255;
    p[3] = (x * 5 + y) & 255;
}

static void tinyPixel(int x, int y, int *p) {
    p[0] = p[1] = p[2] = (x * 7 + y * 3 + 2) & 255;
    p[3] = (x * 3 + y * 11) & 255;
}

static void fewPixel(int x, int y, int *p) {
    BOOL red = x < 500 + y / 2, blue = !red && y < 400;
    p[0] = red ? 255 : 0;
    p[1] = !red && !blue ? 200 : 0;
    p[2] = blue ? 255 : 0;
    p[3] = 255;
}

static void largePixel(int x, int y, int *p) {
    p[0] = (x * 3 + y) & 255;
    p[1] = (y * 2) & 255;
    p[2] = (x + y * 5) & 255;
    p[3] = 255;
}

static void largeGreyPixel(int x, int y, int *p) {
    p[0] = p[1] = p[2] = (x + y * 3) & 255;
    p[3] = (x * 3 + y) & 255;
}

static void checkImage(NSBundle *bundle, NSString *name, int w, int h, int scale, void (*expected)(int, int, int *)) {
    NSImage *image = [bundle imageForResource: name];
    CHECK(image != nil);
    if (image == nil) {
        fprintf(stderr, "  %s is missing\n", [name UTF8String]);
        return;
    }
    CHECK(fabs([image size].width - (CGFloat) w / scale) < 0.01 && fabs([image size].height - (CGFloat) h / scale) < 0.01);
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: w * 4 bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSGraphicsContext currentContext] setImageInterpolation: NSImageInterpolationNone];
    [image drawInRect: NSMakeRect(0, 0, w, h) fromRect: NSZeroRect operation: NSCompositingOperationCopy fraction: 1];
    [NSGraphicsContext restoreGraphicsState];

    int bad = 0, worst = 0;
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            int p[4];
            expected(x, y, p);
            const unsigned char *got = [rep bitmapData] + y * [rep bytesPerRow] + x * 4;
            int off = 0;
            for (int k = 0; k < 4; k++) {
                int want = k == 3 ? p[3] : (p[k] * p[3] + 127) / 255;
                off = MAX(off, abs(got[k] - want));
            }
            worst = MAX(worst, off);
            if (off > 3 && bad++ == 0)
                fprintf(stderr, "  %s (%d, %d) is %d,%d,%d,%d\n", [name UTF8String], x, y, got[0], got[1], got[2], got[3]);
        }
    printf("%s: largest difference %d\n", [name UTF8String], worst);
    CHECK(bad == 0);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    if (argc < 2) {
        fprintf(stderr, "usage: appkit-asset-catalog-deepmap2-predicted <Assets-deepmap2-predicted.car>\n");
        return 2;
    }
    NSString *dir = makeBundle(argv[1]);
    NSBundle *bundle = [NSBundle bundleWithPath: dir];

    checkImage(bundle, @"Soft", 40, 28, 1, softPixel);
    checkImage(bundle, @"Noise", 40, 28, 2, noisePixel);
    checkImage(bundle, @"Grey", 40, 28, 1, greyPixel);
    checkImage(bundle, @"Tiny", 5, 17, 2, tinyPixel);
    checkImage(bundle, @"Few", 1100, 1000, 1, fewPixel);
    checkImage(bundle, @"Large", 1100, 1000, 1, largePixel);
    checkImage(bundle, @"LargeGrey", 1100, 1000, 1, largeGreyPixel);

    [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    if (failures == 0)
        printf("PASS appkit-asset-catalog-deepmap2-predicted\n");
    [pool drain];
    return failures != 0;
}
