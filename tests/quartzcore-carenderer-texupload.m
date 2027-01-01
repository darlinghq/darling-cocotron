// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Regression test for CATexImage2DCGImage in QuartzCore/CARenderer.m:
// 1. 32-bit CGImage alpha/byte-order formats (PremultipliedLast/Last/NoneSkipLast and
//    PremultipliedFirst/First/NoneSkipFirst across 32Little, 32Big, Default), NoneSkip
//    opaque alpha=1.0 with zero/garbage alpha bytes, unpremultiplied premultiplication,
//    and 24-bit RGB (kCGImageAlphaNone).
// 2. Padded bytesPerRow stride (bpr=64, last-row-tight, non-mult4, 13x1), GL unpack + PBO
//    state isolation/preservation, backdrop path, and non-vacuous invalid/unsupported
//    input rejections against an opaque seed.
// Needs a GL-capable backend (Wayland or X11).
#define GL_GLEXT_PROTOTYPES 1
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CANVAS_W 64
#define CANVAS_H 64

@interface CARenderer (TexUploadTestBackdrop)
- (void)_setBackdropImage:(CGImageRef)image;
@end

static int failures = 0;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

static BOOL approxPixel(const uint8_t *p, int r, int g, int b) {
    return abs((int)p[0] - r) <= 4 && abs((int)p[1] - g) <= 4 && abs((int)p[2] - b) <= 4;
}

static void encodePixel32(uint8_t *d, CGBitmapInfo info, uint8_t r, uint8_t g, uint8_t b, uint8_t a) {
    CGImageAlphaInfo alpha = info & kCGBitmapAlphaInfoMask;
    BOOL little = ((info & kCGBitmapByteOrderMask) == kCGBitmapByteOrder32Little);
    BOOL last = (alpha == kCGImageAlphaPremultipliedLast || alpha == kCGImageAlphaLast || alpha == kCGImageAlphaNoneSkipLast);
    if (last) {
        d[0] = little ? a : r; d[1] = little ? b : g; d[2] = little ? g : b; d[3] = little ? r : a;
    } else {
        d[0] = little ? b : a; d[1] = little ? g : r; d[2] = little ? r : g; d[3] = little ? a : b;
    }
}

static CGImageRef makeImageWithSpace(size_t w, size_t h, size_t bpc, size_t bpp, size_t bpr,
                                     CGColorSpaceRef space, CGBitmapInfo info, const void *bytes, size_t len) {
    CFDataRef data = CFDataCreate(NULL, (const UInt8 *)bytes, (CFIndex)len);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGImageRef img = CGImageCreate(w, h, bpc, bpp, bpr, space, info, provider, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CFRelease(data);
    return img;
}

static CGImageRef makeImageWithBytes(size_t w, size_t h, size_t bpc, size_t bpp, size_t bpr,
                                     CGBitmapInfo info, const void *bytes, size_t len) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGImageRef img = makeImageWithSpace(w, h, bpc, bpp, bpr, space, info, bytes, len);
    CGColorSpaceRelease(space);
    return img;
}

static void expectedColorAt(size_t col, size_t row, size_t w, size_t h, uint8_t *r, uint8_t *g, uint8_t *b) {
    *r = (uint8_t)(40 + (col * 15) % 200);
    *g = (uint8_t)(30 + (row * 17) % 200);
    *b = (uint8_t)(50 + ((col + row * 3) * 11) % 190);
    if (col == 0 && row == 0) { *r = 240; *g = 20; *b = 10; }
    else if (col == w - 1 && row == 0) { *r = 10; *g = 240; *b = 20; }
    else if (col == 0 && row == h - 1) { *r = 20; *g = 10; *b = 240; }
    else if (col == w - 1 && row == h - 1) { *r = 230; *g = 220; *b = 30; }
}

