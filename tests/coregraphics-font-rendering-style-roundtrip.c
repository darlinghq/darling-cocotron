/* Copyright (C) 2026 Lubos Dolezel */
/* The private CGContextGet/SetFontRenderingStyle and CGContextGet/SetFontSmoothingBackgroundColor, as observed on
 * macOS (probe X80): a new context reads style 0x3f and no background color; a set of an even style reads 0x30 and of
 * an odd style 0x30|style; the color reads back as the same object, NULL after a NULL set; a NULL context reads 0 and
 * NULL. */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    uint32_t (*getStyle)(CGContextRef) = (uint32_t (*)(CGContextRef)) dlsym(RTLD_DEFAULT, "CGContextGetFontRenderingStyle");
    void (*setStyle)(CGContextRef, uint32_t) = (void (*)(CGContextRef, uint32_t)) dlsym(RTLD_DEFAULT, "CGContextSetFontRenderingStyle");
    CGColorRef (*getBackground)(CGContextRef) = (CGColorRef (*)(CGContextRef)) dlsym(RTLD_DEFAULT, "CGContextGetFontSmoothingBackgroundColor");
    void (*setBackground)(CGContextRef, CGColorRef) = (void (*)(CGContextRef, CGColorRef)) dlsym(RTLD_DEFAULT, "CGContextSetFontSmoothingBackgroundColor");
    if (!getStyle || !setStyle || !getBackground || !setBackground) {
        printf("FAILED cgak-cg-font-rendering-style: the four functions are not all exported\n");
        return 1;
    }

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 4, 4, 8, 16, space, kCGImageAlphaPremultipliedLast);
    CHECK(context != NULL);

    CHECK(getStyle(context) == 0x3f);
    CHECK(getBackground(context) == NULL);

    static const uint32_t expected[] = { 0x30, 0x31, 0x30, 0x33, 0x30, 0x35 };
    for (uint32_t style = 0; style < 6; style++) {
        setStyle(context, style);
        CHECK(getStyle(context) == expected[style]);
    }

    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
    setBackground(context, red);
    CHECK(getBackground(context) == red);
    setBackground(context, NULL);
    CHECK(getBackground(context) == NULL);

    CGColorRelease(red);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    CHECK(getStyle(NULL) == 0);
    CHECK(getBackground(NULL) == NULL);
    printf(failures ? "FAILED cgak-cg-font-rendering-style\n" : "PASS cgak-cg-font-rendering-style\n");
    return failures != 0;
}
