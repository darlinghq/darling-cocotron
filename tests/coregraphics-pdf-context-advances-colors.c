// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// Regression test for O2PDFContext: Indexed/Lab color conversion and glyph advances.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures = 0;

#define CHECK(cond, msg) do { \
    if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, (msg)); failures++; } \
} while (0)

static int bytesContain(const unsigned char *haystack, size_t haystackLen, const char *needle) {
    size_t needleLen = strlen(needle), i;
    if (needleLen == 0) return 1;
    if (haystack == NULL || haystackLen < needleLen) return 0;
    for (i = 0; i <= haystackLen - needleLen; i++)
        if (memcmp(haystack + i, needle, needleLen) == 0) return 1;
    return 0;
}

static void testIndexedAndLabColors(void) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(data);
    CGRect mediaBox = CGRectMake(0, 0, 200, 200);
    CGContextRef ctx = CGPDFContextCreate(consumer, &mediaBox, NULL);
    CHECK(ctx != NULL, "CGPDFContextCreate returned NULL");
    if (ctx != NULL) {
        CGColorSpaceRef baseRGB = CGColorSpaceCreateDeviceRGB();
        unsigned char table[6] = {255, 0, 128, 0, 255, 64};
        CGColorSpaceRef indexed = CGColorSpaceCreateIndexed(baseRGB, 1, table);
        CGFloat fillComp[2] = {0.0, 1.0}, strokeComp[2] = {1.0, 1.0};
        CGColorRef fillColor = CGColorCreate(indexed, fillComp);
        CGColorRef strokeColor = CGColorCreate(indexed, strokeComp);
        CGPDFContextBeginPage(ctx, NULL);
        CGContextSetFillColorWithColor(ctx, fillColor);
        CGContextSetStrokeColorWithColor(ctx, strokeColor);
        CGContextAddRect(ctx, CGRectMake(10, 10, 50, 50));
        CGContextDrawPath(ctx, kCGPathFillStroke);

        CGFloat whitePoint[3] = {0.9505, 1.0, 1.0890}, labComp[4] = {50.0, 20.0, -30.0, 1.0};
        CGColorSpaceRef lab = CGColorSpaceCreateLab(whitePoint, NULL, NULL);
        CHECK(lab != NULL, "CGColorSpaceCreateLab returned NULL");
        if (lab != NULL) {
            CGColorRef labColor = CGColorCreate(lab, labComp);
            CHECK(labColor != NULL, "CGColorCreate(lab) returned NULL");
            if (labColor != NULL) {
                CGContextSetFillColorWithColor(ctx, labColor);
                CGContextSetStrokeColorWithColor(ctx, labColor);
                CGContextFillRect(ctx, CGRectMake(70, 10, 20, 20));
                CGColorRelease(labColor);
            }
            CGColorSpaceRelease(lab);
        }
        CGPDFContextEndPage(ctx); CGPDFContextClose(ctx); CGContextRelease(ctx);
        CGColorRelease(fillColor); CGColorRelease(strokeColor);
        CGColorSpaceRelease(indexed); CGColorSpaceRelease(baseRGB);
    }
    CGDataConsumerRelease(consumer);

    const unsigned char *bytes = CFDataGetBytePtr(data);
    size_t len = (size_t)CFDataGetLength(data);
    CHECK(len > 0 && bytesContain(bytes, len, "%PDF-"), "valid PDF header");
    CHECK(bytesContain(bytes, len, " rg ") && bytesContain(bytes, len, " RG "), "RGB operators emitted");
    CHECK(bytesContain(bytes, len, "1.000000 0.000000 "), "indexed fill converted to RGB");
    CHECK(bytesContain(bytes, len, "0.000000 1.000000 "), "indexed stroke converted to RGB");
    CHECK(bytesContain(bytes, len, "0 0 0 rg ") && bytesContain(bytes, len, "0 0 0 RG "), "Lab fallback RGB emitted");
    CFRelease(data);
}

