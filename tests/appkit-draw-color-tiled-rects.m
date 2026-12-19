// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling contributors
//
// NSDrawColorTiledRects: slices 1pt edges from boundsRect via NSDivideRect,
// intersects each slice with clipRect, fills non-empty clipped edges whose
// color is non-nil while preserving graphics state, and returns the remaining
// inner boundsRect.

#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures = 0;

static void expect(BOOL cond, const char *label)
{
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", label);
        failures++;
    }
}

static BOOL colorMatchesRGBA(NSColor *color, CGFloat r, CGFloat g, CGFloat b, CGFloat a)
{
    if (color == nil)
        return NO;
    NSColor *rgb = [color colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    if (rgb == nil)
        rgb = [color colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    if (rgb == nil)
        return NO;
    const CGFloat eps = 0.02;
    return fabs([rgb redComponent] - r) <= eps &&
           fabs([rgb greenComponent] - g) <= eps &&
           fabs([rgb blueComponent] - b) <= eps &&
           fabs([rgb alphaComponent] - a) <= eps;
}

static NSBitmapImageRep *makeBitmap16(void)
{
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                   pixelsWide: 16
                                                   pixelsHigh: 16
                                                bitsPerSample: 8
                                              samplesPerPixel: 4
                                                     hasAlpha: YES
                                                     isPlanar: NO
                                               colorSpaceName: NSDeviceRGBColorSpace
                                                 bitmapFormat: 0
                                                  bytesPerRow: 0
                                                 bitsPerPixel: 0];
}

int main(void)
{
    @autoreleasepool {
        NSColor *red = [NSColor colorWithDeviceRed: 1.0 green: 0.0 blue: 0.0 alpha: 1.0];
        NSColor *green = [NSColor colorWithDeviceRed: 0.0 green: 1.0 blue: 0.0 alpha: 1.0];
        NSColor *blue = [NSColor colorWithDeviceRed: 0.0 green: 0.0 blue: 1.0 alpha: 1.0];
        NSColor *white = [NSColor colorWithDeviceRed: 1.0 green: 1.0 blue: 1.0 alpha: 1.0];
        NSColor *yellow = [NSColor colorWithDeviceRed: 1.0 green: 1.0 blue: 0.0 alpha: 1.0];

        NSRectEdge fourEdges[4] = { NSMinXEdge, NSMinYEdge, NSMaxXEdge, NSMaxYEdge };
        NSColor *fourColors[4] = { red, green, blue, white };

        // 1. Geometry checks (no graphics context active).
        NSRect bounds = NSMakeRect(10.0, 20.0, 30.0, 40.0);
        NSRect rem = NSDrawColorTiledRects(bounds, bounds, fourEdges, fourColors, 4);
        expect(NSEqualRects(rem, NSMakeRect(11.0, 21.0, 28.0, 38.0)),
              "4-edge tile insets bounds by 1pt on each side");

        NSRectEdge eightEdges[8] = {
            NSMinXEdge, NSMinYEdge, NSMaxXEdge, NSMaxYEdge,
            NSMinXEdge, NSMinYEdge, NSMaxXEdge, NSMaxYEdge
        };
        NSColor *eightColors[8] = {
            red, green, blue, white,
            yellow, red, green, blue
        };
        rem = NSDrawColorTiledRects(NSMakeRect(0.0, 0.0, 16.0, 16.0),
                                    NSMakeRect(0.0, 0.0, 16.0, 16.0),
                                    eightEdges, eightColors, 8);
        expect(NSEqualRects(rem, NSMakeRect(2.0, 2.0, 12.0, 12.0)),
              "8-edge nested tile insets bounds by 2pt on each side");

        // Invalid counts, NULL pointers, and empty rects.
        rem = NSDrawColorTiledRects(bounds, bounds, fourEdges, fourColors, 0);
        expect(NSEqualRects(rem, bounds), "count == 0 returns boundsRect unchanged");

        rem = NSDrawColorTiledRects(bounds, bounds, fourEdges, fourColors, -3);
        expect(NSEqualRects(rem, bounds), "negative count returns boundsRect unchanged");

        const NSRectEdge *nullSides = NULL;
        rem = NSDrawColorTiledRects(bounds, bounds, nullSides, fourColors, 4);
        expect(NSEqualRects(rem, bounds), "NULL sides returns boundsRect unchanged");

        NSColor **nullColors = NULL;
        rem = NSDrawColorTiledRects(bounds, bounds, fourEdges, nullColors, 4);
        expect(NSEqualRects(rem, bounds), "NULL colors returns boundsRect unchanged");

        NSRectEdge invalidEdge = (NSRectEdge)99;
        NSColor *oneColor[1] = { red };
        rem = NSDrawColorTiledRects(bounds, bounds, &invalidEdge, oneColor, 1);
        expect(NSEqualRects(rem, bounds), "invalid NSRectEdge returns boundsRect unchanged");

        NSRect emptyW = NSMakeRect(5.0, 5.0, 0.0, 10.0);
        rem = NSDrawColorTiledRects(emptyW, bounds, fourEdges, fourColors, 4);
        expect(NSEqualRects(rem, emptyW), "empty boundsRect returns unchanged");

        NSRect emptyNeg = NSMakeRect(5.0, 5.0, 10.0, -1.0);
        rem = NSDrawColorTiledRects(emptyNeg, bounds, fourEdges, fourColors, 4);
        expect(NSEqualRects(rem, emptyNeg), "negative-height boundsRect returns unchanged");

        // Bounds becoming empty mid-loop leaves remainder empty without crashing.
        rem = NSDrawColorTiledRects(NSMakeRect(0.0, 0.0, 2.0, 2.0),
                                    NSMakeRect(0.0, 0.0, 2.0, 2.0),
                                    fourEdges, fourColors, 4);
        expect(NSIsEmptyRect(rem), "2x2 bounds with 4 edges ends empty");

        // 2. Clipped rendering into a 16x16 NSBitmapImageRep + RGBA readback via -colorAtX:y:.
        NSBitmapImageRep *rep = makeBitmap16();
        expect(rep != nil, "allocated 16x16 NSBitmapImageRep");

        NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
        expect(ctx != nil, "created NSGraphicsContext from NSBitmapImageRep");

        NSGraphicsContext *prev = [NSGraphicsContext currentContext];
        [NSGraphicsContext setCurrentContext: ctx];
        [NSGraphicsContext saveGraphicsState];

        [[NSColor colorWithDeviceRed: 0.0 green: 0.0 blue: 0.0 alpha: 1.0] setFill];
        NSRectFill(NSMakeRect(0.0, 0.0, 16.0, 16.0));

        // Set a sentinel fill color so we can verify NSDrawColorTiledRects preserves it.
        [yellow setFill];

        // Clip x to [0, 12): NSMaxXEdge (x=15) is completely clipped, and x>=12 on
        // NSMinYEdge / NSMaxYEdge is clipped.
        NSRect fullRect = NSMakeRect(0.0, 0.0, 16.0, 16.0);
        NSRect clipRect = NSMakeRect(0.0, 0.0, 12.0, 16.0);
        rem = NSDrawColorTiledRects(fullRect, clipRect, fourEdges, fourColors, 4);
        expect(NSEqualRects(rem, NSMakeRect(1.0, 1.0, 14.0, 14.0)),
              "clipped 16x16 draw still returns inset {1, 1, 14, 14}");

        // Verify caller's fill color (yellow) was preserved across NSDrawColorTiledRects.
        NSRectFill(NSMakeRect(7.0, 7.0, 1.0, 1.0));

        [ctx flushGraphics];
        [NSGraphicsContext restoreGraphicsState];
        [NSGraphicsContext setCurrentContext: prev];

        // Unflipped CGBitmapContext: AppKit y=0 is bitmap y=15 (bottom);
        // AppKit y=15 is bitmap y=0 (top).
        expect(colorMatchesRGBA([rep colorAtX: 0 y: 0], 1.0, 0.0, 0.0, 1.0),
              "NSMinXEdge top-left corner is red");
        expect(colorMatchesRGBA([rep colorAtX: 0 y: 8], 1.0, 0.0, 0.0, 1.0),
              "NSMinXEdge middle is red");
        expect(colorMatchesRGBA([rep colorAtX: 0 y: 15], 1.0, 0.0, 0.0, 1.0),
              "NSMinXEdge bottom-left corner is red");

        expect(colorMatchesRGBA([rep colorAtX: 1 y: 15], 0.0, 1.0, 0.0, 1.0),
              "NSMinYEdge x=1 inside clip is green");
        expect(colorMatchesRGBA([rep colorAtX: 11 y: 15], 0.0, 1.0, 0.0, 1.0),
              "NSMinYEdge x=11 inside clip is green");
        expect(colorMatchesRGBA([rep colorAtX: 12 y: 15], 0.0, 0.0, 0.0, 1.0),
              "NSMinYEdge x=12 outside clip stays black");
        expect(colorMatchesRGBA([rep colorAtX: 15 y: 15], 0.0, 0.0, 0.0, 1.0),
              "NSMinYEdge x=15 outside clip stays black");

        expect(colorMatchesRGBA([rep colorAtX: 15 y: 8], 0.0, 0.0, 0.0, 1.0),
              "NSMaxXEdge outside clip stays black");
        expect(colorMatchesRGBA([rep colorAtX: 15 y: 0], 0.0, 0.0, 0.0, 1.0),
              "NSMaxXEdge top-right outside clip stays black");

        expect(colorMatchesRGBA([rep colorAtX: 1 y: 0], 1.0, 1.0, 1.0, 1.0),
              "NSMaxYEdge x=1 inside clip is white");
        expect(colorMatchesRGBA([rep colorAtX: 11 y: 0], 1.0, 1.0, 1.0, 1.0),
              "NSMaxYEdge x=11 inside clip is white");
        expect(colorMatchesRGBA([rep colorAtX: 12 y: 0], 0.0, 0.0, 0.0, 1.0),
              "NSMaxYEdge x=12 outside clip stays black");
        expect(colorMatchesRGBA([rep colorAtX: 14 y: 0], 0.0, 0.0, 0.0, 1.0),
              "NSMaxYEdge x=14 outside clip stays black");

        // Interior pixels stay black (except sentinel pixel at AppKit (7,7) -> bitmap (7,8)).
        expect(colorMatchesRGBA([rep colorAtX: 1 y: 1], 0.0, 0.0, 0.0, 1.0),
              "interior (1,1) stays black");
        expect(colorMatchesRGBA([rep colorAtX: 5 y: 5], 0.0, 0.0, 0.0, 1.0),
              "interior (5,5) stays black");
        expect(colorMatchesRGBA([rep colorAtX: 14 y: 14], 0.0, 0.0, 0.0, 1.0),
              "interior (14,14) stays black");
        expect(colorMatchesRGBA([rep colorAtX: 7 y: 8], 1.0, 1.0, 0.0, 1.0),
              "preserved fill color remained yellow after NSDrawColorTiledRects");

        [rep release];

        // 3. Unclipped draw including NSMaxXEdge and a nil color entry.
        NSBitmapImageRep *rep2 = makeBitmap16();
        NSGraphicsContext *ctx2 = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep2];
        NSGraphicsContext *prev2 = [NSGraphicsContext currentContext];
        [NSGraphicsContext setCurrentContext: ctx2];
        [NSGraphicsContext saveGraphicsState];
        [[NSColor colorWithDeviceRed: 0.0 green: 0.0 blue: 0.0 alpha: 1.0] setFill];
        NSRectFill(NSMakeRect(0.0, 0.0, 16.0, 16.0));

        // Set a contrasting fill color (yellow) so missing a nil-color check would
        // paint the nil edge yellow instead of leaving it black.
        [yellow setFill];

        NSColor *withNil[4] = { red, nil, blue, white };
        rem = NSDrawColorTiledRects(fullRect, fullRect, fourEdges, withNil, 4);
        expect(NSEqualRects(rem, NSMakeRect(1.0, 1.0, 14.0, 14.0)),
              "4-edge with nil entry returns {1, 1, 14, 14}");
        [ctx2 flushGraphics];
        [NSGraphicsContext restoreGraphicsState];
        [NSGraphicsContext setCurrentContext: prev2];

        expect(colorMatchesRGBA([rep2 colorAtX: 0 y: 8], 1.0, 0.0, 0.0, 1.0),
              "unclipped NSMinXEdge is red");
        expect(colorMatchesRGBA([rep2 colorAtX: 8 y: 15], 0.0, 0.0, 0.0, 1.0),
              "nil color for NSMinYEdge leaves bottom edge black");
        expect(colorMatchesRGBA([rep2 colorAtX: 15 y: 8], 0.0, 0.0, 1.0, 1.0),
              "unclipped NSMaxXEdge is blue");
        expect(colorMatchesRGBA([rep2 colorAtX: 8 y: 0], 1.0, 1.0, 1.0, 1.0),
              "unclipped NSMaxYEdge is white");
        expect(colorMatchesRGBA([rep2 colorAtX: 8 y: 8], 0.0, 0.0, 0.0, 1.0),
              "unclipped interior stays black");

        [rep2 release];
    }

    printf("%s (%d failures)\n", failures == 0 ? "ALL PASSED" : "FAILED", failures);
    return failures == 0 ? 0 : 1;
}
