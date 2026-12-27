// CFLAGS: -framework Foundation -framework CoreGraphics -framework CoreText
// Glyphs that a colour font holds as bitmaps are drawn in their own colours. The font below was made for this test: "A"
// (glyph 1) is an outline; "B" and U+1F600 (glyph 2) are a square picture, red and green over blue and yellow, whose
// lower fifth lies below the baseline. It has one of 40 pixels per em and one of 20, in which every other pixel is
// white. The expected values are those of macOS 26.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

// In no public header.
extern CFBitVectorRef CTFontCopyColorGlyphCoverage(CTFontRef font);

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    printf("FAIL line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

static NSString *const fontData =
    @"AAEAAAALAIAAAwAwT1MvMlrpTLoAAAC8AAAAYGNtYXAAHu1sAAABHAAAAFxnbHlmA74IcAAAAXgAAAAkaGVhZGL/Qz0AAAGcAAAANmhoZWEHCg"
    @"MkAAAB1AAAACRobXR4C7gAZAAAAfgAAAAMbG9jYQASABIAAAIEAAAACG1heHAABQAFAAACDAAAACBuYW1lEskpXAAAAiwAAAECcG9zdP+fADIA"
    @"AAMwAAAAIHNiaXjZf+P+AAADUAAAASQABAPoAZAABQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAARE"
    @"FSTABAAEH//wMg/zgAAAMgAMgAAAABAAAAAAH0ArwAAAAgAAEAAAACAAMAAQAAABQAAwAKAAAANAAEACAAAAAEAAQAAQAAAEL//wAAAEH////A"
    @"AAEAAAAAAAwAAAAAACgAAAAAAAAAAgAAAEEAAABCAAAAAQAB9gAAAfYAAAAAAgABAGQAAAOEArwAAwAAAQEBAQBkAAADIAAAAAACvAAA/UQAAA"
    @"ABAAAAAQAAsSf8f18PPPUAAwPoAAAAAAAAAAAAAAAAAAAAAAAA/zgD6AMgAAAACAACAAAAAAAAAAEAAAMg/zgAAAPoAAAAAAPoAAEAAAAAAAAA"
    @"AAAAAAAAAAADA+gAAAPoAGQD6AAAAAAAAAASABIAAQAAAAMABAABAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAYATgADAAEECQABACQAAAADAA"
    @"EECQACAA4AJAADAAEECQADACgAMgADAAEECQAEACQAWgADAAEECQAFABYAfgADAAEECQAGACAAlABEAGEAcgBsAGkAbgBnACAAQwBvAGwAbwBy"
    @"ACAAVABlAHMAdABSAGUAZwB1AGwAYQByAEQAYQByAGwAaQBuAGcAIABDAG8AbABvAHIAIABUAGUAcwB0ACAAMQBEAGEAcgBsAGkAbgBnACAAQw"
    @"BvAGwAbwByACAAVABlAHMAdABWAGUAcgBzAGkAbwBuACAAMQAuADAARABhAHIAbABpAG4AZwBDAG8AbABvAHIAVABlAHMAdAAAAAMAAAAAAAD/"
    @"nAAyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQABAAAAAgAAABAAAACYABQASAAAABQAAAAUAAAAFAAAAIUAAP/8cG5nIIlQTkcNChoKAAAADUlIRF"
    @"IAAAAUAAAAFAgCAAAAAuuKWgAAADBJREFUeNpj+M/A8B8IcJAM//GTuHUS1M8wavPIsBmvRpjpOEgGQhbj0z9q88iwGQDiO07cvYg1TwAAAABJ"
    @"RU5ErkJgggAAAAAoAEgAAAAUAAAAFAAAABQAAACLAAD/+HBuZyCJUE5HDQoaCgAAAA1JSERSAAAAKAAAACgIAgAAAAOcLzoAAAA2SURBVHja7c"
    @"3BCQAwDAMx77+0u0P6KCWC+x5Kk3Hpo8BgMBgMBoM/g2/uNuPAYDAYDAaDF8EH9z3Imu1FwHAAAAAASUVORK5CYIIA";

enum { SIZE = 100, RED = 0xFF0000FF, GREEN = 0x00FF00FF, BLUE = 0x0000FFFF, YELLOW = 0xFFFF00FF };
// The averages of the small picture.
enum { PINK = 0xFF8080FF, MINT = 0x80FF80FF, SKY = 0x8080FFFF, CREAM = 0xFFFF80FF };
static uint8_t pixels[SIZE * SIZE * 4];

static CGContextRef createContext(void) {
    memset(pixels, 0, sizeof(pixels));
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels, SIZE, SIZE, 8, SIZE * 4, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    return context;
}

// The pixel at a point from the lower left corner, as 0xRRGGBBAA.
static uint32_t pixel(int x, int y) {
    const uint8_t *p = pixels + ((SIZE - 1 - y) * SIZE + x) * 4;
    return (uint32_t) p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3];
}