static CGImageRef makePattern32(size_t w, size_t h, size_t bpr, size_t dataLen, CGBitmapInfo info, uint8_t alphaByte) {
    uint8_t *buf = malloc(dataLen);
    memset(buf, 0xA5, dataLen);
    for (size_t row = 0; row < h; row++) {
        for (size_t col = 0; col < w; col++) {
            uint8_t r, g, b;
            expectedColorAt(col, row, w, h, &r, &g, &b);
            encodePixel32(buf + row * bpr + col * 4, info, r, g, b, alphaByte);
        }
    }
    CGImageRef img = makeImageWithBytes(w, h, 8, 32, bpr, info, buf, dataLen);
    free(buf);
    return img;
}

static void renderImageLayer(CARenderer *renderer, CGImageRef img, CGFloat w, CGFloat h,
                             CGFloat bgR, CGFloat bgG, CGFloat bgB, CGFloat bgA) {
    CALayer *root = [CALayer layer];
    root.anchorPoint = CGPointZero;
    root.position = CGPointZero;
    root.bounds = CGRectMake(0, 0, CANVAS_W, CANVAS_H);
    CGColorRef bg = CGColorCreateGenericRGB(bgR, bgG, bgB, bgA);
    root.backgroundColor = bg;
    CGColorRelease(bg);

    CALayer *child = [CALayer layer];
    child.anchorPoint = CGPointZero;
    child.position = CGPointZero;
    child.bounds = CGRectMake(0, 0, w, h);
    child.minificationFilter = kCAFilterNearest;
    child.magnificationFilter = kCAFilterNearest;
    child.contents = (id)img;
    [root addSublayer:child];

    renderer.layer = root;
    [renderer render];
    glFinish();
}

static void readCanvasPixel(size_t glX, size_t glY, uint8_t out[4]) {
    glReadPixels((GLint)glX, (GLint)glY, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, out);
}

static void verifyPatternRendered(CARenderer *renderer, CGImageRef img, size_t w, size_t h, const char *label) {
    CHECK(img != NULL, "%s: failed to create CGImage", label);
    if (img == NULL)
        return;
    renderImageLayer(renderer, img, (CGFloat)w, (CGFloat)h, 20.0 / 255.0, 40.0 / 255.0, 220.0 / 255.0, 1.0);
    for (size_t row = 0; row < h; row++) {
        for (size_t col = 0; col < w; col++) {
            uint8_t er, eg, eb, got[4] = {0};
            expectedColorAt(col, row, w, h, &er, &eg, &eb);
            readCanvasPixel(col, h - 1 - row, got);
            if (!approxPixel(got, er, eg, eb)) {
                CHECK(0, "%s pixel (%zu,%zu): got (%u,%u,%u,%u) expected (%u,%u,%u)",
                      label, col, row, got[0], got[1], got[2], got[3], er, eg, eb);
                return;
            }
        }
    }
}

static void checkPattern32(CARenderer *renderer, size_t w, size_t h, size_t bpr, size_t dataLen,
                           CGBitmapInfo info, uint8_t alphaByte, const char *label) {
    CGImageRef img = makePattern32(w, h, bpr, dataLen, info, alphaByte);
    verifyPatternRendered(renderer, img, w, h, label);
    CGImageRelease(img);
}

