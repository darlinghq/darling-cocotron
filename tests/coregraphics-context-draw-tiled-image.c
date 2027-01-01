// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
//
// CGContextDrawTiledImage on a bitmap context
// (https://developer.apple.com/documentation/coregraphics/cgcontext): the image, scaled to the rectangle,
// repeats on a grid through the rectangle's origin and fills the clip. Guest test, needs no window server.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

enum { W = 40, H = 30 };

int main(void) {
    static unsigned char tilePixels[2 * 2 * 4] = {255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255};
    static unsigned char pixels[H * W * 4];
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, tilePixels, sizeof(tilePixels), NULL);
    CGImageRef image = CGImageCreate(2, 2, 8, 32, 8, rgb, kCGImageAlphaPremultipliedLast, provider, NULL, false,
                                     kCGRenderingIntentDefault);
    CGContextRef c = CGBitmapContextCreate(pixels, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGContextSetInterpolationQuality(c, kCGInterpolationNone);
    CGContextClipToRect(c, CGRectMake(4, 4, 32, 22));
    CGContextDrawTiledImage(c, CGRectMake(6, 6, 8, 8), image);

    int failures = !CGContextGetShouldAntialias(c);
    for (int row = 0; row < H; row++)
        for (int x = 0; x < W; x++) {
            int y = H - 1 - row; // user space y of the memory row
            const unsigned char *got = pixels + (row * W + x) * 4;
            static const unsigned char none[4];
            const unsigned char *want = none;
            if (x >= 4 && x < 36 && y >= 4 && y < 26) {
                int u = (x - 6 + 8) % 8, v = (y - 6 + 8) % 8; // position in the tile, y up
                want = tilePixels + ((v < 4 ? 2 : 0) + (u >= 4)) * 4;
            }
            if (memcmp(got, want, 4) != 0 && failures++ < 5)
                printf("FAIL pixel %d,%d: %d %d %d %d\n", x, y, got[0], got[1], got[2], got[3]);
        }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