static BOOL near(uint32_t a, uint32_t b) {
    for (int shift = 0; shift < 32; shift += 8)
        if (abs((int) (a >> shift & 255) - (int) (b >> shift & 255)) > 3)
            return NO;
    return YES;
}

// The colours in the middle of the quarters of a square with its lower left corner at x, y.
static BOOL square(int x, int y, int size, uint32_t topLeft, uint32_t topRight, uint32_t bottomLeft, uint32_t bottomRight) {
    int a = size / 4, b = size - 1 - size / 4;
    uint32_t found[4] = { pixel(x + a, y + b), pixel(x + b, y + b), pixel(x + a, y + a), pixel(x + b, y + a) };
    if (near(found[0], topLeft) && near(found[1], topRight) && near(found[2], bottomLeft) && near(found[3], bottomRight))
        return YES;
    printf("  square at %d,%d size %d: %08x %08x %08x %08x\n", x, y, size, found[0], found[1], found[2], found[3]);
    return NO;
}

static void draw(CTFontRef font, CGContextRef context, CGGlyph glyph, CGFloat x, CGFloat y) {
    CGPoint position = CGPointMake(x, y);
    CTFontDrawGlyphs(font, &glyph, &position, 1, context);
}

// "A" has its outline, also after the picture of the other glyph was used.
static void testOutline(CTFontRef font) {
    CGGlyph glyph = 1;
    CGRect bounds = CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationHorizontal, &glyph, NULL, 1);
    CHECK(CGRectEqualToRect(CGRectIntegral(bounds), CGRectMake(4, 0, 32, 28)));
    CGPathRef path = CTFontCreatePathForGlyph(font, glyph, NULL);
    CHECK(path != NULL);
    CGPathRelease(path);
}

static void testFont(CTFontRef font, CTFontRef plain) {
    CHECK(CTFontGetSymbolicTraits(font) & kCTFontTraitColorGlyphs);
    CHECK(!(CTFontGetSymbolicTraits(plain) & kCTFontTraitColorGlyphs));

    CFBitVectorRef coverage = CTFontCopyColorGlyphCoverage(font);
    CHECK(coverage != NULL);
    if (coverage != NULL) {
        CHECK(CFBitVectorGetBitAtIndex(coverage, 1) == 0);
        CHECK(CFBitVectorGetBitAtIndex(coverage, 2) == 1);
        CFRelease(coverage);
    }
    CHECK(CTFontCopyColorGlyphCoverage(plain) == NULL);

    CGGlyph glyph = 2;
    CGSize advance;
    CGRect bounds = CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationHorizontal, &glyph, NULL, 1);
    CTFontGetAdvancesForGlyphs(font, kCTFontOrientationHorizontal, &glyph, &advance, 1);
    // The bounds are those of the outline, which is empty, not those of the picture.
    CHECK(CGRectIsEmpty(bounds));
    CHECK(fabs(advance.width - 40) < 0.01);
}

