// Copyright (C) 2026 Lubos Dolezel
//
// Small images of a catalog built for a recent deployment target that "deepmap2" stores in short forms: an
// image of few colours with a colour table (one index per pixel), and a black template image as an alpha
// plane. Both have their pixels as a bare LZVN stream. The fixture tests/fixtures/assetcatalog/Assets-palette.car
// was compiled with actool (Xcode 27.2, --platform macosx --minimum-deployment-target 26.0) from the image sets
// that fixtures/assetcatalog/make-xcassets-palette.py writes. Expected values are from black-box runs of this
// test on macOS 27.3 (arm64).
// Usage: appkit-asset-catalog-palette <path of Assets-palette.car>
// Build: clang -framework AppKit appkit-asset-catalog-palette.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString *makeBundle(const char *car) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"CatalogPalette-%d.bundle", getpid()]];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [fm copyItemAtPath: [NSString stringWithUTF8String: car]
                toPath: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] error: NULL];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.assetcatalog.palette", @"CFBundleIdentifier", @"CatalogPalette", @"CFBundleName",
            @"BNDL", @"CFBundlePackageType", nil];
    [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    return dir;
}

// The image drawn into an RGBA bitmap of the given pixels; pixel (x, y) from the top left.
static NSBitmapImageRep *render(NSImage *image, NSInteger w, NSInteger h) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: w * 4 bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [image drawInRect: NSMakeRect(0, 0, w, h) fromRect: NSZeroRect operation: NSCompositingOperationCopy fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

static const unsigned char *pixel(NSBitmapImageRep *rep, int x, int y) {
    return [rep bitmapData] + y * [rep bytesPerRow] + x * 4;
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    if (argc < 2) {
        fprintf(stderr, "usage: appkit-asset-catalog-palette <Assets-palette.car>\n");
        return 2;
    }
    NSString *dir = makeBundle(argv[1]);
    NSBundle *bundle = [NSBundle bundleWithPath: dir];

    NSImage *two = [bundle imageForResource: @"Two"];
    CHECK(two != nil && NSEqualSizes([two size], NSMakeSize(20, 12)));
    if (two != nil) {
        NSBitmapImageRep *rep = render(two, 20, 12);
        // Colour matching may move the values a little, so the dominant channel is what is checked.
        const unsigned char *left = pixel(rep, 4, 6), *right = pixel(rep, 15, 6);
        CHECK(left[0] > 200 && left[2] < 60 && left[3] == 255);
        CHECK(right[2] > 200 && right[0] < 60 && right[3] == 255);
    }

    NSImage *mask = [bundle imageForResource: @"Mask"];
    CHECK(mask != nil && NSEqualSizes([mask size], NSMakeSize(24, 40)) && [mask isTemplate]);
    if (mask != nil) {
        NSBitmapImageRep *rep = render(mask, 24, 40);
        int wrong = 0;
        for (int y = 0; y < 40; y++)
            for (int x = 0; x < 24; x++)
                if (pixel(rep, x, y)[3] != (x >= 4 && x < 20 && y >= 8 && y < 32 ? 255 : 0))
                    wrong++;
        CHECK(wrong == 0);
    }

    [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    printf(failures ? "FAIL: asset catalog palette\n" : "PASS: asset catalog palette\n");
    [pool drain];
    return failures ? 1 : 0;
}
