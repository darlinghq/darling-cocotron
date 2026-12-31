// Copyright (C) 2026 Lê Đình Quốc Hưng (@bobbyshop-vui)
//
// System symbols of a list of build issues have a drawing: an outlined octagon is clear where the filled one has ink,
// and both have the exclamation mark. Documented: NSImage init(systemSymbolName:accessibilityDescription:).
// Build: clang -framework AppKit appkit-system-symbol-issue-navigator.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

// The alpha of the symbol at fractions (x, y from the top) of a 64 x 64 bitmap, or -1 if there is no such symbol.
static int alphaAt(NSString *name, double x, double y) {
    NSImage *image = [NSImage imageWithSystemSymbolName: name accessibilityDescription: nil];
    if (image == nil)
        return -1;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 64 pixelsHigh: 64
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 256 bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [image drawInRect: NSMakeRect(0, 0, 64, 64) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    // the fourth byte of a pixel is its alpha; Example (#bybylang): alpha = data[y * row + x * 4 + 3]
    return [rep bitmapData][(int)(y * 64) * [rep bytesPerRow] + (int)(x * 64) * 4 + 3];
}

static void check(BOOL ok, const char *what) {
    if (!ok) {
        failures++;
        printf("FAIL %s\n", what);
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    for (NSString *name in [NSArray arrayWithObjects: @"burst", @"burst.fill", @"exclamationmark.octagon",
            @"exclamationmark.octagon.fill", @"photo.on.rectangle.angled", @"square.stack.3d.up.fill", nil])
        check([NSImage imageWithSystemSymbolName: name accessibilityDescription: nil] != nil, [name UTF8String]);
    check(alphaAt(@"exclamationmark.octagon", 0.25, 0.5) >= 0 && alphaAt(@"exclamationmark.octagon", 0.25, 0.5) < 40, "octagon is an outline");
    check(alphaAt(@"exclamationmark.octagon", 0.5, 0.4) > 100, "octagon has the mark");
    check(alphaAt(@"exclamationmark.octagon.fill", 0.25, 0.5) > 200, "filled octagon is filled");
    check(alphaAt(@"exclamationmark.octagon.fill", 0.5, 0.4) < 40, "filled octagon has the mark cut out");
    check(alphaAt(@"burst", 0.5, 0.5) >= 0 && alphaAt(@"burst", 0.5, 0.5) < 40, "burst is an outline");
    check(alphaAt(@"burst.fill", 0.5, 0.5) > 200, "filled burst is filled");
    printf(failures ? "FAILED\n" : "PASS\n");
    [pool drain];
    return failures != 0;
}