static CGFontRef pickTestFont(void) {
    CFStringRef names[3] = {CFSTR("Helvetica"), CFSTR("Arial"), CFSTR("Courier")};
    int i;
    for (i = 0; i < 3; i++) {
        CGFontRef font = CGFontCreateWithFontName(names[i]);
        if (font != NULL) return font;
    }
    return NULL;
}

static CFMutableDataRef renderGlyphs(CGFontRef font, const CGGlyph *glyphs,
                                     const CGSize *advances, size_t count, CGPoint *outPos) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(data);
    CGRect mediaBox = CGRectMake(0, 0, 200, 200);
    CGContextRef ctx = CGPDFContextCreate(consumer, &mediaBox, NULL);
    CHECK(ctx != NULL, "CGPDFContextCreate returned NULL");
    if (ctx != NULL) {
        CGPDFContextBeginPage(ctx, NULL);
        CGContextSetFont(ctx, font);
        CGContextSetFontSize(ctx, 12.0);
        CGContextSetTextPosition(ctx, 10.0, 20.0);
        if (advances != NULL) {
            CGContextShowGlyphsWithAdvances(ctx, NULL, advances, 1);
            CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 0);
            CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, count);
        } else {
            CGContextShowGlyphs(ctx, glyphs, count);
        }
        if (outPos != NULL) *outPos = CGContextGetTextPosition(ctx);
        CGPDFContextEndPage(ctx); CGPDFContextClose(ctx); CGContextRelease(ctx);
    }
    CGDataConsumerRelease(consumer);
    return data;
}

static void testGlyphAdvances(void) {
    CGFontRef font = pickTestFont();
    CHECK(font != NULL, "pickTestFont found a font");
    if (font == NULL) return;

    CGGlyph glyphs[3] = {
        CGFontGetGlyphWithGlyphName(font, CFSTR("A")),
        CGFontGetGlyphWithGlyphName(font, CFSTR("B")),
        CGFontGetGlyphWithGlyphName(font, CFSTR("C")),
    };
    if (glyphs[0] == 0 || glyphs[1] == 0 || glyphs[2] == 0) {
        glyphs[0] = 36; glyphs[1] = 37; glyphs[2] = 38;
    }
    CGSize advances[3] = {{17.5, 3.25}, {-4.5, -1.5}, {12.0, 0.0}};
    CGPoint endPos = CGPointZero;
    CFMutableDataRef dataAdv = renderGlyphs(font, glyphs, advances, 3, &endPos);
    CFMutableDataRef dataPlain = renderGlyphs(font, glyphs, NULL, 3, NULL);

    CHECK(fabs(endPos.x - 35.0) < 0.01, "text position x advanced by sum");
    CHECK(fabs(endPos.y - 21.75) < 0.01, "text position y advanced by sum");

    const unsigned char *advBytes = CFDataGetBytePtr(dataAdv);
    const unsigned char *plainBytes = CFDataGetBytePtr(dataPlain);
    size_t advLen = (size_t)CFDataGetLength(dataAdv), plainLen = (size_t)CFDataGetLength(dataPlain);
    CHECK(bytesContain(advBytes, advLen, "17.500000 3.250000 Td"), "positive horizontal+vertical Td");
    CHECK(bytesContain(advBytes, advLen, "-4.500000 -1.500000 Td"), "negative horizontal+vertical Td");
    CHECK(!bytesContain(plainBytes, plainLen, " Td "), "advances == NULL omits Td");
    CHECK(advLen != plainLen || memcmp(advBytes, plainBytes, advLen) != 0, "advances differs from plain");
    CFRelease(dataAdv); CFRelease(dataPlain); CGFontRelease(font);
}

int main(void) {
    testIndexedAndLabColors();
    testGlyphAdvances();
    if (failures == 0) printf("PASS\n");
    return failures != 0;
}
