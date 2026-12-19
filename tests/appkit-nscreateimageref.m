// _NSCreateImageRef, a private AppKit function that applications built for Mac OS X 10.4 and 10.5 import, called
// as such an application calls it: with the parameters of a bitmap image rep (its planes, pixelsWide, pixelsHigh,
// bitsPerSample, samplesPerPixel, bitsPerPixel, bytesPerRow, isPlanar, hasAlpha, colorSpaceName), a word that is 0
// and the rep. The result is a Quartz image of the rep's size that the caller owns, with the rep's pixels, and it
// stays valid after the rep and its pixel buffer are gone. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern CGImageRef _NSCreateImageRef(unsigned char **planes, NSInteger pixelsWide, NSInteger pixelsHigh,
                                    NSInteger bitsPerSample, NSInteger samplesPerPixel, NSInteger bitsPerPixel,
                                    NSInteger bytesPerRow, BOOL isPlanar, BOOL hasAlpha, NSString *colorSpaceName,
                                    void *reserved, id rep);

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, msg); return 1; } } while (0)

// the RGBA pixel at (x, y) from the top of an image, drawn into a bitmap of its own
static void pixelAt(CGImageRef image, int x, int y, unsigned char out[4]) {
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    unsigned char *bytes = calloc(width * height, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(bytes, width, height, 8, width * 4, space,
                                                 kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    memcpy(out, bytes + (y * width + x) * 4, 4);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    free(bytes);
}

static int near(int a, int b) {
    return abs(a - b) <= 2;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    unsigned char *buffer = malloc(4 * 2 * 4);
    // 4 by 2 RGBA: the top row red, the bottom row blue, all opaque
    for (int i = 0; i < 8; i++) {
        unsigned char *p = buffer + i * 4;
        p[0] = i < 4 ? 255 : 0;
        p[1] = 0;
        p[2] = i < 4 ? 0 : 255;
        p[3] = 255;
    }
    unsigned char *planes[5] = { buffer, NULL, NULL, NULL, NULL };
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: planes
                                                                    pixelsWide: 4
                                                                    pixelsHigh: 2
                                                                 bitsPerSample: 8
                                                               samplesPerPixel: 4
                                                                      hasAlpha: YES
                                                                      isPlanar: NO
                                                                colorSpaceName: NSDeviceRGBColorSpace
                                                                   bytesPerRow: 16
                                                                  bitsPerPixel: 32];
    unsigned char *repPlanes[5];
    [rep getBitmapDataPlanes: repPlanes];
    CGImageRef image = _NSCreateImageRef(repPlanes, [rep pixelsWide], [rep pixelsHigh], [rep bitsPerSample],
                                         [rep samplesPerPixel], [rep bitsPerPixel], [rep bytesPerRow],
                                         [rep isPlanar], [rep hasAlpha], [rep colorSpaceName], NULL, rep);
    EXPECT(image != NULL, "an image");
    EXPECT(CGImageGetWidth(image) == 4 && CGImageGetHeight(image) == 2, "the rep's size");

    // the rep and its pixels go away; the image keeps its own
    [rep release];
    memset(buffer, 0x55, 4 * 2 * 4);
    free(buffer);

    unsigned char top[4], bottom[4];
    pixelAt(image, 1, 0, top);
    pixelAt(image, 2, 1, bottom);
    EXPECT(near(top[0], 255) && near(top[1], 0) && near(top[2], 0) && near(top[3], 255), "the top row is red");
    EXPECT(near(bottom[0], 0) && near(bottom[1], 0) && near(bottom[2], 255) && near(bottom[3], 255),
           "the bottom row is blue");

    EXPECT(CFGetRetainCount(image) == 1, "the caller owns the image");
    CGImageRelease(image);
    [pool release];
    printf("PASS\n");
    return 0;
}