static void testDrawing(CTFontRef font) {
    CGContextRef context = createContext();
    draw(font, context, 2, 10, 20);
    CHECK(square(10, 12, 40, RED, GREEN, BLUE, YELLOW));
    CHECK(pixel(8, 30) == 0 && pixel(52, 30) == 0 && pixel(30, 10) == 0 && pixel(30, 54) == 0);
    CGContextRelease(context);

    // The colour and alpha of the fill do not matter, unless it is fully transparent.
    context = createContext();
    CGContextSetRGBFillColor(context, 1, 0, 1, 0.5);
    draw(font, context, 2, 10, 20);
    CHECK(square(10, 12, 40, RED, GREEN, BLUE, YELLOW));
    CGContextRelease(context);
    context = createContext();
    CGContextSetRGBFillColor(context, 0, 0, 0, 0);
    draw(font, context, 2, 10, 20);
    CHECK(square(10, 12, 40, 0, 0, 0, 0));
    CGContextRelease(context);

    context = createContext();
    CGContextSetAlpha(context, 0.5);
    draw(font, context, 2, 10, 20);
    CHECK(square(10, 12, 40, 0x80000080, 0x00800080, 0x00008080, 0x80800080));
    CGContextRelease(context);

    CGTextDrawingMode modes[] = { kCGTextStroke, kCGTextFillStroke, kCGTextInvisible, kCGTextClip };
    for (int i = 0; i < 4; i++) {
        context = createContext();
        CGContextSetTextDrawingMode(context, modes[i]);
        draw(font, context, 2, 10, 20);
        CHECK(square(10, 12, 40, RED, GREEN, BLUE, YELLOW));
        CGContextRelease(context);
    }

    context = createContext();
    CGContextSetBlendMode(context, kCGBlendModeSourceIn);
    draw(font, context, 2, 10, 20);
    CHECK(square(10, 12, 40, 0, 0, 0, 0));
    CGContextRelease(context);

    context = createContext();
    CGColorRef black = CGColorCreateGenericRGB(0, 0, 0, 1);
    CGContextSetShadowWithColor(context, CGSizeMake(45, 45), 0, black);
    draw(font, context, 2, 5, 13);
    CGColorRelease(black);
    CHECK(square(5, 5, 40, RED, GREEN, BLUE, YELLOW));
    CHECK(square(50, 50, 40, 0x000000FF, 0x000000FF, 0x000000FF, 0x000000FF));
    CGContextRelease(context);

    // Larger than the largest picture, smaller than half the smallest, and upside down.
    context = createContext();
    CGContextScaleCTM(context, 2, 2);
    draw(font, context, 2, 5, 10);
    CHECK(square(10, 4, 80, RED, GREEN, BLUE, YELLOW));
    CGContextRelease(context);
    context = createContext();
    CGContextScaleCTM(context, 0.2, 0.2);
    draw(font, context, 2, 50, 90);
    CHECK(square(10, 16, 8, PINK, MINT, SKY, CREAM));
    CGContextRelease(context);
    context = createContext();
    CGContextTranslateCTM(context, 0, SIZE);
    CGContextScaleCTM(context, 1, -1);
    draw(font, context, 2, 10, 48);
    CHECK(square(10, 20, 40, BLUE, YELLOW, RED, GREEN));
    CGContextRelease(context);

    // CGContextShowGlyphs advances by the widths of the font. macOS draws no picture there, only through CoreText;
    // Darling draws it in both, so what is drawn is not checked.
    context = createContext();
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    CGContextSetFont(context, graphicsFont);
    CGContextSetFontSize(context, 40);
    CGContextSetTextPosition(context, 5, 20);
    CGGlyph pair[] = { 2, 2 };
    CGContextShowGlyphs(context, pair, 2);
    CHECK(fabs(CGContextGetTextPosition(context).x - 85) < 0.01);
    CGFontRelease(graphicsFont);
    CGContextRelease(context);

    // Several glyphs in one call, and drawing that follows.
    context = createContext();
    CGGlyph glyphs[] = { 2, 2 };
    CGPoint positions[] = { { 0, 8 }, { 50, 58 } };
    CTFontDrawGlyphs(font, glyphs, positions, 2, context);
    CHECK(square(0, 0, 40, RED, GREEN, BLUE, YELLOW));
    CHECK(square(50, 50, 40, RED, GREEN, BLUE, YELLOW));
    CGContextFillRect(context, CGRectMake(60, 0, 20, 20));
    CHECK(pixel(70, 10) == 0x000000FF);
    CGContextRelease(context);
}

