// NSDrawThreePartImage and NSDrawNinePartImage, drawn into a bitmap without a window. Every
// piece has its own red level, so a pixel says which piece, and which part of it, landed there.
// CFLAGS: -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Declared here too, so that the test also builds where a function only logs.
extern void NSDrawNinePartImage(NSRect, NSImage *, NSImage *, NSImage *, NSImage *, NSImage *,
        NSImage *, NSImage *, NSImage *, NSImage *, NSCompositingOperation, CGFloat, BOOL);

enum { W = 20, H = 20 };

static int failures;

static void expect(int ok, const char *what) {
    if (!ok)
        printf("FAIL: %s\n", what), failures++;
}

static NSBitmapImageRep *makeRep(int w, int h) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: w * 4 bitsPerPixel: 32] autorelease];
    memset([rep bitmapData], 0, w * h * 4);
    return rep;
}

// An image whose pixels have the red level a in the left or top half and b in the other.
static NSImage *piece(int w, int h, int a, int b, BOOL topAndBottom) {
    NSBitmapImageRep *rep = makeRep(w, h);
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            unsigned char *p = [rep bitmapData] + (y * w + x) * 4;
            p[0] = (topAndBottom ? y < h / 2 : x < w / 2) ? a : b;
            p[3] = 255;
        }
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(w, h)] autorelease];
    [image addRepresentation: rep];
    return image;
}

static NSImage *solid(int w, int h, int level) { return piece(w, h, level, level, NO); }

static NSBitmapImageRep *canvas;

// A fresh canvas as the current context, y up, or y down from the top with flipped.
static CGContextRef begin(BOOL flipped) {
    canvas = makeRep(W, H);
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep: canvas];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: context];
    [context setImageInterpolation: NSImageInterpolationNone];
    CGContextRef port = [context graphicsPort];
    if (flipped) {
        CGContextTranslateCTM(port, 0, H);
        CGContextScaleCTM(port, 1, -1);
    }
    return port;
}

static void end(void) { [NSGraphicsContext restoreGraphicsState]; }

// The pixel at (x, y) counted from the bottom left of the canvas.
static unsigned char *pixel(int x, int y) {
    return [canvas bitmapData] + (H - 1 - y) * [canvas bytesPerRow] + x * 4;
}

static void at(int x, int y, int level, const char *what) {
    unsigned char *p = pixel(x, y);
    BOOL ok = level < 0 ? p[3] == 0 : p[3] == 255 && abs(p[0] - level) <= 2;
    if (!ok)
        printf("at %d,%d: red %d alpha %d, wanted %d\n", x, y, p[0], p[3], level);
    expect(ok, what);
}

static void horizontal(void) {
    NSImage *start = solid(3, 4, 40), *centre = piece(4, 4, 80, 120, NO), *last = solid(2, 4, 160);
    begin(NO);
    NSDrawThreePartImage(NSMakeRect(1, 1, 16, 4), start, centre, last, NO, NSCompositeSourceOver, 1.0, NO);
    at(0, 2, -1, "nothing left of the frame");
    at(3, 2, 40, "start cap keeps its width");
    for (int x = 4; x < 15; x++)
        at(x, 2, (x - 4) % 4 < 2 ? 80 : 120, "centre is tiled, the last tile cut off"); // tile phase: Darling's choice
    at(15, 2, 160, "end cap keeps its width");
    at(17, 2, -1, "nothing right of the frame");
    at(8, 0, -1, "nothing below the frame");
    at(8, 5, -1, "nothing above the frame");
    end();
}

static void vertical(BOOL flipped) {
    // The start cap has two levels, to see that it stays upright.
    NSImage *start = piece(4, 4, 40, 60, YES), *centre = solid(4, 3, 80), *last = solid(4, 2, 160);
    begin(flipped);
    NSDrawThreePartImage(NSMakeRect(2, 2, 4, 14), start, centre, last, YES, NSCompositeSourceOver, 1.0, flipped);
    // From the maximum y of the frame: screen top when unflipped, screen bottom when flipped.
    int startBottom = flipped ? 20 - 16 : 12;
    at(3, startBottom + 3, 40, "top of the start cap");
    at(3, startBottom, 60, "bottom of the start cap");
    at(3, flipped ? 16 : 2, 160, "end cap at the other end");
    at(3, 9, 80, "vertical centre");
    end();
}