static void verifyRejectedAsTransparent(CARenderer *renderer, CGImageRef invalidImg, CGFloat w, CGFloat h, const char *label) {
    CHECK(invalidImg != NULL, "%s: CGImageCreate returned NULL", label);
    if (invalidImg == NULL)
        return;
    uint8_t redBuf[16];
    for (int i = 0; i < 4; i++)
        encodePixel32(redBuf + i * 4, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big, 240, 20, 10, 255);
    CGImageRef seed = makeImageWithBytes(2, 2, 8, 32, 8, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big, redBuf, sizeof(redBuf));
    renderImageLayer(renderer, seed, w, h, 20.0 / 255.0, 40.0 / 255.0, 220.0 / 255.0, 1.0);
    CGImageRelease(seed);
    uint8_t seeded[4] = {0}, got[4] = {0};
    readCanvasPixel(1, 1, seeded);
    CHECK(approxPixel(seeded, 240, 20, 10), "%s: seed failed (%u,%u,%u)", label, seeded[0], seeded[1], seeded[2]);

    renderImageLayer(renderer, invalidImg, w, h, 20.0 / 255.0, 40.0 / 255.0, 220.0 / 255.0, 1.0);
    readCanvasPixel(1, 1, got);
    CHECK(approxPixel(got, 20, 40, 220), "%s: expected transparent fallback (20,40,220), got (%u,%u,%u)", label, got[0], got[1], got[2]);
}

// A 2x2 image of one color in the given layout, over a blue background. The color is compared with a tolerance,
// as the conversion to the space of the screen depends on the color space.
static void checkLayout(CARenderer *renderer, CGColorSpaceRef space, size_t bpc, size_t samples, CGBitmapInfo info,
                        const void *pixel, int r, int g, int b, const char *label) {
    size_t bpp = bpc * samples, bytes = bpp / 8;
    uint8_t buffer[4 * 16], got[4] = {0};

    for (size_t i = 0; i < 4; i++)
        memcpy(buffer + i * bytes, pixel, bytes);
    CGImageRef image = makeImageWithSpace(2, 2, bpc, bpp, 2 * bytes, space, info, buffer, 4 * bytes);
    CHECK(image != NULL, "%s: CGImageCreate returned NULL", label);
    if (image == NULL)
        return;
    renderImageLayer(renderer, image, 2, 2, 20.0 / 255.0, 40.0 / 255.0, 220.0 / 255.0, 1.0);
    readCanvasPixel(1, 1, got);
    CHECK(abs((int)got[0] - r) <= 6 && abs((int)got[1] - g) <= 6 && abs((int)got[2] - b) <= 6,
          "%s: got (%u,%u,%u), expected (%d,%d,%d)", label, got[0], got[1], got[2], r, g, b);
    CGImageRelease(image);
}

