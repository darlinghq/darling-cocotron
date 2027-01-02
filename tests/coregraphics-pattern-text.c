// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// Text filled with colored and uncolored CGPattern paints samples the pattern
// per device pixel rather than collapsing to a single solid color.
#include <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

enum { W = 160, H = 80 };
static unsigned char pixels[W * H * 4];
static unsigned char pixelsAlt[W * H * 4];
static CGColorSpaceRef rgb;
static int failures;

static CGContextRef beginContext(unsigned char *buf, unsigned char fillByte) {
    memset(buf, fillByte, W * H * 4);
    return CGBitmapContextCreate(buf, W, H, 8, W * 4, rgb,
                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
}

static void drawCheckerColored(void *info, CGContextRef c) {
    (void) info;
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    CGContextSetRGBFillColor(c, 0, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(1, 0, 1, 1));
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, CGRectMake(0, 1, 1, 1));
    CGContextSetRGBFillColor(c, 1, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(1, 1, 1, 1));
}

static void drawCheckerStencil(void *info, CGContextRef c) {
    (void) info;
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    CGContextFillRect(c, CGRectMake(1, 1, 1, 1));
}

static void drawStripesColored(void *info, CGContextRef c) {
    (void) info;
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 2));
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, CGRectMake(1, 0, 1, 2));
}

static void drawSampleText(CGContextRef c, CGFontRef font) {
    CGGlyph glyphs[3];
    CGPoint positions[3];
    CGGlyph g = CGFontGetGlyphWithGlyphName(font, CFSTR("M"));
    if (g == 0)
        g = CGFontGetGlyphWithGlyphName(font, CFSTR("H"));
    glyphs[0] = g;
    glyphs[1] = g;
    glyphs[2] = g;
    positions[0] = CGPointMake(10, 16);
    positions[1] = CGPointMake(55, 16);
    positions[2] = CGPointMake(100, 16);
    CGContextSetFont(c, font);
    CGContextSetFontSize(c, 52);
    CGContextShowGlyphsAtPositions(c, glyphs, positions, 3);
}

static void testColoredPatternText(CGFontRef font, bool antialias, CGFloat ctxAlpha,
                                   const char *label) {
    CGContextRef c = beginContext(pixels, 0);
    CGContextSetShouldAntialias(c, antialias);
    CGContextSetShouldSmoothFonts(c, false);
    CGContextSetAlpha(c, ctxAlpha);

    CGPatternCallbacks cb = { 0, drawCheckerColored, NULL };
    CGPatternRef pat = CGPatternCreate(NULL, CGRectMake(0, 0, 2, 2),
                                       CGAffineTransformIdentity, 2, 2,
                                       kCGPatternTilingConstantSpacing, true, &cb);
    CGColorSpaceRef patSpace = CGColorSpaceCreatePattern(NULL);
    CGFloat patAlpha = 1.0;
    CGContextSetFillColorSpace(c, patSpace);
    CGContextSetFillPattern(c, pat, &patAlpha);
    drawSampleText(c, font);

    CGPatternRelease(pat);
    CGColorSpaceRelease(patSpace);
    CGContextRelease(c);

    int redCount = 0, greenCount = 0, blueCount = 0, yellowCount = 0, blackCount = 0;
    int maxAlpha = 0;
    int hi = (int) (ctxAlpha * 200);
    int lo = 30;
    for (int i = 0; i < W * H; i++) {
        const unsigned char *p = pixels + i * 4;
        if (p[3] > maxAlpha)
            maxAlpha = p[3];
        if (p[3] < hi)
            continue;
        if (p[0] >= hi && p[1] <= lo && p[2] <= lo)
            redCount++;
        else if (p[1] >= hi && p[0] <= lo && p[2] <= lo)
            greenCount++;
        else if (p[2] >= hi && p[0] <= lo && p[1] <= lo)
            blueCount++;
        else if (p[0] >= hi && p[1] >= hi && p[2] <= lo)
            yellowCount++;
        else if (p[0] == 0 && p[1] == 0 && p[2] == 0)
            blackCount++;
    }

    int expectedMaxAlpha = (int) (ctxAlpha * 255 + 0.5);
    if (redCount == 0 || greenCount == 0 || blueCount == 0 || yellowCount == 0 ||
        blackCount != 0 || maxAlpha > expectedMaxAlpha + 4) {
        printf("FAIL %s: R=%d G=%d B=%d Y=%d K=%d maxA=%d (expected <=%d)\n",
               label, redCount, greenCount, blueCount, yellowCount, blackCount,
               maxAlpha, expectedMaxAlpha + 4);
        failures++;
    }
}

static int isGreenPixel(const unsigned char *p) {
    return p[0] < 30 && p[1] > 200 && p[2] < 30 && p[3] > 200;
}

static int isWhitePixel(const unsigned char *p) {
    // O2Context_builtin_FT coverage blending may round 255 to 254.
    return p[0] >= 250 && p[1] >= 250 && p[2] >= 250 && p[3] >= 250;
}

static int countStencilCheckerHoles(const unsigned char *buf) {
    int holes = 0;
    for (int y = 0; y < H - 1; y++) {
        for (int x = 0; x < W - 2; x++) {
            const unsigned char *p00 = buf + (y * W + x) * 4;
            const unsigned char *p10 = buf + (y * W + x + 1) * 4;
            const unsigned char *p20 = buf + (y * W + x + 2) * 4;
            const unsigned char *p01 = buf + ((y + 1) * W + x) * 4;
            const unsigned char *p11 = buf + ((y + 1) * W + x + 1) * 4;
            if (isGreenPixel(p00) && isWhitePixel(p10) && isGreenPixel(p20) &&
                isWhitePixel(p01) && isGreenPixel(p11)) {
                holes++;
            }
        }
    }
    return holes;
}

