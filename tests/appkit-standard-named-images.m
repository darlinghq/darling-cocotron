/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// +[NSImage imageNamed:] answers the standard names that a Settings window of a third-party app requests
// (NSImageNameInfo, Advanced, PreferencesGeneral, StatusAvailable, StatusPartiallyAvailable, StatusUnavailable,
// StatusNone, MobileMe, DotMac): a non-nil image that is not a template image, the same object on every call,
// of a non-empty size, and drawing opaque pixels. The status images are a green, yellow, red and grey dot and
// the MobileMe / DotMac images a blue cloud; the other three are installed artwork (PDF), found as resources of
// the AppKit bundle. An unknown name still gives nil.
//
// QUIRK/GUESS: the sizes (16 points for the dots, 32 for the cloud and the PDFs) and the colours are Darling's
// own choices, not measured against macOS; the third-party app's Settings window, run under Darling, was the
// only evidence that these names are requested and must not answer nil. This test has not been run on macOS.
//
// Prints PASS, or FAIL lines and exit status 1.
// Build: clang -framework AppKit appkit-standard-named-images.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum { ColorAny, ColorGreen, ColorYellow, ColorRed, ColorGrey, ColorBlue } ExpectedColor;

static int failures;
#define CHECK(c, name) do { if (!(c)) { fprintf(stderr, "FAIL line %d %s: %s\n", __LINE__, [name UTF8String], #c); failures++; } } while (0)

static const struct {
    NSString *name;
    CGFloat width, height;
    BOOL installedArtwork;
    BOOL mustHaveTransparentPixels;
    ExpectedColor color;
} expected[] = {
        {@"NSInfo", 32, 32, YES, NO, ColorAny},
        {@"NSAdvanced", 32, 32, YES, NO, ColorAny},
        {@"NSPreferencesGeneral", 32, 32, YES, NO, ColorAny},
        {@"NSStatusAvailable", 16, 16, NO, YES, ColorGreen},
        {@"NSStatusPartiallyAvailable", 16, 16, NO, YES, ColorYellow},
        {@"NSStatusUnavailable", 16, 16, NO, YES, ColorRed},
        {@"NSStatusNone", 16, 16, NO, YES, ColorGrey},
        {@"NSMobileMe", 32, 32, NO, YES, ColorBlue},
        {@"NSDotMac", 32, 32, NO, YES, ColorBlue},
};

static BOOL colorMatches(ExpectedColor color, int r, int g, int b) {
    switch (color) {
    case ColorAny: return YES;
    case ColorGreen: return g > r + 40 && g > b + 40;
    case ColorYellow: return r > 150 && g > 120 && b < 100;
    case ColorRed: return r > g + 80 && r > b + 80;
    case ColorGrey: return abs(r - g) < 12 && abs(g - b) < 12 && r > 60 && r < 220;
    case ColorBlue: return b > r + 50 && b > g;
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (size_t i = 0; i < sizeof(expected) / sizeof(expected[0]); i++) {
            NSString *name = expected[i].name;

            // The artwork is installed in the framework, not drawn as a fallback.
            if (expected[i].installedArtwork)
                CHECK([[NSBundle bundleForClass: [NSImage class]] pathForImageResource: name] != nil, name);

            NSImage *image = [NSImage imageNamed: name];

            CHECK(image != nil, name);
            if (image == nil)
                continue;
            CHECK(![image isTemplate], name);
            CHECK([NSImage imageNamed: name] == image, name);
            CHECK(NSEqualSizes([image size], NSMakeSize(expected[i].width, expected[i].height)), name);

            NSInteger w = (NSInteger) expected[i].width, h = (NSInteger) expected[i].height;
            NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                              pixelsWide: w
                                                                              pixelsHigh: h
                                                                           bitsPerSample: 8
                                                                         samplesPerPixel: 4
                                                                                hasAlpha: YES
                                                                                isPlanar: NO
                                                                          colorSpaceName: NSDeviceRGBColorSpace
                                                                             bytesPerRow: w * 4
                                                                            bitsPerPixel: 32] autorelease];
            memset([rep bitmapData], 0, w * h * 4);
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
            [image drawInRect: NSMakeRect(0, 0, w, h) fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1];
            [NSGraphicsContext restoreGraphicsState];

            int opaque = 0, clear = 0, matching = 0;
            unsigned char *p = [rep bitmapData];
            for (NSInteger k = 0; k < w * h; k++) {
                unsigned char *px = p + k * 4;
                if (px[3] > 200) {
                    opaque++;
                    if (colorMatches(expected[i].color, px[0], px[1], px[2]))
                        matching++;
                } else if (px[3] == 0)
                    clear++;
            }
            CHECK(opaque > 0, name);
            if (expected[i].mustHaveTransparentPixels)
                CHECK(clear > 0, name);
            // Most of the opaque pixels have the colour (the dot's outline is a darker shade of it).
            CHECK(matching * 2 >= opaque, name);
            fprintf(stderr, "%s: %gx%g opaque=%d clear=%d matching=%d\n", [name UTF8String], expected[i].width,
                    expected[i].height, opaque, clear, matching);
        }

        CHECK([NSImage imageNamed: @"NSNoSuchStandardImageForTest"] == nil, @"unknown name");
        CHECK([NSImage imageNamed: @"NSStatusAvailableTemplate"] == nil, @"unknown status name");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