static void checkOtherLayouts(CARenderer *renderer) {
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGColorSpaceRef cmyk = CGColorSpaceCreateDeviceCMYK();
    const uint8_t white8[1] = {255}, black8[1] = {0}, clear8[2] = {255, 0}, half8[2] = {255, 128};
    const uint8_t premultiplied8[2] = {128, 128}, white32[4] = {0, 0, 0, 0};
    const uint16_t white16[1] = {0xFFFF}, clear16[2] = {0xFFFF, 0}, red16[4] = {0xFFFF, 0, 0, 0xFFFF};
    const uint16_t skipped16[4] = {0xFFFF, 0, 0, 0}, half16[4] = {0xFFFF, 0, 0, 0x8000};
    const float redFloat[4] = {1, 0, 0, 1};

    checkLayout(renderer, gray, 8, 1, kCGImageAlphaNone, white8, 255, 255, 255, "gray 8, white");
    checkLayout(renderer, gray, 8, 1, kCGImageAlphaNone, black8, 0, 0, 0, "gray 8, black");
    checkLayout(renderer, gray, 8, 2, kCGImageAlphaLast, clear8, 20, 40, 220, "gray and alpha 8, transparent");
    checkLayout(renderer, gray, 8, 2, kCGImageAlphaLast, half8, 138, 148, 237, "gray and alpha 8, half");
    checkLayout(renderer, gray, 8, 2, kCGImageAlphaPremultipliedLast, premultiplied8, 138, 148, 237,
                "gray and alpha 8, premultiplied");
    checkLayout(renderer, gray, 16, 1, kCGImageAlphaNone | kCGBitmapByteOrder16Host, white16, 255, 255, 255, "gray 16");
    checkLayout(renderer, gray, 16, 2, kCGImageAlphaLast | kCGBitmapByteOrder16Host, clear16, 20, 40, 220,
                "gray and alpha 16, transparent");
    checkLayout(renderer, rgb, 16, 3, kCGImageAlphaNone | kCGBitmapByteOrder16Host, red16, 255, 0, 0, "RGB 16");
    checkLayout(renderer, rgb, 16, 4, kCGImageAlphaLast | kCGBitmapByteOrder16Host, red16, 255, 0, 0, "RGBA 16");
    checkLayout(renderer, rgb, 16, 4, kCGImageAlphaLast | kCGBitmapByteOrder16Host, half16, 138, 20, 110,
                "RGBA 16, half");
    checkLayout(renderer, rgb, 16, 4, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder16Host, skipped16, 255, 0, 0,
                "RGBX 16");
    checkLayout(renderer, rgb, 32, 4, kCGImageAlphaPremultipliedLast | kCGBitmapFloatComponents | kCGBitmapByteOrder32Host,
                redFloat, 255, 0, 0, "RGBA float");
    checkLayout(renderer, cmyk, 8, 4, kCGImageAlphaNone, white32, 255, 255, 255, "CMYK, no ink");
    CGColorSpaceRelease(gray);
    CGColorSpaceRelease(rgb);
    CGColorSpaceRelease(cmyk);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, CANVAS_W, CANVAS_H);
        NSWindow *window = [[NSWindow alloc] initWithContentRect:frame styleMask:NSBorderlessWindowMask
                                                         backing:NSBackingStoreBuffered defer:NO];
        NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame:frame];
        [window setContentView:view];
        [view release];
        NSOpenGLContext *context = [view openGLContext];
        if (context == nil || [context CGLContextObj] == NULL)
            return 2;
        [view lockFocus];
        if (CGLGetCurrentContext() != [context CGLContextObj])
            return 3;

        glViewport(0, 0, CANVAS_W, CANVAS_H);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, CANVAS_W, 0, CANVAS_H, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glPixelStorei(GL_PACK_ALIGNMENT, 1);

        CARenderer *renderer = [CARenderer rendererWithCGLContext:[context CGLContextObj] options:nil];
        renderer.bounds = CGRectMake(0, 0, CANVAS_W, CANVAS_H);

        // 1. All 32-bit alpha & byte-order combinations (4x4 tight)
        struct { CGBitmapInfo info; uint8_t a; const char *name; } formats[] = {
            {kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, 255, "PremulLast|32Little"},
            {kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big, 255, "PremulLast|32Big"},
            {kCGImageAlphaPremultipliedLast | kCGBitmapByteOrderDefault, 255, "PremulLast|Default"},
            {kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, 255, "PremulFirst|32Little"},
            {kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Big, 255, "PremulFirst|32Big"},
            {kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrderDefault, 255, "PremulFirst|Default"},
            {kCGImageAlphaLast | kCGBitmapByteOrder32Little, 255, "Last|32Little"},
            {kCGImageAlphaLast | kCGBitmapByteOrder32Big, 255, "Last|32Big"},
            {kCGImageAlphaLast | kCGBitmapByteOrderDefault, 255, "Last|Default"},
            {kCGImageAlphaFirst | kCGBitmapByteOrder32Little, 255, "First|32Little"},
            {kCGImageAlphaFirst | kCGBitmapByteOrder32Big, 255, "First|32Big"},
            {kCGImageAlphaFirst | kCGBitmapByteOrderDefault, 255, "First|Default"},
            {kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Little, 0x00, "NoneSkipLast|32Little(a=0)"},
            {kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Little, 0x55, "NoneSkipLast|32Little(a=0x55)"},
            {kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big, 0x00, "NoneSkipLast|32Big(a=0)"},
            {kCGImageAlphaNoneSkipLast | kCGBitmapByteOrderDefault, 0x00, "NoneSkipLast|Default(a=0)"},
            {kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little, 0x00, "NoneSkipFirst|32Little(a=0)"},
            {kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little, 0x55, "NoneSkipFirst|32Little(a=0x55)"},
            {kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Big, 0x00, "NoneSkipFirst|32Big(a=0)"},
            {kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrderDefault, 0x00, "NoneSkipFirst|Default(a=0)"},
        };
        for (size_t i = 0; i < sizeof(formats) / sizeof(formats[0]); i++)
            checkPattern32(renderer, 4, 4, 16, 64, formats[i].info, formats[i].a, formats[i].name);

        // 2. Unpremultiplied semi-transparent (A=128) over black and blue, zero alpha, and padded.
        CGBitmapInfo unpremul[] = {
            kCGImageAlphaLast | kCGBitmapByteOrder32Little, kCGImageAlphaLast | kCGBitmapByteOrder32Big,
            kCGImageAlphaFirst | kCGBitmapByteOrder32Little, kCGImageAlphaFirst | kCGBitmapByteOrder32Big,
        };
        for (size_t i = 0; i < sizeof(unpremul) / sizeof(unpremul[0]); i++) {
            uint8_t px[16], got[4] = {0};
            for (int k = 0; k < 4; k++)
                encodePixel32(px + k * 4, unpremul[i], 200, 120, 40, 128);
            CGImageRef img = makeImageWithBytes(2, 2, 8, 32, 8, unpremul[i], px, sizeof(px));
            renderImageLayer(renderer, img, 2, 2, 0, 0, 0, 1);
            readCanvasPixel(0, 0, got);
            CHECK(approxPixel(got, 100, 60, 20), "unpremul black %zu: (%u,%u,%u)", i, got[0], got[1], got[2]);
            renderImageLayer(renderer, img, 2, 2, 20.0 / 255.0, 40.0 / 255.0, 220.0 / 255.0, 1.0);
            readCanvasPixel(0, 0, got);
            CHECK(approxPixel(got, 110, 80, 130), "unpremul blue %zu: (%u,%u,%u)", i, got[0], got[1], got[2]);
            CGImageRelease(img);
            for (int k = 0; k < 4; k++)
                encodePixel32(px + k * 4, unpremul[i], 200, 120, 40, 0);
            CGImageRef transp = makeImageWithBytes(2, 2, 8, 32, 8, unpremul[i], px, sizeof(px));
            verifyRejectedAsTransparent(renderer, transp, 2, 2, "unpremul zero-alpha");
            CGImageRelease(transp);
        }
        checkPattern32(renderer, 13, 13, 64, 13 * 64, kCGImageAlphaLast | kCGBitmapByteOrder32Little, 255, "13x13 bpr=64 Last|32Little");
        checkPattern32(renderer, 13, 13, 64, 13 * 64, kCGImageAlphaFirst | kCGBitmapByteOrder32Big, 255, "13x13 bpr=64 First|32Big");

        // 3. Padded bytesPerRow cases (0x2001, last-row-tight, non-mult4, 13x1).
        checkPattern32(renderer, 13, 13, 64, 13 * 64, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, 255, "13x13 bpr=64 PremulLast|32Little");
        checkPattern32(renderer, 13, 13, 64, 12 * 64 + 13 * 4, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Big, 255, "13x13 bpr=64 last-row-tight");
        checkPattern32(renderer, 13, 13, 54, 13 * 54, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, 255, "13x13 bpr=54 non-mult4");
        checkPattern32(renderer, 13, 1, 64, 13 * 4, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, 255, "13x1 bpr=64 tight");

        // 4. 24-bit RGB (kCGImageAlphaNone): tight (39), mult-of-3 (42), non-mult-of-3 (44).
        size_t rgbStrides[] = {39, 42, 44};
        const char *rgbNames[] = {"24bpp RGB tight bpr=39", "24bpp RGB rowLength bpr=42", "24bpp RGB packed bpr=44"};
        for (size_t s = 0; s < 3; s++) {
            size_t bpr = rgbStrides[s], sz = 13 * bpr;
            uint8_t *rgbBuf = malloc(sz);
            memset(rgbBuf, 0xA5, sz);
            for (size_t row = 0; row < 13; row++)
                for (size_t col = 0; col < 13; col++)
                    expectedColorAt(col, row, 13, 13, rgbBuf + row * bpr + col * 3,
                                    rgbBuf + row * bpr + col * 3 + 1, rgbBuf + row * bpr + col * 3 + 2);
            CGImageRef imgRgb = makeImageWithBytes(13, 13, 8, 24, bpr, kCGImageAlphaNone, rgbBuf, sz);
            verifyPatternRendered(renderer, imgRgb, 13, 13, rgbNames[s]);
            CGImageRelease(imgRgb);
            free(rgbBuf);
        }

        // 5. Caller unpack + PBO state isolation & preservation across rowLength!=0, 0, fallback.
        GLuint pbo = 0;
        uint8_t pboData[256];
        memset(pboData, 0x5A, sizeof(pboData));
        glGenBuffers(1, &pbo);
        glBindBuffer(GL_PIXEL_UNPACK_BUFFER, pbo);
        glBufferData(GL_PIXEL_UNPACK_BUFFER, sizeof(pboData), pboData, GL_STATIC_DRAW);
        glPixelStorei(GL_UNPACK_ROW_LENGTH, 7);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 8);
        glPixelStorei(GL_UNPACK_SKIP_PIXELS, 3);
        glPixelStorei(GL_UNPACK_SKIP_ROWS, 2);
        glPixelStorei(GL_UNPACK_SWAP_BYTES, GL_TRUE);

        checkPattern32(renderer, 13, 13, 64, 13 * 64, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, 255, "dirty unpack/PBO padded");
        checkPattern32(renderer, 13, 13, 52, 13 * 52, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Big, 255, "dirty unpack/PBO tight");
        // A 16 bit byte order on 32 bit pixels is not uploaded.
        uint8_t refused[13 * 64];
        memset(refused, 0xFF, sizeof(refused));
        CGImageRef refusedImg = makeImageWithBytes(13, 13, 8, 32, 64, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder16Little, refused, sizeof(refused));
        verifyRejectedAsTransparent(renderer, refusedImg, 13, 13, "dirty unpack/PBO fallback");
        CGImageRelease(refusedImg);

        GLint rl = -1, al = -1, sp = -1, sr = -1, sb = -1, pb = -1;
        glGetIntegerv(GL_UNPACK_ROW_LENGTH, &rl);
        glGetIntegerv(GL_UNPACK_ALIGNMENT, &al);
        glGetIntegerv(GL_UNPACK_SKIP_PIXELS, &sp);
        glGetIntegerv(GL_UNPACK_SKIP_ROWS, &sr);
        glGetIntegerv(GL_UNPACK_SWAP_BYTES, &sb);
        glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &pb);
        CHECK(rl == 7 && al == 8 && sp == 3 && sr == 2 && sb == GL_TRUE && pb == (GLint)pbo,
              "unpack/PBO state clobbered: rl=%d al=%d sp=%d sr=%d sb=%d pb=%d", rl, al, sp, sr, sb, pb);

        glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
        glDeleteBuffers(1, &pbo);
        glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
        glPixelStorei(GL_UNPACK_SKIP_PIXELS, 0);
        glPixelStorei(GL_UNPACK_SKIP_ROWS, 0);
        glPixelStorei(GL_UNPACK_SWAP_BYTES, GL_FALSE);

        // 6. Backdrop path (_setBackdropImage:) with padded 32Little|PremultipliedLast.
        CGImageRef backdrop = makePattern32(CANVAS_W, CANVAS_H, CANVAS_W * 4 + 16, CANVAS_H * (CANVAS_W * 4 + 16),
                                            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, 255);
        [renderer _setBackdropImage:backdrop];
        CALayer *emptyRoot = [CALayer layer];
        emptyRoot.anchorPoint = CGPointZero;
        emptyRoot.position = CGPointZero;
        emptyRoot.bounds = CGRectMake(0, 0, CANVAS_W, CANVAS_H);
        renderer.layer = emptyRoot;
        [renderer render];
        glFinish();
        uint8_t bd0[4] = {0}, bdCorner[4] = {0};
        readCanvasPixel(0, CANVAS_H - 1, bd0);
        readCanvasPixel(CANVAS_W - 1, 0, bdCorner);
        CHECK(approxPixel(bd0, 240, 20, 10), "backdrop top-left (%u,%u,%u)", bd0[0], bd0[1], bd0[2]);
        CHECK(approxPixel(bdCorner, 230, 220, 30), "backdrop bottom-right (%u,%u,%u)", bdCorner[0], bdCorner[1], bdCorner[2]);
        [renderer _setBackdropImage:NULL];
        CGImageRelease(backdrop);

        // 7. Non-vacuous invalid & unsupported input rejections.
        uint8_t smallBuf[64] = {0}, onePx[4] = {255, 0, 0, 255};
        uint8_t badFmtPx[16];
        memset(badFmtPx, 0xFF, sizeof(badFmtPx));
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        // macOS makes no image of data that lacks rows (26.7.3 and 15.8.3,
        // https://github.com/cristim/darling/actions/runs/51236326322), of rows shorter than their pixels, of no columns (26.7.3,
        // https://github.com/cristim/darling/actions/runs/51220479477) or of empty data (26.7.3 and 15.8.3,
        // https://github.com/cristim/darling/actions/runs/53116976316).
        struct { CGImageRef img; const char *name; } never[] = {
            {makeImageWithSpace(13, 2, 8, 32, 16, rgb, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, smallBuf, sizeof(smallBuf)), "undersized bpr"},
            {makeImageWithSpace(0, 4, 8, 32, 16, rgb, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, onePx, sizeof(onePx)), "zero width"},
            {makeImageWithSpace(4, 4, 8, 32, 16, rgb, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, onePx, 0), "empty CFData"},
            {makeImageWithSpace(13, 13, 8, 32, 64, rgb, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little, smallBuf, 16), "data lacking rows"},
        };
        for (size_t i = 0; i < sizeof(never) / sizeof(never[0]); i++) {
            CHECK(never[i].img == NULL, "%s: CGImageCreate made an image", never[i].name);
            CGImageRelease(never[i].img);
        }
        struct { CGImageRef img; CGFloat w, h; const char *name; } rejects[] = {
            {makeImageWithSpace(2, 2, 8, 32, 8, rgb, kCGBitmapByteOrder16Little | kCGImageAlphaPremultipliedLast, badFmtPx, sizeof(badFmtPx)), 2, 2, "16Little byteOrder on 32bpp"},
            {makeImageWithSpace(2, 2, 8, 32, 8, rgb, kCGImagePixelFormatRGB101010 | kCGImageAlphaPremultipliedLast, badFmtPx, sizeof(badFmtPx)), 2, 2, "non-packed pixel format"},
        };
        CGColorSpaceRelease(rgb);
        for (size_t i = 0; i < sizeof(rejects) / sizeof(rejects[0]); i++) {
            verifyRejectedAsTransparent(renderer, rejects[i].img, rejects[i].w, rejects[i].h, rejects[i].name);
            CGImageRelease(rejects[i].img);
        }

        // 8. Images that are not RGB with 8 bits a sample are drawn as well.
        checkOtherLayouts(renderer);

        CHECK(glGetError() == GL_NO_ERROR, "unexpected GL error");
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];

        if (failures == 0)
            puts("PASS: CARenderer CGImage format and stride texture upload");
        return failures != 0;
    }
}
