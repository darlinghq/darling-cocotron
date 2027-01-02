// CFLAGS: -framework CoreText -framework CoreFoundation -framework CoreGraphics
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void expect(int cond, const char *label)
{
    printf("%s %s\n", cond ? "PASS" : "FAIL", label);
    if (!cond)
        ++failures;
}

static int approx(CGFloat a, CGFloat b, CGFloat eps)
{
    return isfinite(a) && isfinite(b) && fabs((double)(a - b)) <= (double)eps;
}

static int rectApprox(CGRect a, CGRect b, CGFloat eps)
{
    return !CGRectIsNull(a) && !CGRectIsNull(b) &&
           approx(a.origin.x, b.origin.x, eps) &&
           approx(a.origin.y, b.origin.y, eps) &&
           approx(a.size.width, b.size.width, eps) &&
           approx(a.size.height, b.size.height, eps);
}

static int rectIsZero(CGRect r)
{
    return !CGRectIsNull(r) && CGRectEqualToRect(r, CGRectZero);
}

static CTFontRef createTestFont(CGFloat size)
{
    static const char *const names[] = { "Helvetica", "DejaVu Sans", "Arial", "Liberation Sans" };
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); ++i) {
        CFStringRef name = CFStringCreateWithCString(NULL, names[i], kCFStringEncodingASCII);
        CTFontRef font = name != NULL ? CTFontCreateWithName(name, size, NULL) : NULL;
        if (name != NULL) CFRelease(name);
        if (font != NULL) return font;
    }
    return CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, size, NULL);
}

static CTLineRef createLine(const char *utf8, CTFontRef font)
{
    CFStringRef str = CFStringCreateWithCString(NULL, utf8, kCFStringEncodingUTF8);
    if (str == NULL) return NULL;
    CFDictionaryRef attrs = NULL;
    if (font != NULL) {
        const void *keys[1] = { kCTFontAttributeName };
        const void *vals[1] = { font };
        attrs = CFDictionaryCreate(NULL, keys, vals, 1,
                                   &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    }
    CFAttributedStringRef attrStr = CFAttributedStringCreate(NULL, str, attrs);
    CTLineRef line = attrStr != NULL ? CTLineCreateWithAttributedString(attrStr) : NULL;
    if (attrStr != NULL) CFRelease(attrStr);
    if (attrs != NULL) CFRelease(attrs);
    CFRelease(str);
    return line;
}

static CTLineRef createTwoRunLine(const char *part1, CTFontRef font1, const char *part2, CTFontRef font2)
{
    CFStringRef s1 = CFStringCreateWithCString(NULL, part1, kCFStringEncodingUTF8);
    CFStringRef s2 = CFStringCreateWithCString(NULL, part2, kCFStringEncodingUTF8);
    CFMutableAttributedStringRef attr = CFAttributedStringCreateMutable(NULL, 0);
    if (s1 == NULL || s2 == NULL || attr == NULL) {
        if (s1 != NULL) CFRelease(s1);
        if (s2 != NULL) CFRelease(s2);
        if (attr != NULL) CFRelease(attr);
        return NULL;
    }
    CFIndex len1 = CFStringGetLength(s1);
    CFIndex len2 = CFStringGetLength(s2);
    CFAttributedStringReplaceString(attr, CFRangeMake(0, 0), s1);
    CFAttributedStringReplaceString(attr, CFRangeMake(len1, 0), s2);
    CFAttributedStringSetAttribute(attr, CFRangeMake(0, len1), kCTFontAttributeName, font1);
    CFAttributedStringSetAttribute(attr, CFRangeMake(len1, len2), kCTFontAttributeName, font2);
    CTLineRef line = CTLineCreateWithAttributedString(attr);
    CFRelease(attr);
    CFRelease(s2);
    CFRelease(s1);
    return line;
}

static CGContextRef createBitmapContext(void)
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, 200, 200, 8, 0, space,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return ctx;
}

