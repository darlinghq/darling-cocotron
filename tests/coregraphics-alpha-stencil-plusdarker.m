// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Onyx2D / CoreGraphics regression tests:
// - CGContextSetAlpha on solid fills
// - CGContextSetAlpha on FreeType text rendering
// - CGImageMaskCreate stenciling via CGContextDrawImage (including global alpha)
// - kCGBlendModePlusDarker on opaque and semi-transparent premultiplied colors
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(cond, ...) do { \
    if (!(cond)) { \
        failures++; \
        fprintf(stderr, "FAIL line %d: ", __LINE__); \
        fprintf(stderr, __VA_ARGS__); \
        fprintf(stderr, "\n"); \
    } \
} while (0)

static BOOL nearByte(int got, int expected) {
    return abs(got - expected) <= 2;
}

static CGContextRef makeRGBAContext(int width, int height, uint8_t *buf) {
    memset(buf, 0, (size_t) width * (size_t) height * 4);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, (size_t) width, (size_t) height, 8,
                                             (size_t) width * 4, rgb,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    return ctx;
}

static void testSolidFillGlobalAlpha(void) {
    uint8_t buf[8 * 8 * 4];
    CGContextRef ctx = makeRGBAContext(8, 8, buf);

    CGContextSetAlpha(ctx, 0.5f);
    CGContextSetRGBFillColor(ctx, 1.0f, 0.0f, 0.0f, 1.0f);
    CGContextFillRect(ctx, CGRectMake(0, 0, 8, 8));

    const uint8_t *px = buf + (4 * 8 + 4) * 4;
    CHECK(nearByte(px[0], 128) && px[1] == 0 && px[2] == 0 && nearByte(px[3], 128),
          "solid fill alpha 0.5 got (%u,%u,%u,%u) expected (128,0,0,128)",
          px[0], px[1], px[2], px[3]);

    memset(buf, 0, sizeof(buf));
    CGContextSetAlpha(ctx, 0.0f);
    CGContextFillRect(ctx, CGRectMake(0, 0, 8, 8));
    CHECK(px[0] == 0 && px[3] == 0, "solid fill alpha 0.0 got (%u,%u) expected (0,0)", px[0], px[3]);

    memset(buf, 0, sizeof(buf));
    CGContextSetAlpha(ctx, -0.5f);
    CGContextFillRect(ctx, CGRectMake(0, 0, 8, 8));
    CHECK(px[0] == 0 && px[3] == 0, "solid fill negative alpha got (%u,%u) expected (0,0)", px[0], px[3]);

    CGContextRelease(ctx);
}

static void testImageMaskStencilAndAlpha(void) {
    const int w = 8, h = 4;
    uint8_t maskBytes[w * h];
    for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
            // Quartz image mask: 0 paints with fill color, 255 is transparent.
            maskBytes[y * w + x] = (x < w / 2) ? 0 : 255;
        }
    }
    CGDataProviderRef dp = CGDataProviderCreateWithData(NULL, maskBytes, sizeof(maskBytes), NULL);
    CGImageRef mask = CGImageMaskCreate(w, h, 8, 8, w, dp, NULL, false);
    CGDataProviderRelease(dp);
    CHECK(mask != NULL && CGImageIsMask(mask), "CGImageMaskCreate produces a mask image");

    uint8_t buf[w * h * 4];
    CGContextRef ctx = makeRGBAContext(w, h, buf);
    CGContextSetRGBFillColor(ctx, 1.0f, 0.25f, 0.0f, 1.0f);
    CGContextSetAlpha(ctx, 0.5f);
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), mask);

    const uint8_t *painted = buf + (2 * w + 1) * 4;
    const uint8_t *maskedOut = buf + (2 * w + 6) * 4;
    CHECK(nearByte(painted[0], 128) && nearByte(painted[1], 32) && painted[2] == 0 && nearByte(painted[3], 128),
          "mask=0 pixel with fill(1,0.25,0,1) alpha 0.5 got (%u,%u,%u,%u) expected (128,32,0,128)",
          painted[0], painted[1], painted[2], painted[3]);
    CHECK(maskedOut[0] == 0 && maskedOut[1] == 0 && maskedOut[2] == 0 && maskedOut[3] == 0,
          "mask=255 pixel got (%u,%u,%u,%u) expected (0,0,0,0)",
          maskedOut[0], maskedOut[1], maskedOut[2], maskedOut[3]);

    CGContextRelease(ctx);
    CGImageRelease(mask);
}

