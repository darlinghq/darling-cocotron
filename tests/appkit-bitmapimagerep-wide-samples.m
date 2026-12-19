// The image of an NSBitmapImageRep with 16-bit or 32-bit float samples draws the pixels the rep holds. The rep
// stores such samples in host byte order, so its image must say so; the default byte order of an image means
// big-endian components and would swap the bytes on a little-endian host.
#import <AppKit/AppKit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

static NSBitmapImageRep *makeRep(int bitsPerSample, NSBitmapFormat format) {
    int bytesPerPixel = bitsPerSample / 8 * 4;

    return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                    pixelsWide: 2
                                                    pixelsHigh: 1
                                                 bitsPerSample: bitsPerSample
                                               samplesPerPixel: 4
                                                      hasAlpha: YES
                                                      isPlanar: NO
                                                colorSpaceName: NSDeviceRGBColorSpace
                                                  bitmapFormat: format
                                                   bytesPerRow: 2 * bytesPerPixel
                                                  bitsPerPixel: bitsPerSample * 4] autorelease];
}

// Draws the rep's image into a 2x1 8-bit RGBA context; expected is two opaque pixels (255,0,0) and (0,128,255).
static void checkDrawn(NSBitmapImageRep *rep, const char *name) {
    CGImageRef image = [rep CGImage];
    static const int expected[2][4] = {{255, 0, 0, 255}, {0, 128, 255, 255}};
    unsigned char out[8] = {0};

    CHECK(image != NULL, "%s: the rep has no image", name);
    if (image == NULL)
        return;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(out, 2, 1, 8, 8, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 2, 1), image);
    CGContextRelease(ctx);
    for (int p = 0; p < 2; p++) {
        for (int i = 0; i < 4; i++)
            CHECK(abs(out[p * 4 + i] - expected[p][i]) <= 2, "%s: pixel %d is %u,%u,%u,%u, expected %d,%d,%d,%d", name, p,
                  out[p * 4], out[p * 4 + 1], out[p * 4 + 2], out[p * 4 + 3], expected[p][0], expected[p][1],
                  expected[p][2], expected[p][3]);
    }
}

int main(void) {
    @autoreleasepool {
        NSBitmapImageRep *rep16 = makeRep(16, 0);
        CHECK(rep16 != nil, "16-bit rep");
        if (rep16 != nil) {
            uint16_t *p = (uint16_t *) [rep16 bitmapData];
            static const uint16_t samples[8] = {0xFFFF, 0, 0, 0xFFFF, 0, 0x8000, 0xFFFF, 0xFFFF};
            for (int i = 0; i < 8; i++)
                p[i] = samples[i];
            checkDrawn(rep16, "16-bit samples");
        }

        NSBitmapImageRep *rep32 = makeRep(32, NSFloatingPointSamplesBitmapFormat);
        CHECK(rep32 != nil, "32-bit float rep");
        if (rep32 != nil) {
            float *p = (float *) [rep32 bitmapData];
            static const float samples[8] = {1, 0, 0, 1, 0, 0.5f, 1, 1};
            for (int i = 0; i < 8; i++)
                p[i] = samples[i];
            checkDrawn(rep32, "32-bit float samples");
        }
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
