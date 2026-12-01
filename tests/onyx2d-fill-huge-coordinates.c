// Paths whose edges reach beyond int's range on visible rows fill the pixels they cover, like any other path: a
// rectangle larger than the surface covers it all, and a line running far off to the right paints its visible part.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>

enum { W = 40, H = 20 };

static int failures;

static unsigned char *draw(int kind, double big) {
    unsigned char *pixels = calloc(W * H, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextSetRGBFillColor(context, 0, 0, 1, 1);
    CGContextSetRGBStrokeColor(context, 0, 0, 1, 1);
    if (kind == 0)
        CGContextFillRect(context, CGRectMake(-big, -big, 2 * big, 2 * big));
    else {
        // Row 10 from the bottom, from column 5 on.
        CGContextSetLineWidth(context, 2);
        CGContextSetLineCap(context, kCGLineCapButt);
        CGContextMoveToPoint(context, 5, 10);
        CGContextAddLineToPoint(context, big, 10);
        CGContextStrokePath(context);
    }
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return pixels;
}

int main(void) {
    const double big[] = {3e9, 1e12, 1e20};
    for (int kind = 0; kind < 2; kind++)
        for (int i = 0; i < 3; i++) {
            unsigned char *pixels = draw(kind, big[i]);
            int wrong = 0;
            for (int y = 0; y < H; y++)
                for (int x = 0; x < W; x++) {
                    // Memory rows run from the top; the stroke covers rows 9 and 10 from the bottom.
                    int row = H - 1 - y;
                    int covered = kind == 0 || (x >= 5 && (row == 9 || row == 10));
                    unsigned blue = pixels[(y * W + x) * 4];
                    if ((covered ? blue < 250 : blue > 5) && wrong++ < 3)
                        fprintf(stderr, "FAIL %s %g at %d,%d: blue %u\n", kind ? "stroke" : "rect", big[i], x, row, blue);
                }
            failures += wrong != 0;
            free(pixels);
        }
    if (failures) {
        fprintf(stderr, "onyx2d-fill-huge-coordinates: %d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