static void renderTextWithAlpha(CTFontRef font, CGFloat alpha, uint8_t *buf, int w, int h) {
    CGContextRef ctx = makeRGBAContext(w, h, buf);
    CGContextSetRGBFillColor(ctx, 1.0f, 0.0f, 0.0f, 1.0f);
    CGContextSetAlpha(ctx, alpha);
    CFStringRef keys[1] = { kCTFontAttributeName };
    CFTypeRef values[1] = { font };
    CFDictionaryRef attrs = CFDictionaryCreate(NULL, (const void **) keys, (const void **) values, 1,
                                               &kCFTypeDictionaryKeyCallBacks,
                                               &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef str = CFAttributedStringCreate(NULL, CFSTR("H"), attrs);
    CTLineRef line = CTLineCreateWithAttributedString(str);
    CGContextSetTextPosition(ctx, 4, 8);
    CTLineDraw(line, ctx);
    CFRelease(line);
    CFRelease(str);
    CFRelease(attrs);
    CGContextRelease(ctx);
}

static void testFreeTypeTextGlobalAlpha(const char *fontPath) {
    NSData *data = [NSData dataWithContentsOfFile: [NSString stringWithUTF8String: fontPath]];
    if (data == nil) {
        fprintf(stderr, "FAIL: missing font %s\n", fontPath);
        failures++;
        return;
    }
    CGDataProviderRef dp = CGDataProviderCreateWithCFData((CFDataRef) data);
    CGFontRef cgFont = CGFontCreateWithDataProvider(dp);
    CGDataProviderRelease(dp);
    CHECK(cgFont != NULL, "CGFontCreateWithDataProvider succeeds");
    if (cgFont == NULL)
        return;
    CTFontRef font = CTFontCreateWithGraphicsFont(cgFont, 24.0f, NULL, NULL);
    CGFontRelease(cgFont);

    const int w = 48, h = 40;
    uint8_t fullBuf[w * h * 4];
    uint8_t halfBuf[w * h * 4];
    uint8_t zeroBuf[w * h * 4];

    renderTextWithAlpha(font, 1.0f, fullBuf, w, h);
    renderTextWithAlpha(font, 0.5f, halfBuf, w, h);
    renderTextWithAlpha(font, 0.0f, zeroBuf, w, h);

    int maxAlphaFull = 0, maxAlphaHalf = 0, maxAlphaZero = 0;
    long sumAlphaFull = 0, sumAlphaHalf = 0;
    for (int i = 0; i < w * h; i++) {
        uint8_t aFull = fullBuf[i * 4 + 3];
        uint8_t aHalf = halfBuf[i * 4 + 3];
        uint8_t aZero = zeroBuf[i * 4 + 3];
        if (aFull > maxAlphaFull) maxAlphaFull = aFull;
        if (aHalf > maxAlphaHalf) maxAlphaHalf = aHalf;
        if (aZero > maxAlphaZero) maxAlphaZero = aZero;
        sumAlphaFull += aFull;
        sumAlphaHalf += aHalf;
    }

    CHECK(maxAlphaFull >= 200, "full-alpha text rendered (maxAlpha=%d)", maxAlphaFull);
    CHECK(maxAlphaHalf > 0 && maxAlphaHalf <= 135, "half-alpha text maxAlpha=%d expected <=135", maxAlphaHalf);
    CHECK(sumAlphaHalf > 0 && fabs((double) sumAlphaHalf - 0.5 * (double) sumAlphaFull) <= 0.1 * (double) sumAlphaFull,
          "half-alpha text sum=%ld expected ~50%% of full=%ld", sumAlphaHalf, sumAlphaFull);
    CHECK(maxAlphaZero == 0, "zero-alpha text rendered nothing (maxAlpha=%d)", maxAlphaZero);

    CFRelease(font);
}

static void testPlusDarkerBlendMode(void) {
    uint8_t buf[5 * 1 * 4];
    CGContextRef ctx = makeRGBAContext(5, 1, buf);

    // Pixel 0: opaque (0.8, 0.6, 0.4) over opaque (0.5, 0.5, 0.5) -> (0.3, 0.1, 0.0, 1.0)
    // Pixel 1: opaque white (1, 1, 1, 1) as backdrop for transparent source (0, 0, 0, 0)
    // Pixel 2: opaque white (1, 1, 1, 1) as backdrop for 50% red (1, 0, 0, 0.5)
    // Pixel 3: clear (0, 0, 0, 0) as backdrop for opaque red (1, 0, 0, 1)
    // Pixel 4: 50% blue-grey (0.5, 0.5, 1.0, 0.5) backdrop + 50% orange (1.0, 0.5, 0.0, 0.5)
    //          -> (191, 127, 127, 255): D + S - max(0, Da + Sa - 1) on premultiplied values,
    //          as observed on macOS 10.14.4 and 26.7.3
    CGContextSetRGBFillColor(ctx, 0.5f, 0.5f, 0.5f, 1.0f);
    CGContextFillRect(ctx, CGRectMake(0, 0, 1, 1));
    CGContextSetRGBFillColor(ctx, 1.0f, 1.0f, 1.0f, 1.0f);
    CGContextFillRect(ctx, CGRectMake(1, 0, 2, 1));
    CGContextSetRGBFillColor(ctx, 0.5f, 0.5f, 1.0f, 0.5f);
    CGContextFillRect(ctx, CGRectMake(4, 0, 1, 1));

    CGContextSetBlendMode(ctx, kCGBlendModePlusDarker);

    CGContextSetRGBFillColor(ctx, 0.8f, 0.6f, 0.4f, 1.0f);
    CGContextFillRect(ctx, CGRectMake(0, 0, 1, 1));

    CGContextSetRGBFillColor(ctx, 0.0f, 0.0f, 0.0f, 0.0f);
    CGContextFillRect(ctx, CGRectMake(1, 0, 1, 1));

    CGContextSetRGBFillColor(ctx, 1.0f, 0.0f, 0.0f, 0.5f);
    CGContextFillRect(ctx, CGRectMake(2, 0, 1, 1));

    CGContextSetRGBFillColor(ctx, 1.0f, 0.0f, 0.0f, 1.0f);
    CGContextFillRect(ctx, CGRectMake(3, 0, 1, 1));

    CGContextSetRGBFillColor(ctx, 1.0f, 0.5f, 0.0f, 0.5f);
    CGContextFillRect(ctx, CGRectMake(4, 0, 1, 1));

    CHECK(nearByte(buf[0], 77) && nearByte(buf[1], 26) && nearByte(buf[2], 0) && buf[3] == 255,
          "PlusDarker opaque got (%u,%u,%u,%u) expected (77,26,0,255)",
          buf[0], buf[1], buf[2], buf[3]);
    CHECK(buf[4] == 255 && buf[5] == 255 && buf[6] == 255 && buf[7] == 255,
          "PlusDarker clear-over-white got (%u,%u,%u,%u) expected (255,255,255,255)",
          buf[4], buf[5], buf[6], buf[7]);
    CHECK(nearByte(buf[8], 255) && nearByte(buf[9], 128) && nearByte(buf[10], 128) && buf[11] == 255,
          "PlusDarker half-red-over-white got (%u,%u,%u,%u) expected (255,128,128,255)",
          buf[8], buf[9], buf[10], buf[11]);
    CHECK(buf[12] == 255 && buf[13] == 0 && buf[14] == 0 && buf[15] == 255,
          "PlusDarker red-over-clear got (%u,%u,%u,%u) expected (255,0,0,255)",
          buf[12], buf[13], buf[14], buf[15]);
    CHECK(nearByte(buf[16], 191) && nearByte(buf[17], 127) && nearByte(buf[18], 127) && nearByte(buf[19], 255),
          "PlusDarker semi-over-semi got (%u,%u,%u,%u) expected (191,127,127,255)",
          buf[16], buf[17], buf[18], buf[19]);

    CGContextRelease(ctx);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: %s <DejaVuSans.ttf>\n", argv[0]);
            return 2;
        }
        testSolidFillGlobalAlpha();
        testImageMaskStencilAndAlpha();
        testFreeTypeTextGlobalAlpha(argv[1]);
        testPlusDarkerBlendMode();
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