int main(void)
{
    static const CGFloat kQuarterPi = 0.7853981633974483;
    CTFontRef font = createTestFont(24.0);
    CTFontRef bigFont = createTestFont(40.0);
    CGContextRef ctx = createBitmapContext();

    expect(font != NULL && bigFont != NULL, "test fonts created");
    expect(ctx != NULL, "bitmap context created");
    if (font == NULL || bigFont == NULL || ctx == NULL) {
        if (font != NULL)
            CFRelease(font);
        if (bigFont != NULL)
            CFRelease(bigFont);
        if (ctx != NULL)
            CGContextRelease(ctx);
        return 1;
    }

    /* NULL arguments -> CGRectNull */
    expect(CGRectIsNull(CTLineGetBoundsWithOptions(NULL, 0)), "CTLineGetBoundsWithOptions(NULL, 0) is null");
    expect(CGRectIsNull(CTLineGetBoundsWithOptions(NULL, kCTLineBoundsUseGlyphPathBounds)), "CTLineGetBoundsWithOptions(NULL, UseGlyphPathBounds) is null");
    expect(CGRectIsNull(CTLineGetImageBounds(NULL, NULL)), "CTLineGetImageBounds(NULL, NULL) is null");
    expect(CGRectIsNull(CTLineGetImageBounds(NULL, ctx)), "CTLineGetImageBounds(NULL, ctx) is null");
    expect(CGRectIsNull(CTRunGetImageBounds(NULL, NULL, CFRangeMake(0, 0))), "CTRunGetImageBounds(NULL, NULL, (0, 0)) is null");
    expect(CGRectIsNull(CTRunGetImageBounds(NULL, ctx, CFRangeMake(0, 1))), "CTRunGetImageBounds(NULL, ctx, (0, 1)) is null");

    /* Valid empty and whitespace-only lines -> CGRectZero */
    CTLineRef emptyLine = createLine("", font);
    expect(emptyLine != NULL, "empty line created");
    if (emptyLine != NULL) {
        expect(rectIsZero(CTLineGetImageBounds(emptyLine, NULL)), "empty line image bounds (NULL ctx) is zero");
        expect(rectIsZero(CTLineGetImageBounds(emptyLine, ctx)), "empty line image bounds (ctx) is zero");
        expect(rectIsZero(CTLineGetBoundsWithOptions(emptyLine, kCTLineBoundsUseGlyphPathBounds)), "empty line glyph path bounds is zero");
        expect(rectIsZero(CTLineGetBoundsWithOptions(emptyLine, 0)), "empty line typographic bounds is zero");
        CFRelease(emptyLine);
    }

    CTLineRef spacesLine = createLine("   ", font);
    expect(spacesLine != NULL, "spaces line created");
    if (spacesLine != NULL) {
        expect(rectIsZero(CTLineGetImageBounds(spacesLine, NULL)), "whitespace-only line image bounds is zero");
        CFArrayRef wsRuns = CTLineGetGlyphRuns(spacesLine);
        if (wsRuns != NULL && CFArrayGetCount(wsRuns) >= 1)
            expect(rectIsZero(CTRunGetImageBounds((CTRunRef)CFArrayGetValueAtIndex(wsRuns, 0), NULL, CFRangeMake(0, 0))),
                   "whitespace-only run image bounds is zero");
        CFRelease(spacesLine);
    }

    /* Typographic bounds options */
    CTLineRef sampleLine = createLine("Agp.", font);
    expect(sampleLine != NULL, "sample line created");
    if (sampleLine != NULL) {
        CGFloat ascent = 0, descent = 0, leading = 0;
        double typoWidth = CTLineGetTypographicBounds(sampleLine, &ascent, &descent, &leading);
        CGFloat effectiveLeading = leading > 0 ? leading : 0;
        CGRect boundsWithLeading = CTLineGetBoundsWithOptions(sampleLine, 0);
        CGRect boundsNoLeading = CTLineGetBoundsWithOptions(sampleLine, kCTLineBoundsExcludeTypographicLeading);
        CGRect glyphPathBounds = CTLineGetBoundsWithOptions(sampleLine, kCTLineBoundsUseGlyphPathBounds);
        CGRect imageBounds = CTLineGetImageBounds(sampleLine, NULL);

        expect(typoWidth > 0 && ascent > 0 && descent > 0, "sample line typographic metrics positive");
        expect(rectApprox(boundsWithLeading,
                          CGRectMake(0, -descent, (CGFloat)typoWidth, ascent + descent + effectiveLeading),
                          0.01f),
               "options=0 matches typographic bounds with clamped leading");
        /* Note: Darling's FreeType font currently reports leading == 0, so this checks the non-leading invariant. */
        expect(approx(boundsNoLeading.size.height, ascent + descent, 0.01f) &&
                   boundsNoLeading.size.height <= boundsWithLeading.size.height + 0.01f,
               "ExcludeTypographicLeading height equals ascent + descent");
        expect(rectApprox(glyphPathBounds, imageBounds, 0.001f),
               "UseGlyphPathBounds matches CTLineGetImageBounds(line, NULL)");

        /* Context text matrix / text position */
        CGContextSetTextPosition(ctx, 25.5, 40.25);
        expect(rectApprox(CTLineGetImageBounds(sampleLine, ctx),
                          CGRectOffset(imageBounds, 25.5, 40.25), 0.01f),
               "CTLineGetImageBounds shifts by context text position");

        CGAffineTransform scaleMove = CGAffineTransformMake(2.0, 0.0, 0.0, 2.0, 10.0, 20.0);
        CGContextSetTextMatrix(ctx, scaleMove);
        expect(rectApprox(CTLineGetImageBounds(sampleLine, ctx),
                          CGRectApplyAffineTransform(imageBounds, scaleMove), 0.01f),
               "CTLineGetImageBounds applies axis-aligned scale and translation");

        /* Negative y scale (flipped axis) produces standardized positive size */
        CGAffineTransform flipY = CGAffineTransformMakeScale(1.0, -1.0);
        CGContextSetTextMatrix(ctx, flipY);
        CGRect flipped = CTLineGetImageBounds(sampleLine, ctx);
        expect(!CGRectIsNull(flipped) && flipped.size.width > 0 && flipped.size.height > 0 &&
                   approx(flipped.origin.y, -CGRectGetMaxY(imageBounds), 0.01f) &&
                   approx(CGRectGetMaxY(flipped), -imageBounds.origin.y, 0.01f),
               "flipped y-axis text matrix produces standardized bounds");

        CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
        CFRelease(sampleLine);
    }

    /* Rotated text matrix uses per-glyph transform for tighter bounds */
    CTLineRef rotLine = createLine("A.", font);
    expect(rotLine != NULL, "rotation test line created");
    if (rotLine != NULL) {
        CGRect baseBox = CTLineGetImageBounds(rotLine, NULL);
        CGAffineTransform rot = CGAffineTransformMakeRotation(kQuarterPi);
        CGContextSetTextMatrix(ctx, rot);
        CGRect rotImg = CTLineGetImageBounds(rotLine, ctx);
        CGRect naiveBox = CGRectApplyAffineTransform(baseBox, rot);
        expect(!CGRectIsNull(rotImg) && rotImg.size.width > 0 && rotImg.size.height > 0 &&
                   CGRectGetMaxY(rotImg) < CGRectGetMaxY(naiveBox) - 0.5f,
               "rotated text matrix produces tighter per-glyph bounds");
        CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
        CFRelease(rotLine);
    }

    /* Image bounds differ from typographic bounds on narrow/short/descender glyphs */
    CTLineRef gLine = createLine("g", font);
    CTLineRef dotLine = createLine(".", font);
    CTLineRef aLine = createLine("A", font);
    CTLineRef aSpaceLine = createLine("A ", font);
    CGRect aImg = CGRectNull;
    if (gLine != NULL && dotLine != NULL && aLine != NULL && aSpaceLine != NULL) {
        CGFloat ascent = 0;
        CTLineGetTypographicBounds(dotLine, &ascent, NULL, NULL);
        CGRect gImg = CTLineGetImageBounds(gLine, NULL);
        CGRect dotImg = CTLineGetImageBounds(dotLine, NULL);
        CGRect dotTypo = CTLineGetBoundsWithOptions(dotLine, 0);
        aImg = CTLineGetImageBounds(aLine, NULL);
        CGRect aSpaceImg = CTLineGetImageBounds(aSpaceLine, NULL);
        double aSpaceTypoWidth = CTLineGetTypographicBounds(aSpaceLine, NULL, NULL, NULL);

        expect(!CGRectIsNull(gImg) && gImg.origin.y < -0.5f,
               "descender glyph 'g' image bounds extend below baseline");
        expect(!CGRectIsNull(dotImg) && dotImg.size.height < dotTypo.size.height * 0.5f &&
                   CGRectGetMaxY(dotImg) < ascent * 0.7f,
               "short glyph '.' image bounds are much shorter than typographic bounds");
        expect(!CGRectIsNull(aImg) && !CGRectIsNull(aSpaceImg) &&
                   rectApprox(aImg, aSpaceImg, 0.01f) &&
                   aSpaceImg.size.width < (CGFloat)aSpaceTypoWidth,
               "trailing space does not expand image bounds");
    } else {
        expect(0, "glyph comparison lines created");
    }

    /* Default-ignorable deleted glyph (U+200B -> KT_DELETED_GLYPH) */
    CTLineRef zwspOnly = createLine("\xE2\x80\x8B", font);
    CTLineRef zwspA = createLine("\xE2\x80\x8B" "A", font);
    expect(zwspOnly != NULL && zwspA != NULL, "U+200B test lines created");
    if (zwspOnly != NULL) {
        expect(rectIsZero(CTLineGetImageBounds(zwspOnly, NULL)),
               "U+200B-only line image bounds is zero");
        CFRelease(zwspOnly);
    }
    if (zwspA != NULL) {
        expect(rectApprox(CTLineGetImageBounds(zwspA, NULL), aImg, 0.01f),
               "U+200B before 'A' matches 'A' image bounds");
        CFRelease(zwspA);
    }

    if (gLine != NULL) CFRelease(gLine);
    if (dotLine != NULL) CFRelease(dotLine);
    if (aLine != NULL) CFRelease(aLine);
    if (aSpaceLine != NULL) CFRelease(aSpaceLine);

    /* CTRunGetImageBounds full vs subrange and invalid ranges */
    CTLineRef pairLine = createLine("Wg", font);
    CFArrayRef pairRuns = pairLine != NULL ? CTLineGetGlyphRuns(pairLine) : NULL;
    expect(pairRuns != NULL && CFArrayGetCount(pairRuns) >= 1, "pair line has run");
    if (pairRuns != NULL && CFArrayGetCount(pairRuns) >= 1) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(pairRuns, 0);
        CFIndex runGlyphCount = CTRunGetGlyphCount(run);
        expect(runGlyphCount == 2, "pair run has 2 glyphs");

        expect(CGRectIsNull(CTRunGetImageBounds(run, NULL, CFRangeMake(-1, 1))),
               "negative range location returns null");
        expect(CGRectIsNull(CTRunGetImageBounds(run, NULL, CFRangeMake(0, -1))),
               "negative range length returns null");
        expect(CGRectIsNull(CTRunGetImageBounds(run, NULL, CFRangeMake(runGlyphCount, 1))),
               "range starting at end with length > 0 returns null");
        expect(CGRectIsNull(CTRunGetImageBounds(run, NULL, CFRangeMake(runGlyphCount + 1, 0))),
               "out-of-bounds range location returns null");
        expect(rectIsZero(CTRunGetImageBounds(run, NULL, CFRangeMake(runGlyphCount, 0))),
               "valid zero-length range at end returns zero");

        CGRect fullRun = CTRunGetImageBounds(run, NULL, CFRangeMake(0, 0));
        CGRect clampedRun = CTRunGetImageBounds(run, NULL, CFRangeMake(0, 100));
        CGRect firstGlyph = CTRunGetImageBounds(run, NULL, CFRangeMake(0, 1));
        CGRect secondGlyph = CTRunGetImageBounds(run, NULL, CFRangeMake(1, 1));
        CGPoint positions[2] = { CGPointZero, CGPointZero };
        CGGlyph glyphs[2] = { 0, 0 };
        CTRunGetPositions(run, CFRangeMake(0, 2), positions);
        CTRunGetGlyphs(run, CFRangeMake(0, 2), glyphs);
        CGRect glyph1Raw = CGRectNull;
        CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationDefault, &glyphs[1], &glyph1Raw, 1);

        expect(rectApprox(fullRun, clampedRun, 0.001f),
               "over-long range clamps to full run");
        expect(!CGRectIsNull(firstGlyph) && !CGRectIsNull(secondGlyph),
               "subrange glyph bounds are non-null");
        expect(secondGlyph.origin.x > firstGlyph.origin.x + 1.0f,
               "second glyph image bounds are shifted right");
        expect(rectApprox(secondGlyph, CGRectOffset(glyph1Raw, positions[1].x, positions[1].y), 0.01f),
               "second glyph image bounds match glyph rect shifted by its position");
        expect(secondGlyph.size.width < fullRun.size.width &&
                   firstGlyph.size.width < fullRun.size.width,
               "subrange image bounds are narrower than full run");
        expect(rectApprox(fullRun, CGRectUnion(firstGlyph, secondGlyph), 0.001f),
               "full run image bounds equal union of subranges");

        CGContextSetTextPosition(ctx, 12.0, -5.0);
        expect(rectApprox(CTRunGetImageBounds(run, ctx, CFRangeMake(1, 1)),
                          CGRectOffset(secondGlyph, 12.0, -5.0), 0.01f),
               "CTRunGetImageBounds shifts subrange by context text position");
        CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
    }
    if (pairLine != NULL)
        CFRelease(pairLine);

    /* Multi-run leading whitespace does not pull origin.x to 0 */
    CTLineRef leadingWsLine = createTwoRunLine("  ", font, "A", bigFont);
    expect(leadingWsLine != NULL, "leading whitespace multi-run line created");
    if (leadingWsLine != NULL) {
        CGRect leadingWsImg = CTLineGetImageBounds(leadingWsLine, NULL);
        expect(!CGRectIsNull(leadingWsImg) && leadingWsImg.origin.x > 0.5f,
               "leading whitespace run does not pull image bounds origin.x to 0");
        CFRelease(leadingWsLine);
    }

    /* Multi-run line with two font sizes */
    CTLineRef multiLine = createTwoRunLine("ab", font, "gp", bigFont);
    CFArrayRef multiRuns = multiLine != NULL ? CTLineGetGlyphRuns(multiLine) : NULL;
    CFIndex multiRunCount = multiRuns != NULL ? CFArrayGetCount(multiRuns) : 0;
    expect(multiRunCount >= 2, "multi-run line has at least 2 runs");
    if (multiLine != NULL && multiRunCount >= 2) {
        CGRect manualUnion = CGRectNull;
        CFIndex r;
        for (r = 0; r < multiRunCount; ++r) {
            CTRunRef mr = (CTRunRef)CFArrayGetValueAtIndex(multiRuns, r);
            CGRect mrBounds = CTRunGetImageBounds(mr, NULL, CFRangeMake(0, 0));
            if (!CGRectIsNull(mrBounds) && !CGRectEqualToRect(mrBounds, CGRectZero))
                manualUnion = CGRectUnion(manualUnion, mrBounds);
        }
        CGRect multiImg = CTLineGetImageBounds(multiLine, NULL);
        expect(rectApprox(multiImg, manualUnion, 0.001f),
               "multi-run line image bounds equal union of run image bounds");
        CGRect r0 = CTRunGetImageBounds((CTRunRef)CFArrayGetValueAtIndex(multiRuns, 0),
                                        NULL, CFRangeMake(0, 0));
        CGRect r1 = CTRunGetImageBounds((CTRunRef)CFArrayGetValueAtIndex(multiRuns, 1),
                                        NULL, CFRangeMake(0, 0));
        expect(CGRectGetMaxX(multiImg) > CGRectGetMaxX(r0) &&
                   r1.size.height > r0.size.height,
               "multi-run line reflects second larger run");

        CGContextSetTextPosition(ctx, 7.25, 19.75);
        expect(rectApprox(CTLineGetImageBounds(multiLine, ctx),
                          CGRectOffset(multiImg, 7.25, 19.75), 0.01f),
               "multi-run line image bounds shift once by context text position");
        CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
    }
    if (multiLine != NULL)
        CFRelease(multiLine);

    /* > 128 glyphs to exercise multiple KT_BOUNDS_STACK_CAP chunks */
    char longBuf[141];
    memset(longBuf, 'A', 140);
    longBuf[140] = '\0';
    CTLineRef longLine = createLine(longBuf, font);
    expect(longLine != NULL, "140-glyph line created");
    if (longLine != NULL) {
        CGRect longImg = CTLineGetImageBounds(longLine, NULL);
        CFArrayRef longRuns = CTLineGetGlyphRuns(longLine);
        expect(!CGRectIsNull(longImg) && !CGRectIsNull(aImg) &&
                   longImg.size.width > aImg.size.width * 50.0f,
               "140-glyph line spans multiple chunks cleanly");
        if (longRuns != NULL && CFArrayGetCount(longRuns) == 1) {
            CTRunRef lr = (CTRunRef)CFArrayGetValueAtIndex(longRuns, 0);
            expect(rectApprox(longImg, CTRunGetImageBounds(lr, NULL, CFRangeMake(0, 0)), 0.001f),
                   "140-glyph line bounds match run bounds");
        }
        CFRelease(longLine);
    }

    CGContextRelease(ctx);
    CFRelease(bigFont);
    CFRelease(font);

    return failures ? 1 : 0;
}