static void nine(BOOL flipped) {
    // The top left is 3x2 and the bottom right 2x3; the other corners are scaled to match.
    NSImage *topLeft = piece(3, 2, 20, 30, YES), *top = solid(2, 2, 50), *topRight = solid(1, 1, 70),
            *left = solid(3, 2, 90), *centre = piece(2, 2, 110, 130, NO), *right = solid(2, 2, 150),
            *bottomLeft = solid(1, 1, 170), *bottom = solid(2, 3, 190), *bottomRight = solid(2, 3, 210);
    begin(flipped);
    NSDrawNinePartImage(NSMakeRect(2, 2, 15, 13), topLeft, top, topRight, left, centre, right,
            bottomLeft, bottom, bottomRight, NSCompositeSourceOver, 1.0, flipped);
    // Where the frame is on the canvas: x 2..16, and y 2..14 or, flipped, 5..17.
    int low = flipped ? 5 : 2, high = low + 12;
    at(2, high, 20, "top left corner, upper half");
    at(4, high - 1, 30, "top left corner, lower half");
    at(9, high, 50, "top edge");
    at(15, high, 70, "top right corner scaled");
    at(16, high - 1, 70, "top right corner fills its place");
    at(3, low + 6, 90, "left edge");
    for (int x = 5; x < 15; x++)
        at(x, low + 6, (x - 5) % 2 == 0 ? 110 : 130, "centre is tiled"); // tile phase: Darling's choice
    at(16, low + 6, 150, "right edge");
    at(2, low, 170, "bottom left corner scaled");
    at(4, low + 2, 170, "bottom left corner fills its place");
    at(9, low + 2, 190, "bottom edge");
    at(16, low, 210, "bottom right corner");
    end();
}

static void alphaAndState(void) {
    NSImage *image = solid(2, 4, 200);
    CGContextRef port = begin(NO);
    CGContextClipToRect(port, CGRectMake(0, 0, 10, H));
    NSDrawThreePartImage(NSMakeRect(1, 1, 16, 4), image, image, image, NO, NSCompositeSourceOver, 0.5, NO);
    expect(abs(pixel(2, 2)[3] - 128) <= 2 && abs(pixel(8, 2)[3] - 128) <= 2, "alpha applies to caps and centre");
    at(12, 2, -1, "the caller's clip holds");
    // Neither the alpha, a clip to the frame nor a transform stays behind.
    CGContextSetRGBFillColor(port, 0, 0, 0, 1);
    CGContextFillRect(port, CGRectMake(0, 10, 1, 1));
    expect(pixel(0, 10)[3] == 255, "state restored");
    end();
}

static void fractional(void) {
    NSImage *cap = solid(2, 4, 40), *centre = solid(2, 4, 80);
    // At a scale of 1.25 the centre tiles are 2.5 pixels wide, and every other edge is on a pixel's centre.
    for (int i = 0; i < 4; i++) {
        CGFloat scale = i < 2 ? 1 : 1.25, alpha = i % 2 ? 0.5 : 1;
        // The snapped frame starts at 1,1; these are its far edges and the pixels of the centre.
        int right = i < 2 ? 13 : 16, top = i < 2 ? 5 : 6, first = 3, past = i < 2 ? 11 : 13;
        CGContextScaleCTM(begin(NO), scale, scale);
        NSDrawThreePartImage(NSMakeRect(0.7, 1, 12, 4), cap, centre, cap, NO, NSCompositeSourceOver, alpha, NO);
        for (int y = 0; y < H; y++)
            for (int x = 0; x < W; x++) {
                unsigned char *p = pixel(x, y);
                if (x < 1 || x >= right || y < 1 || y >= top)
                    expect(p[3] == 0, "nothing outside the snapped frame");
                else if (x >= first && x < past)
                    expect(fabs(p[3] - 255 * alpha) <= 2 && fabs(p[0] - 80 * alpha) <= 2, "an even centre");
            }
        end();
    }
}

// Apple does not say what nil or empty pieces do: this is Darling's own choice.
static void missing(void) {
    NSImage *cap = solid(3, 4, 40), *empty = [[[NSImage alloc] initWithSize: NSZeroSize] autorelease];
    begin(NO);
    NSDrawThreePartImage(NSMakeRect(1, 1, 16, 4), cap, nil, nil, NO, NSCompositeSourceOver, 1.0, NO);
    at(2, 2, 40, "a cap alone is drawn");
    at(8, 2, -1, "a nil centre draws nothing");
    NSDrawThreePartImage(NSMakeRect(1, 8, 16, 4), nil, empty, nil, NO, NSCompositeSourceOver, 1.0, NO);
    NSDrawThreePartImage(NSZeroRect, cap, cap, cap, YES, NSCompositeSourceOver, 1.0, NO);
    NSDrawNinePartImage(NSMakeRect(1, 8, 16, 8), nil, nil, nil, nil, nil, nil, nil, nil, nil,
            NSCompositeSourceOver, 1.0, NO);
    NSDrawNinePartImage(NSMakeRect(1, 8, 16, 8), empty, empty, empty, empty, empty, empty, empty, empty, empty,
            NSCompositeSourceOver, 1.0, NO);
    at(8, 10, -1, "nil and empty pieces draw nothing");
    end();
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        horizontal(), alphaAndState(), fractional(), missing();
        vertical(NO), vertical(YES);
        nine(NO), nine(YES);
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
