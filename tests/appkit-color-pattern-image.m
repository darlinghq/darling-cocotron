// CFLAGS: -framework AppKit -framework CoreGraphics -framework Foundation
// +[NSColor colorWithPatternImage:] filling a bitmap context, no window. The expected pixels were read on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

#define N 8

static unsigned char pixels[N * N * 4];
static CGColorSpaceRef rgb;
static int failures;

// the image: red, green above blue, white. first is the top left 2 by 2 block of what is expected
static void fill(const char *name, NSColor *color, CGAffineTransform ctm, NSPoint phase, const char *first) {
    memset(pixels, 0, sizeof(pixels));
    CGContextRef c = CGBitmapContextCreate(pixels, N, N, 8, N * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGContextConcatCTM(c, ctm);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: c flipped: NO]];
    [[NSGraphicsContext currentContext] setPatternPhase: phase];
    [color setFill];
    CGContextFillRect(c, CGRectApplyAffineTransform(CGRectMake(0, 0, N, N), CGAffineTransformInvert(ctm)));
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(c);

    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            char code = first[(y & 1) * 2 + (x & 1)];
            int expected[3] = {code == 'R' || code == 'W', code == 'G' || code == 'W', code == 'B' || code == 'W'};
            const unsigned char *p = pixels + (y * N + x) * 4;
            for (int i = 0; i < 3; i++) {
                if (abs(p[i] - 255 * expected[i]) > 2 || p[3] < 253) {
                    printf("FAIL %s: pixel (%d,%d) is %02x%02x%02x%02x, expected '%c'\n", name, x, y, p[0], p[1], p[2],
                           p[3], code);
                    failures++;
                    return;
                }
            }
        }
    }
}

int main(void) {
    @autoreleasepool {
        rgb = CGColorSpaceCreateDeviceRGB();
        static const unsigned char data[16] = {255, 0, 0, 255, 0,   255, 0,   255,
                                               0,   0, 255, 255, 255, 255, 255, 255};
        CFDataRef copy = CFDataCreate(NULL, data, sizeof(data));
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(copy);
        CGImageRef image = CGImageCreate(2, 2, 8, 32, 8, rgb, kCGImageAlphaPremultipliedLast, provider, NULL, false,
                                         kCGRenderingIntentDefault);
        NSImage *pattern = [[NSImage alloc] initWithCGImage: image size: NSMakeSize(2, 2)];
        NSColor *color = [NSColor colorWithPatternImage: pattern];

        fill("pattern image", color, CGAffineTransformIdentity, NSZeroPoint, "RGBW");
        fill("pattern image under a scaled CTM", color, CGAffineTransformMakeScale(2, 2), NSZeroPoint, "RGBW");
        fill("pattern image with a phase", color, CGAffineTransformIdentity, NSMakePoint(1, 1), "WBGR");

        [pattern release];
        CGImageRelease(image);
        CGDataProviderRelease(provider);
        CFRelease(copy);
        CGColorSpaceRelease(rgb);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
