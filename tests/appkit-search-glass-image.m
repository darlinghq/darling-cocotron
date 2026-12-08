// Copyright (C) 2026 Lubos Dolezel
//
// guest test: +[NSImage imageNamed: @"NSSearchGlass"], the image of a search field cell's search button, is an
// image that draws pixels, and the search button cell of a new search field cell has it (before, the name
// answered nil and so did the button cell's image). The cell's own drawing of the magnifier does not use the
// image; it matters to code that reads or draws -searchButtonCell. Darling's choices, not checked on macOS:
// that the image is a template and its point size, which is not checked here.
//
// Build: clang -framework AppKit appkit-search-glass-image.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

// Draws the image into a transparent w x h bitmap and counts the pixels that are mostly opaque and the ones
// that are fully transparent.
static void coverage(NSImage *image, NSInteger w, NSInteger h, int *opaque, int *clear) {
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
    unsigned char *p = [rep bitmapData];

    memset(p, 0, w * h * 4);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [image drawInRect: NSMakeRect(0, 0, w, h) fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    *opaque = *clear = 0;
    for (NSInteger k = 0; k < w * h; k++) {
        if (p[k * 4 + 3] > 128)
            (*opaque)++;
        else if (p[k * 4 + 3] == 0)
            (*clear)++;
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSImage *glass = [NSImage imageNamed: @"NSSearchGlass"];
        CHECK(glass != nil);
        CHECK([glass isTemplate]);
        CHECK([NSImage imageNamed: @"NSSearchGlass"] == glass);
        int opaque, clear;
        coverage(glass, 22, 22, &opaque, &clear);
        CHECK(opaque > 20);
        CHECK(clear > 100);

        NSSearchFieldCell *cell = [[[NSSearchFieldCell alloc] initTextCell: @""] autorelease];
        NSImage *cellImage = [[cell searchButtonCell] image];
        CHECK(cellImage != nil);
        coverage(cellImage, 22, 22, &opaque, &clear);
        CHECK(opaque > 20);
    }
    if (failures == 0)
        printf("PASS appkit-search-glass-image\n");
    return failures != 0;
}
