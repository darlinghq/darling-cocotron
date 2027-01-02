// CFLAGS: -framework CoreText -framework CoreFoundation
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...)                                                       \
    do {                                                                       \
        if (cond)                                                              \
            printf("PASS ");                                                   \
        else {                                                                 \
            printf("FAIL ");                                                   \
            ++failures;                                                        \
        }                                                                      \
        printf(__VA_ARGS__);                                                   \
        printf("\n");                                                          \
    } while (0)

static int approxEqual(CGFloat a, CGFloat b, CGFloat eps)
{
    return isfinite(a) && isfinite(b) && fabs((double) a - (double) b) <= (double) eps;
}

static int rectsApproxEqual(CGRect a, CGRect b, CGFloat eps)
{
    return approxEqual(a.origin.x, b.origin.x, eps) &&
           approxEqual(a.origin.y, b.origin.y, eps) &&
           approxEqual(a.size.width, b.size.width, eps) &&
           approxEqual(a.size.height, b.size.height, eps);
}

int main(void)
{
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 24.0, NULL);
    if (font == NULL)
        font = CTFontCreateWithName(CFSTR("DejaVu Sans"), 24.0, NULL);
    CHECK(font != NULL, "created test font");
    if (font == NULL)
        return 1;

    const UniChar chars[3] = { 'A', 'W', 'i' };
    CGGlyph glyphs[3] = { 0, 0, 0 };
    CHECK(CTFontGetGlyphsForCharacters(font, chars, glyphs, 3), "resolved glyphs for A, W, i");

    /* Invalid and empty inputs for CTFontGetOpticalBoundsForGlyphs */
    CGRect sentinel = CGRectMake(-123, -456, 7, 8);
    CHECK(CGRectIsNull(CTFontGetOpticalBoundsForGlyphs(NULL, glyphs, &sentinel, 1, 0)),
          "optical bounds NULL font returns CGRectNull");
    CHECK(rectsApproxEqual(sentinel, CGRectMake(-123, -456, 7, 8), 0.0001),
          "optical bounds NULL font leaves output untouched");
    CHECK(CGRectIsNull(CTFontGetOpticalBoundsForGlyphs(font, NULL, &sentinel, 1, 0)),
          "optical bounds NULL glyphs returns CGRectNull");
    CHECK(CGRectIsNull(CTFontGetOpticalBoundsForGlyphs(font, glyphs, &sentinel, 0, 0)),
          "optical bounds count 0 returns CGRectNull");
    CHECK(CGRectIsNull(CTFontGetOpticalBoundsForGlyphs(font, glyphs, &sentinel, -1, 0)),
          "optical bounds negative count returns CGRectNull");

    /* Valid optical bounds and union equivalence */
    CGRect rects[3] = { CGRectZero, CGRectZero, CGRectZero };
    CGRect combined = CTFontGetOpticalBoundsForGlyphs(font, glyphs, rects, 3, 0);
    CGRect expectedUnion = CGRectNull;
    for (int i = 0; i < 3; i++) {
        CHECK(isfinite(rects[i].origin.x) && isfinite(rects[i].origin.y) &&
              rects[i].size.width > 0 && rects[i].size.height > 0,
              "glyph %d optical rect is non-empty (x=%.2f y=%.2f w=%.2f h=%.2f)",
              i, rects[i].origin.x, rects[i].origin.y,
              rects[i].size.width, rects[i].size.height);
        expectedUnion = CGRectUnion(expectedUnion, rects[i]);
    }
    CHECK(rectsApproxEqual(combined, expectedUnion, 0.001),
          "optical bounds return equals union of individual rects");

    CGRect nullOutUnion = CTFontGetOpticalBoundsForGlyphs(font, glyphs, NULL, 3, 0);
    CHECK(rectsApproxEqual(nullOutUnion, combined, 0.001),
          "optical bounds with NULL boundingRects returns same union");

    /* Vertical translations: invalid and empty inputs */
    CGSize tSentinel = CGSizeMake(999, 888);
    CTFontGetVerticalTranslationsForGlyphs(NULL, glyphs, &tSentinel, 1);
    CHECK(tSentinel.width == 999 && tSentinel.height == 888,
          "vertical translations NULL font writes nothing");
    CTFontGetVerticalTranslationsForGlyphs(font, NULL, &tSentinel, 1);
    CHECK(tSentinel.width == 999 && tSentinel.height == 888,
          "vertical translations NULL glyphs writes nothing");
    CTFontGetVerticalTranslationsForGlyphs(font, glyphs, NULL, 3);
    CTFontGetVerticalTranslationsForGlyphs(font, glyphs, &tSentinel, 0);
    CHECK(tSentinel.width == 999 && tSentinel.height == 888,
          "vertical translations count 0 writes nothing");
    CTFontGetVerticalTranslationsForGlyphs(font, glyphs, &tSentinel, -2);
    CHECK(tSentinel.width == 999 && tSentinel.height == 888,
          "vertical translations negative count writes nothing");

    /* Vertical translations: finite non-zero vectors for visible glyphs */
    CGSize translations[3] = { CGSizeZero, CGSizeZero, CGSizeZero };
    CTFontGetVerticalTranslationsForGlyphs(font, glyphs, translations, 3);
    for (int i = 0; i < 3; i++) {
        CHECK(isfinite(translations[i].width) && isfinite(translations[i].height) &&
              translations[i].width < 0 && translations[i].height < 0,
              "glyph %d vertical translation is finite and negative (dx=%.2f dy=%.2f)",
              i, translations[i].width, translations[i].height);
    }
    /* W is wider than i, so its horizontal vertical-origin shift is more negative. */
    CHECK(translations[1].width < translations[2].width,
          "W dx (%.2f) is more negative than i dx (%.2f)",
          translations[1].width, translations[2].width);

    CFRelease(font);
    printf("RESULT failures=%d\n", failures);
    return failures ? 1 : 0;
}
