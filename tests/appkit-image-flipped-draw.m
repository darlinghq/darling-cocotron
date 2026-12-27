/* Copyright (C) 2026 Lubos Dolezel */
// Where the NSImage drawing calls put a 20x16 image (red over blue) at point (30, 40) of a 100x100 bitmap, and
// which way up, in unflipped and flipped contexts. "Half" takes the source rect {0, 0, 20, 8}, the blue half.
// The expected rows are those of macOS on x86_64. No window needed.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { SIDE = 100 };

enum Call { DrawInRect, DrawAtPoint, CompositeToPoint, DissolveToPoint };

static int failures;

static NSImage *testImage(void) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 20 pixelsHigh: 16
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 80 bitsPerPixel: 32] autorelease];
    unsigned char *p = [rep bitmapData];
    for (int y = 0; y < 16; y++)
        for (int x = 0; x < 20; x++, p += 4) {
            p[0] = y < 8 ? 255 : 0;
            p[1] = 0;
            p[2] = y < 8 ? 0 : 255;
            p[3] = 255;
        }
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(20, 16)] autorelease];
    [image addRepresentation: rep];
    return image;
}

// Draws into a transparent bitmap, whose data row 0 is the top. The caller frees the result.
static unsigned char *draw(enum Call call, BOOL half, BOOL flipped, CGFloat fraction) {
    unsigned char *data = calloc(SIDE * SIDE, 4);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(data, SIDE, SIDE, 8, SIDE * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (flipped) {
        CGContextTranslateCTM(cg, 0, SIDE);
        CGContextScaleCTM(cg, 1, -1);
    }
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: cg flipped: flipped]];
    NSImage *image = testImage();
    NSPoint point = NSMakePoint(30, 40);
    NSRect source = half ? NSMakeRect(0, 0, 20, 8) : NSZeroRect;
    switch (call) {
    case DrawInRect:
        [image drawInRect: NSMakeRect(30, 40, 20, 16)];
        break;
    case DrawAtPoint:
        [image drawAtPoint: point fromRect: source operation: NSCompositeSourceOver fraction: fraction];
        break;
    case CompositeToPoint:
        if (half)
            [image compositeToPoint: point fromRect: source operation: NSCompositeSourceOver fraction: fraction];
        else
            [image compositeToPoint: point operation: NSCompositeSourceOver fraction: fraction];
        break;
    case DissolveToPoint:
        if (half)
            [image dissolveToPoint: point fromRect: source fraction: fraction];
        else
            [image dissolveToPoint: point fraction: fraction];
        break;
    }
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(cg);
    return data;
}

// The image covers columns 30 to 49 of the rows from top to bottom: red above blue, or blue alone for a half.
static void expectRows(const char *name, enum Call call, BOOL half, BOOL flipped, int top, int bottom) {
    unsigned char *data = draw(call, half, flipped, 1);
    int wrong = 0;
    for (int y = 0; y < SIDE; y++)
        for (int x = 0; x < SIDE; x++) {
            const unsigned char *p = data + (y * SIDE + x) * 4;
            BOOL inside = x >= 30 && x < 50 && y >= top && y <= bottom;
            BOOL red = inside && !half && y < top + 8;
            if (p[0] != (red ? 255 : 0) || p[2] != (inside && !red ? 255 : 0) || p[3] != (inside ? 255 : 0))
                wrong++;
        }
    if (wrong) {
        printf("FAIL: %s%s, %s: %d pixels differ\n", name, half ? " half" : "", flipped ? "flipped" : "unflipped",
               wrong);
        failures++;
    }
    free(data);
}

static void checkFraction(const char *name, enum Call call) {
    unsigned char *data = draw(call, NO, NO, 0.5);
    int alpha = data[(50 * SIDE + 40) * 4 + 3];
    if (alpha < 100 || alpha > 156) {
        printf("FAIL: %s at fraction 0.5 has alpha %d\n", name, alpha);
        failures++;
    }
    free(data);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        expectRows("drawInRect:", DrawInRect, NO, NO, 44, 59);
        expectRows("drawInRect:", DrawInRect, NO, YES, 40, 55);
        expectRows("drawAtPoint:", DrawAtPoint, YES, NO, 52, 59);
        expectRows("drawAtPoint:", DrawAtPoint, YES, YES, 40, 47);
        expectRows("compositeToPoint:", CompositeToPoint, NO, NO, 44, 59);
        expectRows("compositeToPoint:", CompositeToPoint, NO, YES, 24, 39);
        expectRows("compositeToPoint:", CompositeToPoint, YES, NO, 52, 59);
        expectRows("compositeToPoint:", CompositeToPoint, YES, YES, 32, 39);
        expectRows("dissolveToPoint:", DissolveToPoint, NO, NO, 44, 59);
        expectRows("dissolveToPoint:", DissolveToPoint, NO, YES, 24, 39);
        expectRows("dissolveToPoint:", DissolveToPoint, YES, NO, 52, 59);
        expectRows("dissolveToPoint:", DissolveToPoint, YES, YES, 32, 39);
        checkFraction("compositeToPoint:", CompositeToPoint);
        checkFraction("dissolveToPoint:", DissolveToPoint);
    }
    if (failures == 0)
        printf("PASS: NSImage drawing in flipped contexts\n");
    return failures ? 1 : 0;
}
