// NSFrameRect paints a frame 1 wide inside the rect, in the fill colour, replacing what is below, whatever the
// line width; an empty rect paints nothing. Expected values are from a macOS 26 probe (x86_64) into a 40x40
// bitmap, except the flipped context and the 9x1 and 1x1 rects, which follow from the same rule.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

// The frame must cover exactly the outline of the given pixels (row 0 is the top) in (red, 0, 0, alpha), and leave
// every other pixel white. width 0: nothing is painted.
static void checkFrame(const char *name, NSRect rect, CGFloat alpha, BOOL flipped, int x0, int y0, int width,
                       int height) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 40 pixelsHigh: 40
        bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
        bytesPerRow: 160 bitsPerPixel: 32] autorelease];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: context];
    CGContextRef cg = [context graphicsPort];
    CGContextSetRGBFillColor(cg, 1, 1, 1, 1);
    CGContextFillRect(cg, CGRectMake(0, 0, 40, 40));
    if (flipped) {
        CGContextTranslateCTM(cg, 0, 40);
        CGContextScaleCTM(cg, 1, -1);
    }
    [[NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: alpha] setFill];
    [[NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: alpha] setStroke];
    CGContextSetLineWidth(cg, 4);
    NSFrameRect(rect);
    [context flushGraphics];
    [NSGraphicsContext restoreGraphicsState];

    int a = (int) (alpha * 255 + 0.5);
    for (int y = 0; y < 40; y++)
        for (int x = 0; x < 40; x++) {
            BOOL inside = x >= x0 && x < x0 + width && y >= y0 && y < y0 + height;
            BOOL frame = inside && (x == x0 || x == x0 + width - 1 || y == y0 || y == y0 + height - 1);
            int expected[4] = {frame ? a : 255, frame ? 0 : 255, frame ? 0 : 255, frame ? a : 255};
            unsigned char *p = [rep bitmapData] + y * [rep bytesPerRow] + x * 4;
            for (int i = 0; i < 4; i++)
                if (abs(p[i] - expected[i]) > 1) {
                    fprintf(stderr, "FAIL %s: pixel (%d,%d) is %02x%02x%02x%02x\n", name, x, y, p[0], p[1], p[2], p[3]);
                    failures++;
                    return;
                }
        }
}

int main(void) {
    @autoreleasepool {
        NSRect r = NSMakeRect(10, 8, 12, 9);
        checkFrame("opaque", r, 1, NO, 10, 23, 12, 9);
        checkFrame("half alpha", r, 0.5, NO, 10, 23, 12, 9);
        checkFrame("clear", r, 0, NO, 10, 23, 12, 9);
        checkFrame("flipped", r, 1, YES, 10, 8, 12, 9);
        checkFrame("1x9", NSMakeRect(10, 8, 1, 9), 1, NO, 10, 23, 1, 9);
        checkFrame("9x1", NSMakeRect(10, 8, 9, 1), 1, NO, 10, 31, 9, 1);
        checkFrame("2x2", NSMakeRect(10, 8, 2, 2), 1, NO, 10, 30, 2, 2);
        checkFrame("1x1", NSMakeRect(10, 8, 1, 1), 1, NO, 10, 31, 1, 1);
        checkFrame("0x9", NSMakeRect(10, 8, 0, 9), 1, NO, 0, 0, 0, 0);
        checkFrame("9x0", NSMakeRect(10, 8, 9, 0), 1, NO, 0, 0, 0, 0);
    }
    if (failures != 0) {
        printf("frame rect: FAIL (%d)\n", failures);
        return 1;
    }
    printf("frame rect: PASS\n");
    return 0;
}
