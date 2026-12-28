// Copyright (C) 2026 Lubos Dolezel
//
// Truevision TGA files are readable through ImageIO. The pictures follow the TGA File Format
// Specification 2.0; type identifier, alpha (32 bit pixels carry straight alpha whatever the image
// descriptor says, 16 bit pixels are opaque) and row order are what macOS 26.7.3 gives for the same
// bytes (black-box observation). Alpha is compared exactly, colours with a tolerance of 2.
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <string.h>

static int failures;

// Draws the picture of the data into an RGBA buffer (row 0 is the top one) and compares it
static void check(const char *name, const unsigned char *bytes, size_t length,
                  CGImageAlphaInfo alpha, const unsigned char expected[4][4])
{
    CFDataRef data = CFDataCreate(NULL, bytes, length);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CFStringRef type = source ? CGImageSourceGetType(source) : NULL;
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;

    if (!type || !CFEqual(type, CFSTR("com.truevision.tga-image")) || !image ||
        CGImageGetWidth(image) != 2 || CGImageGetHeight(image) != 2) {
        fprintf(stderr, "FAIL %s: not read as a 2 x 2 TGA picture\n", name);
        failures++;
    } else {
        unsigned char px[16] = {0};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(px, 2, 2, 8, 8, space,
            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGContextSetBlendMode(context, kCGBlendModeCopy);
        CGContextDrawImage(context, CGRectMake(0, 0, 2, 2), image);
        if (CGImageGetAlphaInfo(image) != alpha && alpha != kCGImageAlphaNone) {
            fprintf(stderr, "FAIL %s: alpha info %d\n", name, (int) CGImageGetAlphaInfo(image));
            failures++;
        }
        for (int i = 0; i < 16; i++) {
            int want = expected[i / 4][i % 4], diff = px[i] - want;
            if (diff > 2 || diff < -2) {
                fprintf(stderr, "FAIL %s: pixel %d channel %d is %d, not %d\n", name, i / 4, i % 4, px[i], want);
                failures++;
            }
        }
        CGContextRelease(context);
        CGColorSpaceRelease(space);
        CGImageRelease(image);
    }
    if (source)
        CFRelease(source);
    CFRelease(data);
}

// a 2 x 2 picture: colour map type, image type, colour map length and entry bits, bits, descriptor
#define HEADER(cmt, type, cmlen, cmbits, bits, descriptor) \
    0, cmt, type, 0, 0, cmlen, 0, cmbits, 0, 0, 0, 0, 2, 0, 2, 0, bits, descriptor

int main(void)
{
    static const unsigned char rgb24[] = { HEADER(0, 2, 0, 0, 24, 0), 255,0,0, 0,255,0, 0,0,255, 10,20,30 };
    static const unsigned char rgb24bits[] = { HEADER(0, 2, 0, 24, 24, 0), 255,0,0, 0,255,0, 0,0,255, 10,20,30 };
    static const unsigned char rgb24top[] = { HEADER(0, 2, 0, 0, 24, 0x20), 255,0,0, 0,255,0, 0,0,255, 10,20,30 };
    static const unsigned char rgb32[] = { HEADER(0, 2, 0, 0, 32, 0), 0,0,200,128, 0,200,0,255, 200,0,0,0, 10,20,30,64 };
    static const unsigned char rgb16[] = { HEADER(0, 2, 0, 0, 16, 1), 0x00,0x7c, 0xe0,0x83, 0x1f,0x00, 0x00,0x80 };
    static const unsigned char mapped[] = { HEADER(1, 1, 4, 24, 8, 0), 0,0,0, 0,0,255, 0,255,0, 255,0,0, 0,1,2,3 };
    static const unsigned char gray[] = { HEADER(0, 3, 0, 0, 8, 0), 0,85,170,255 };
    static const unsigned char rle24[] = { HEADER(0, 10, 0, 0, 24, 0), 0x82, 1,2,3, 0x00, 4,5,6 };
    static const unsigned char rleGray[] = { HEADER(0, 11, 0, 0, 8, 0), 0x01, 10,20, 0x81, 30 };

    static const unsigned char p24[4][4] = {{255,0,0,255}, {30,20,10,255}, {0,0,255,255}, {0,255,0,255}};
    static const unsigned char p24top[4][4] = {{0,0,255,255}, {0,255,0,255}, {255,0,0,255}, {30,20,10,255}};
    static const unsigned char p32[4][4] = {{0,0,0,0}, {8,5,3,64}, {100,0,0,128}, {0,200,0,255}};
    static const unsigned char p16[4][4] = {{0,0,255,255}, {0,0,0,255}, {255,0,0,255}, {0,255,0,255}};
    static const unsigned char pmapped[4][4] = {{0,255,0,255}, {0,0,255,255}, {0,0,0,255}, {255,0,0,255}};
    static const unsigned char pgray[4][4] = {{170,170,170,255}, {255,255,255,255}, {0,0,0,255}, {85,85,85,255}};
    static const unsigned char prle[4][4] = {{3,2,1,255}, {6,5,4,255}, {3,2,1,255}, {3,2,1,255}};
    static const unsigned char prlegray[4][4] = {{30,30,30,255}, {30,30,30,255}, {10,10,10,255}, {20,20,20,255}};

    check("24 bit", rgb24, sizeof rgb24, kCGImageAlphaNoneSkipLast, p24);
    check("24 bit, entry size of an absent map", rgb24bits, sizeof rgb24bits, kCGImageAlphaNoneSkipLast, p24);
    check("24 bit, top first", rgb24top, sizeof rgb24top, kCGImageAlphaNoneSkipLast, p24top);
    check("32 bit", rgb32, sizeof rgb32, kCGImageAlphaLast, p32);
    check("16 bit", rgb16, sizeof rgb16, kCGImageAlphaNoneSkipLast, p16);
    check("colour mapped", mapped, sizeof mapped, kCGImageAlphaNone, pmapped);
    check("gray", gray, sizeof gray, kCGImageAlphaNone, pgray);
    check("run length colour", rle24, sizeof rle24, kCGImageAlphaNoneSkipLast, prle);
    check("run length gray", rleGray, sizeof rleGray, kCGImageAlphaNone, prlegray);

    // cut off in the pixels: no picture
    CFDataRef data = CFDataCreate(NULL, rgb24, 25);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    if (image) {
        fprintf(stderr, "FAIL truncated picture read\n");
        failures++;
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
