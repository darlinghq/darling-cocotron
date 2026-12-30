// CFLAGS: -Wall -Wextra -Werror -framework CoreFoundation -framework CoreGraphics
// Copyright (C) 2026 Darling developers
//
// The Swift CGContext.draw(_:in:by:options:), called with the Swift convention: an SDR image is drawn; a PQ or HLG one
// is refused and left undrawn, and so is an extended-range one if a method would have to map its tones. Darling only for the refusal.
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>

extern __attribute__((swiftcall)) bool drawToneMapped(CGImageRef image, CGRect rect, uint32_t method,
        CFDictionaryRef options, __attribute__((swift_context)) CGContextRef context)
        __asm__("_$sSo12CGContextRefa12CoreGraphicsE4draw_2in2by7optionsSbSo07CGImageB0a_So6CGRectVSo13CGToneMappingVSo012CFDictionaryB0aSgtF");

static int failures;

// Draws a red 1x1 image of the named space, with a content headroom unless that is 0, into a cleared bitmap and checks the result and the pixel.
static void check(CFStringRef name, float headroom, uint32_t method, bool drawn) {
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(name);
    uint8_t source[4] = { 255, 0, 0, 255 }, target[4] = { 0, 0, 0, 0 };
    CGContextRef from = CGBitmapContextCreate(source, 1, 1, 8, 4, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGContextRef to = CGBitmapContextCreate(target, 1, 1, 8, 4, rgb, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGImageRef image = from != NULL ? CGBitmapContextCreateImage(from) : NULL;
    if (headroom != 0) {
        CGImageRef plain = image;
        image = CGImageCreateCopyWithContentHeadroom(headroom, plain);
        CGImageRelease(plain);
    }
    if (to == NULL || image == NULL) {
        printf("FAIL: no bitmap or image\n");
        failures++;
    } else {
        bool result = drawToneMapped(image, CGRectMake(0, 0, 1, 1), method, NULL, to);
        if (result != drawn || target[3] != (drawn ? 255 : 0) || (drawn && target[0] < 200)) {
            printf("FAIL: method %u returned %d, pixel %u %u\n", method, result, target[0], target[3]);
            failures++;
        }
    }
    CGImageRelease(image);
    CGContextRelease(from);
    CGContextRelease(to);
    CGColorSpaceRelease(space);
    CGColorSpaceRelease(rgb);
}

int main(void) {
    check(kCGColorSpaceSRGB, 0, 0, true);
    check(kCGColorSpaceSRGB, 0, 2, true);
    check(kCGColorSpaceITUR_2100_PQ, 0, 0, false);
    check(kCGColorSpaceITUR_2100_HLG, 0, 5, false);
    check(kCGColorSpaceExtendedSRGB, 0, 0, true);
    check(kCGColorSpaceExtendedSRGB, 0, 2, false);
    check(kCGColorSpaceExtendedSRGB, 1, 2, true);
    check(kCGColorSpaceExtendedSRGB, 0, 5, true);
    if (failures == 0) printf("PASS: tone-mapped image drawing\n");
    return failures ? 1 : 0;
}
