// Copyright (C) 2026 Lubos Dolezel
//
// Text drawn into an RGB bitmap with font smoothing turned on is grey: no coloured fringes beside the glyphs. Observed on
// macOS 10.14.4 and 26.7.3 (black-box): for black on white and white on black, red, green and blue of every pixel are
// equal, with smoothing on or off.
// Build: clang -framework CoreText -framework CoreGraphics -framework CoreFoundation coretext-font-smoothing-grey.c
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>

enum { W = 96, H = 32 };

static int failures;

static void draw(bool white, CGFloat offset, const char *what) {
    static uint8_t pixels[W * H * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, space,
            kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGContextSetRGBFillColor(context, !white, !white, !white, 1);
    CGContextFillRect(context, CGRectMake(0, 0, W, H));
    CGContextSetRGBFillColor(context, white, white, white, 1);
    CGContextSetAllowsFontSmoothing(context, true);
    CGContextSetShouldSmoothFonts(context, true);
    CGContextSetShouldSubpixelPositionFonts(context, true);

    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 13, NULL);
    const UniChar characters[6] = { 'H', 'm', 'o', 'W', 'l', 'e' };
    CGGlyph glyphs[6];
    CGPoint positions[6];
    CTFontGetGlyphsForCharacters(font, characters, glyphs, 6);
    for (int i = 0; i < 6; i++)
        positions[i] = CGPointMake(4 + 14 * i + offset, 10);
    CTFontDrawGlyphs(font, glyphs, positions, 6, context);

    int most = 0, ink = 0;
    for (int i = 0; i < W * H; i++) {
        int b = pixels[4 * i], g = pixels[4 * i + 1], r = pixels[4 * i + 2];
        if (abs(r - g) > most)
            most = abs(r - g);
        if (abs(b - g) > most)
            most = abs(b - g);
        ink += abs(g - (white ? 0 : 255)) > 128;
    }
    bool right = most == 0 && ink > 20;
    printf("%s %s (channel difference %d, %d inked pixels)\n", right ? "PASS" : "FAIL", what, most, ink);
    failures += !right;

    CFRelease(font);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
}

int main(void) {
    draw(false, 0, "black on white is grey");
    draw(false, 1.0 / 3, "black on white at a third of a pixel is grey");
    draw(true, 0, "white on black is grey");
    draw(true, 1.0 / 3, "white on black at a third of a pixel is grey");
    return failures != 0;
}