static void testUncoloredPatternText(CGFontRef font) {
    // Reference: solid green fill must have no interior 2x2 checkerboard holes.
    CGContextRef solidCtx = beginContext(pixelsAlt, 0xFF);
    CGContextSetShouldAntialias(solidCtx, false);
    CGContextSetShouldSmoothFonts(solidCtx, false);
    CGContextSetRGBFillColor(solidCtx, 0, 1, 0, 1);
    drawSampleText(solidCtx, font);
    CGContextRelease(solidCtx);

    CGContextRef c = beginContext(pixels, 0xFF);
    CGContextSetShouldAntialias(c, false);
    CGContextSetShouldSmoothFonts(c, false);

    CGPatternCallbacks cb = { 0, drawCheckerStencil, NULL };
    CGPatternRef pat = CGPatternCreate(NULL, CGRectMake(0, 0, 2, 2),
                                       CGAffineTransformIdentity, 2, 2,
                                       kCGPatternTilingConstantSpacing, false, &cb);
    CGColorSpaceRef patSpace = CGColorSpaceCreatePattern(rgb);
    CGFloat green[4] = { 0, 1, 0, 1 };
    CGContextSetFillColorSpace(c, patSpace);
    CGContextSetFillPattern(c, pat, green);
    drawSampleText(c, font);

    CGPatternRelease(pat);
    CGColorSpaceRelease(patSpace);
    CGContextRelease(c);

    int solidGreenCount = 0;
    int stencilGreenCount = 0;
    for (int i = 0; i < W * H; i++) {
        if (isGreenPixel(pixelsAlt + i * 4))
            solidGreenCount++;
        if (isGreenPixel(pixels + i * 4))
            stencilGreenCount++;
    }
    int solidHoles = countStencilCheckerHoles(pixelsAlt);
    int stencilHoles = countStencilCheckerHoles(pixels);

    if (solidGreenCount < 40 || solidHoles != 0 ||
        stencilGreenCount < 20 || stencilGreenCount >= (solidGreenCount * 3) / 4 ||
        stencilHoles < 20) {
        printf("FAIL uncolored stencil text: solidGreen=%d solidHoles=%d stencilGreen=%d stencilHoles=%d\n",
               solidGreenCount, solidHoles, stencilGreenCount, stencilHoles);
        failures++;
    }
}

static void testPatternPhaseText(CGFontRef font) {
    CGPatternCallbacks cb = { 0, drawStripesColored, NULL };
    CGPatternRef pat = CGPatternCreate(NULL, CGRectMake(0, 0, 2, 2),
                                       CGAffineTransformIdentity, 2, 2,
                                       kCGPatternTilingConstantSpacing, true, &cb);
    CGColorSpaceRef patSpace = CGColorSpaceCreatePattern(NULL);
    CGFloat alpha = 1.0;

    CGContextRef c0 = beginContext(pixels, 0);
    CGContextSetShouldAntialias(c0, false);
    CGContextSetShouldSmoothFonts(c0, false);
    CGContextSetPatternPhase(c0, CGSizeMake(0, 0));
    CGContextSetFillColorSpace(c0, patSpace);
    CGContextSetFillPattern(c0, pat, &alpha);
    drawSampleText(c0, font);
    CGContextRelease(c0);

    CGContextRef c1 = beginContext(pixelsAlt, 0);
    CGContextSetShouldAntialias(c1, false);
    CGContextSetShouldSmoothFonts(c1, false);
    CGContextSetPatternPhase(c1, CGSizeMake(1, 0));
    CGContextSetFillColorSpace(c1, patSpace);
    CGContextSetFillPattern(c1, pat, &alpha);
    drawSampleText(c1, font);
    CGContextRelease(c1);

    CGPatternRelease(pat);
    CGColorSpaceRelease(patSpace);

    int swapped = 0;
    for (int i = 0; i < W * H; i++) {
        const unsigned char *p0 = pixels + i * 4;
        const unsigned char *p1 = pixelsAlt + i * 4;
        if (p0[3] >= 250 && p1[3] >= 250 &&
            ((p0[0] > 200 && p1[2] > 200) || (p0[2] > 200 && p1[0] > 200)))
            swapped++;
    }
    if (swapped < 20) {
        printf("FAIL pattern phase text: swapped=%d\n", swapped);
        failures++;
    }
}

int main(void) {
    rgb = CGColorSpaceCreateDeviceRGB();
    CGFontRef font = CGFontCreateWithFontName(CFSTR("Helvetica"));
    if (font == NULL) {
        printf("FAIL: Helvetica font not available\n");
        CGColorSpaceRelease(rgb);
        return 1;
    }

    testColoredPatternText(font, true, 1.0, "colored antialiased");
    testColoredPatternText(font, false, 1.0, "colored non-antialiased");
    testColoredPatternText(font, true, 0.5, "colored alpha 0.5");
    testUncoloredPatternText(font);
    testPatternPhaseText(font);

    CGFontRelease(font);
    CGColorSpaceRelease(rgb);
    printf("%s (%d failures)\n", failures ? "FAILED" : "PASS", failures);
    return failures ? 1 : 0;
}