// The emoji font of the system, when it has one.
static void testInstalledFont(CFStringRef name) {
    CTFontRef font = CTFontCreateWithName(name, 40, NULL);
    CFStringRef found = font != NULL ? CTFontCopyFamilyName(font) : NULL;
    if (found == NULL || !CFEqual(found, name)) {
        printf("skipped: %s is not installed\n", [(NSString *) name UTF8String]);
    } else {
        UniChar text[2] = { 0xD83D, 0xDE00 };
        CGGlyph glyphs[2] = { 0, 0 };
        CGSize advance = CGSizeZero;
        CHECK(CTFontGetGlyphsForCharacters(font, text, glyphs, 2));
        CTFontGetAdvancesForGlyphs(font, kCTFontOrientationHorizontal, glyphs, &advance, 1);
        CGRect bounds = CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationHorizontal, glyphs, NULL, 1);
        printf("%s: advance %g ascent %g descent %g bounds %g %g %g %g\n", [(NSString *) name UTF8String], advance.width,
               CTFontGetAscent(font), CTFontGetDescent(font), bounds.origin.x, bounds.origin.y, bounds.size.width,
               bounds.size.height);
        CTFontDescriptorRef request = CTFontDescriptorCreateWithNameAndSize(name, 40);
        CTFontDescriptorRef face = CTFontDescriptorCreateMatchingFontDescriptor(request, NULL);
        CFDictionaryRef traits = face != NULL ? CTFontDescriptorCopyAttribute(face, kCTFontTraitsAttribute) : NULL;
        NSNumber *symbolic = [(NSDictionary *) traits objectForKey: (id) kCTFontSymbolicTrait];
        CHECK([symbolic unsignedIntValue] & kCTFontTraitColorGlyphs);
        if (traits != NULL)
            CFRelease(traits);
        if (face != NULL)
            CFRelease(face);
        CFRelease(request);
        CHECK(advance.width >= 40 && advance.width <= 52);
        CHECK(CTFontGetAscent(font) >= 30 && CTFontGetDescent(font) > 0);
        CHECK(bounds.size.width >= 36 && bounds.size.width <= 52 && bounds.origin.y < 0);

        CGContextRef context = createContext();
        draw(font, context, glyphs[0], 10, 20);
        // A yellow face, with a highlight: neither the black of the fill nor empty.
        uint32_t forehead = pixel((int) (10 + advance.width / 2), 48);
        printf("  forehead %08x\n", forehead);
        CHECK((forehead >> 24) > 200 && (forehead >> 16 & 255) > 120 && (forehead >> 8 & 255) + 20 < (forehead >> 16 & 255) && (forehead & 255) > 250);
        CGContextRelease(context);
    }
    if (found != NULL)
        CFRelease(found);
    if (font != NULL)
        CFRelease(font);
}

int main(void) {
    @autoreleasepool {
        NSData *data = [[[NSData alloc] initWithBase64EncodedString: fontData options: 0] autorelease];
        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) data);
        CGFontRef graphicsFont = CGFontCreateWithDataProvider(provider);
        CHECK(graphicsFont != NULL);
        if (graphicsFont != NULL) {
            CTFontRef font = CTFontCreateWithGraphicsFont(graphicsFont, 40, NULL, NULL);
            CTFontRef plain = CTFontCreateWithName(CFSTR("Helvetica"), 40, NULL);
            testOutline(font);
            testFont(font, plain);
            testOutline(font);
            testDrawing(font);
            testOutline(font);
            CFRelease(font);
            CFRelease(plain);
            CGFontRelease(graphicsFont);
        }
        CGDataProviderRelease(provider);
        testInstalledFont(CFSTR("Apple Color Emoji"));
        testInstalledFont(CFSTR("Noto Color Emoji"));
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
