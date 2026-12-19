// CGImageHasAlpha reports whether an image or image mask carries alpha or mask coverage.
#import <CoreGraphics/CoreGraphics.h>
#if __has_include(<CoreGraphics/CoreGraphicsPrivate.h>)
#import <CoreGraphics/CoreGraphicsPrivate.h>
#endif
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } else { printf("PASS %s\n", #c); } } while (0)

static CGImageRef makeTestImage(size_t bpc, size_t bpp, CGColorSpaceRef cs, CGBitmapInfo info) {
    static const uint8_t buf[64 * 16] = {0};
    CGDataProviderRef dp = CGDataProviderCreateWithData(NULL, buf, sizeof(buf), NULL);
    CGImageRef img = CGImageCreate(4, 4, bpc, bpp, 4 * (bpp / 8), cs, info, dp, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(dp);
    return img;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    void *sym = dlsym(RTLD_DEFAULT, "CGImageHasAlpha");
    Dl_info own = {0}, info = {0};
    CHECK(dladdr((void *)CGImageGetWidth, &own) && own.dli_fname != NULL);
    CHECK(sym != NULL && dladdr(sym, &info) && info.dli_fname != NULL &&
          strstr(info.dli_fname, "CoreGraphics") != NULL &&
          strcmp(info.dli_fname, own.dli_fname) == 0);
    if (failures) {
        printf("FAILED %d\n", failures);
        [pool release];
        return 1;
    }

    bool (*hasAlphaFn)(CGImageRef) = sym;
    CHECK(hasAlphaFn(NULL) == false);

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    struct {
        size_t bpc;
        size_t bpp;
        CGColorSpaceRef cs;
        CGBitmapInfo info;
        bool expected;
    } cases[] = {
        { 8, 32, rgb, kCGImageAlphaPremultipliedLast, true },
        { 8, 32, rgb, kCGImageAlphaPremultipliedFirst, true },
        { 8, 32, rgb, kCGImageAlphaLast, true },
        { 8, 32, rgb, kCGImageAlphaFirst, true },
        { 8, 8, NULL, kCGImageAlphaOnly, true },
        { 8, 24, rgb, kCGImageAlphaNone, false },
        { 8, 32, rgb, kCGImageAlphaNoneSkipLast, false },
        { 8, 32, rgb, kCGImageAlphaNoneSkipFirst, false },
        // Upper CGBitmapInfo bits must not obscure alpha info.
        { 8, 32, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, true },
        { 8, 32, rgb, kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little, false },
        { 32, 128, rgb, kCGImageAlphaPremultipliedLast | kCGBitmapFloatComponents, true },
        // Invalid/reserved alpha info falls back safely to false.
        { 8, 8, gray, (CGBitmapInfo)9, false },
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        CGImageRef img = makeTestImage(cases[i].bpc, cases[i].bpp, cases[i].cs, cases[i].info);
        CHECK(img != NULL);
        if (img != NULL) {
            CHECK(hasAlphaFn(img) == cases[i].expected);
            CGImageRelease(img);
        }
    }

    // Bitmap context snapshot inherits alpha flag.
    CGContextRef ctxOpaque = CGBitmapContextCreate(NULL, 4, 4, 8, 16, rgb, kCGImageAlphaNoneSkipFirst);
    CGContextRef ctxAlpha = CGBitmapContextCreate(NULL, 4, 4, 8, 16, rgb, kCGImageAlphaPremultipliedLast);
    CGImageRef imgOpaque = ctxOpaque ? CGBitmapContextCreateImage(ctxOpaque) : NULL;
    CGImageRef imgAlpha = ctxAlpha ? CGBitmapContextCreateImage(ctxAlpha) : NULL;
    CHECK(imgOpaque != NULL && hasAlphaFn(imgOpaque) == false);
    CHECK(imgAlpha != NULL && hasAlphaFn(imgAlpha) == true);
    CGImageRelease(imgOpaque);
    CGImageRelease(imgAlpha);
    CGContextRelease(ctxOpaque);
    CGContextRelease(ctxAlpha);

    // 8-bpp and 1-bpc/1-bpp image masks report true.
    static const uint8_t maskBuf[16] = {0};
    CGDataProviderRef maskDP8 = CGDataProviderCreateWithData(NULL, maskBuf, sizeof(maskBuf), NULL);
    CGImageRef mask8 = CGImageMaskCreate(4, 4, 8, 8, 4, maskDP8, NULL, false);
    CGDataProviderRelease(maskDP8);
    CHECK(mask8 != NULL && hasAlphaFn(mask8) == true);

    CGDataProviderRef maskDP1 = CGDataProviderCreateWithData(NULL, maskBuf, 4, NULL);
    CGImageRef mask1 = CGImageMaskCreate(4, 4, 1, 1, 1, maskDP1, NULL, false);
    CGDataProviderRelease(maskDP1);
    CHECK(mask1 != NULL && hasAlphaFn(mask1) == true);

    // Opaque RGB image paired with an image mask via CGImageGetMask != NULL.
    if (mask8 != NULL) {
        CGImageRef base = makeTestImage(8, 24, rgb, kCGImageAlphaNone);
        CHECK(base != NULL);
        if (base != NULL) {
            CGImageRef masked = CGImageCreateWithMask(base, mask8);
            if (masked != NULL) {
                CHECK(hasAlphaFn(masked) == true);
                CGImageRelease(masked);
            } else {
                // Darling's O2Image copyWithMask: is unimplemented; exercise setMask: directly to cover CGImageGetMask.
                id objBase = (id)base;
                SEL setMaskSel = @selector(setMask:);
                CHECK([objBase respondsToSelector: setMaskSel]);
                if ([objBase respondsToSelector: setMaskSel]) {
                    [objBase performSelector: setMaskSel withObject: (id)mask8];
                    CHECK(hasAlphaFn(base) == true);
                }
            }
            CGImageRelease(base);
        }
    }

    CGImageRelease(mask1);
    CGImageRelease(mask8);
    CGColorSpaceRelease(gray);
    CGColorSpaceRelease(rgb);
    [pool release];
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
