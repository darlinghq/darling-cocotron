// Copyright (C) 2026 Lubos Dolezel
//
// Darling-only pins of the documented departure in NSImage.m (unknown symbol names get a placeholder); expected
// to FAIL on macOS, where the documented result for a name with no suitable image is nil
// (https://developer.apple.com/documentation/appkit/nsimage/init(systemsymbolname:accessibilitydescription:)).
// Darling has no symbol catalog, so +[NSImage imageWithSystemSymbolName:accessibilityDescription:] gives every
// non-empty name it has no drawing for the same placeholder image (a rounded square outline) and nil only for an
// empty or nil name. Checked: nil for an empty name and for a nil name; two different unknown names give non-nil
// square images of a sane size, drawn identically with ink on the outline and none in the centre; a name Darling
// draws itself ("globe", a bezier drawing needing no icon file) renders differently, with ink in the centre.
// Test string: "unknown symbol names get the placeholder".
// Build: clang -framework AppKit appkit-system-symbol-placeholder.m (no ARC)
// Exit codes: 1 a check failed (named on stderr), 0 pass.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

#define SIDE 32

// The image drawn in black into a SIDE x SIDE RGBA bitmap.
static NSBitmapImageRep *render(NSImage *image) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: SIDE pixelsHigh: SIDE
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: SIDE * 4 bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor blackColor] set];
    [image drawInRect: NSMakeRect(0, 0, SIDE, SIDE) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

// Whether any pixel of the 5 x 5 block around (x, y) has alpha above 100.
static BOOL inkAround(NSBitmapImageRep *rep, int x, int y) {
    for (int dy = -2; dy <= 2; dy++)
        for (int dx = -2; dx <= 2; dx++)
            if ([rep bitmapData][(y + dy) * [rep bytesPerRow] + (x + dx) * 4 + 3] > 100)
                return YES;
    return NO;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    CHECK([NSImage imageWithSystemSymbolName: @"" accessibilityDescription: nil] == nil);
    CHECK([NSImage imageWithSystemSymbolName: nil accessibilityDescription: nil] == nil);

    NSImage *unknownA = [NSImage imageWithSystemSymbolName: @"no.such.symbol.a" accessibilityDescription: nil];
    NSImage *unknownB = [NSImage imageWithSystemSymbolName: @"no.such.symbol.b" accessibilityDescription: nil];
    NSImage *globe = [NSImage imageWithSystemSymbolName: @"globe" accessibilityDescription: nil];
    CHECK(unknownA != nil && unknownB != nil);
    CHECK(globe != nil);
    if (unknownA == nil || unknownB == nil || globe == nil) {
        [pool release];
        return 1;
    }

    NSSize size = [unknownA size];
    CHECK(size.width >= 8 && size.width <= 128);
    CHECK(size.height >= 8 && size.height <= 128);
    CHECK(size.width == size.height);
    CHECK(NSEqualSizes(size, [unknownB size]));

    NSBitmapImageRep *placeholderA = render(unknownA);
    NSBitmapImageRep *placeholderB = render(unknownB);
    NSBitmapImageRep *globeRep = render(globe);
    CHECK(memcmp([placeholderA bitmapData], [placeholderB bitmapData], SIDE * [placeholderA bytesPerRow]) == 0);
    CHECK(inkAround(placeholderA, SIDE / 2, 3));
    CHECK(!inkAround(placeholderA, SIDE / 2, SIDE / 2));
    CHECK(memcmp([placeholderA bitmapData], [globeRep bitmapData], SIDE * [placeholderA bytesPerRow]) != 0);
    CHECK(inkAround(globeRep, SIDE / 2, SIDE / 2));

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
