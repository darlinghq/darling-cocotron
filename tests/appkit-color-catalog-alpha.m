// Copyright (C) 2026 Lubos Dolezel
//
// -colorWithAlphaComponent: of the system colors (catalog colors): the same color with that alpha, not nil, and what
// a fill with it over white looks like (the rubber band of a collection view uses selectedControlColor with alpha 0.3).
// The expected values were observed on macOS 10.14.4 and 26.7.3 (black-box probe): selectedControlColor is
// (0.702 0.843 1.0) in sRGB, and the band over white gives about the pixel (0.90 0.94 1.0) (0.890 0.937 0.996 there,
// where the bitmap's color space is matched; the blend itself gives 0.911 0.953 1.0).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>

static int failures;

static void expect(BOOL ok, NSString *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSArray *colors = @[ [NSColor selectedControlColor], [NSColor alternateSelectedControlColor],
                             [NSColor systemBlueColor], [NSColor controlAccentColor], [NSColor controlBackgroundColor] ];
        NSArray *names = @[ @"selectedControlColor", @"alternateSelectedControlColor", @"systemBlueColor",
                            @"controlAccentColor", @"controlBackgroundColor" ];

        for (NSUInteger i = 0; i < [colors count]; i++) {
            NSColor *color = [colors objectAtIndex: i];
            NSColor *faded = [color colorWithAlphaComponent: 0.3];
            NSString *name = [names objectAtIndex: i];

            expect(faded != nil, [NSString stringWithFormat: @"%@ with alpha 0.3 is a color", name]);
            if (faded == nil)
                continue;
            expect(fabs([faded alphaComponent] - 0.3) < 0.001,
                   [NSString stringWithFormat: @"%@ with alpha 0.3 has alpha %g", name, [faded alphaComponent]]);
            NSColor *a = [color colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            NSColor *b = [faded colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            expect(b != nil && fabs([a redComponent] - [b redComponent]) < 0.002 &&
                           fabs([a greenComponent] - [b greenComponent]) < 0.002 &&
                           fabs([a blueComponent] - [b blueComponent]) < 0.002,
                   [NSString stringWithFormat: @"%@ with alpha 0.3 keeps its components", name]);
            NSColor *opaque = [faded colorWithAlphaComponent: 1.0];
            expect(opaque != nil && fabs([opaque alphaComponent] - 1.0) < 0.001,
                   [NSString stringWithFormat: @"%@ with alpha 0.3 can be made opaque again", name]);
        }

        // The rubber band over white: a fill with selectedControlColor at alpha 0.3
        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                         pixelsWide: 60
                                                                         pixelsHigh: 40
                                                                      bitsPerSample: 8
                                                                    samplesPerPixel: 4
                                                                           hasAlpha: YES
                                                                           isPlanar: NO
                                                                     colorSpaceName: NSCalibratedRGBColorSpace
                                                                        bytesPerRow: 0
                                                                       bitsPerPixel: 0] autorelease];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
        [[NSColor whiteColor] setFill];
        NSRectFill(NSMakeRect(0, 0, 60, 40));
        [[[NSColor selectedControlColor] colorWithAlphaComponent: 0.3] setFill];
        NSRectFillUsingOperation(NSMakeRect(5, 5, 50, 30), NSCompositingOperationSourceOver);
        [NSGraphicsContext restoreGraphicsState];
        NSColor *centre = [rep colorAtX: 30 y: 20];
        expect(fabs([centre redComponent] - 0.90) < 0.02 && fabs([centre greenComponent] - 0.945) < 0.02 &&
                       fabs([centre blueComponent] - 0.998) < 0.02,
               [NSString stringWithFormat: @"a band over white is about the pixel (0.90 0.945 0.998): (%.3f %.3f %.3f)", [centre redComponent],
                                           [centre greenComponent], [centre blueComponent]]);
    }
    return failures != 0;
}
