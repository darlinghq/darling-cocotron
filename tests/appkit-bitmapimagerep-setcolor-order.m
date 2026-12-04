// Copyright (C) 2026 Lubos Dolezel
// guest test: -[NSBitmapImageRep setColor:atX:y:] stores the samples in the order of the bitmap, so that
// -colorAtX:y: reads back the colour that was set, and the bytes are R, G, B, A for a bitmap with the alpha last.
// The documented contract: setColor:atX:y: changes the colour of the pixel, colorAtX:y: returns it
// (https://developer.apple.com/documentation/appkit/nsbitmapimagerep/setcolor(_:atx:y:)).
// Observed on macOS 10.14.4 (i386): a pixel set to (1, 0.5, 0.25, 1) holds the bytes 255 127 63 255.
// Build: clang -framework AppKit appkit-bitmapimagerep-setcolor-order.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

int main(void)
{
    @autoreleasepool {
        NSBitmapImageRep *rgba = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                         pixelsWide: 2
                                                                         pixelsHigh: 2
                                                                      bitsPerSample: 8
                                                                    samplesPerPixel: 4
                                                                           hasAlpha: YES
                                                                           isPlanar: NO
                                                                     colorSpaceName: NSDeviceRGBColorSpace
                                                                       bitmapFormat: 0
                                                                        bytesPerRow: 0
                                                                       bitsPerPixel: 0];
        CHECK(rgba != nil);
        [rgba setColor: [NSColor colorWithDeviceRed: 1 green: 0.5 blue: 0.25 alpha: 1] atX: 1 y: 1];
        unsigned char *bytes = [rgba bitmapData] + [rgba bytesPerRow] + 4;
        CHECK(bytes[0] == 255 && bytes[1] == 127 && bytes[2] == 63 && bytes[3] == 255);
        NSColor *back = [[rgba colorAtX: 1 y: 1] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
        CHECK(fabs([back redComponent] - 1) < 0.01 && fabs([back greenComponent] - 0.5) < 0.01 &&
              fabs([back blueComponent] - 0.25) < 0.01 && fabs([back alphaComponent] - 1) < 0.01);

        NSBitmapImageRep *rgb = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                        pixelsWide: 2
                                                                        pixelsHigh: 2
                                                                     bitsPerSample: 8
                                                                   samplesPerPixel: 3
                                                                          hasAlpha: NO
                                                                          isPlanar: NO
                                                                    colorSpaceName: NSDeviceRGBColorSpace
                                                                      bitmapFormat: 0
                                                                       bytesPerRow: 0
                                                                      bitsPerPixel: 0];
        CHECK(rgb != nil);
        [rgb setColor: [NSColor colorWithDeviceRed: 1 green: 0.5 blue: 0.25 alpha: 1] atX: 1 y: 1];
        bytes = [rgb bitmapData] + [rgb bytesPerRow] + [rgb bitsPerPixel] / 8;
        CHECK(bytes[0] == 255 && bytes[1] == 127 && bytes[2] == 63);
        [rgba release];
        [rgb release];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
