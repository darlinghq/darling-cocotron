/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// +[NSImage imageNamed:] answers the standard names that a Settings window of a third-party app requests
// (NSImageNameInfo, Advanced, PreferencesGeneral): installed artwork (PDF) found as a resource of the AppKit
// bundle, a non-nil image that is not a template image, the same object on every call, of a non-empty size,
// and drawing opaque pixels. An unknown name still gives nil.
//
// QUIRK/GUESS: that these names must not answer nil is inferred from a third-party app's Settings window run
// under Darling, which requests them and draws blank without them; the 32 point size is that of the installed
// artwork. This test has not been run on macOS.
//
// Prints PASS, or FAIL lines and exit status 1.
// Build: clang -framework AppKit appkit-standard-named-images.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, name) do { if (!(c)) { fprintf(stderr, "FAIL line %d %s: %s\n", __LINE__, [name UTF8String], #c); failures++; } } while (0)

static const struct {
    NSString *name;
    CGFloat width, height;
} expected[] = {
        {@"NSInfo", 32, 32},
        {@"NSAdvanced", 32, 32},
        {@"NSPreferencesGeneral", 32, 32},
};

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (size_t i = 0; i < sizeof(expected) / sizeof(expected[0]); i++) {
            NSString *name = expected[i].name;

            // The artwork is installed in the framework, not drawn as a fallback.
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

            int opaque = 0;
            unsigned char *p = [rep bitmapData];
            for (NSInteger k = 0; k < w * h; k++) {
                if (p[k * 4 + 3] > 200)
                    opaque++;
            }
            CHECK(opaque > 0, name);
            fprintf(stderr, "%s: %gx%g opaque=%d\n", [name UTF8String], expected[i].width, expected[i].height, opaque);
        }

        CHECK([NSImage imageNamed: @"NSNoSuchStandardImageForTest"] == nil, @"unknown name");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
