/* Copyright (C) 2026 Lubos Dolezel */
/* The font CTFontCreateForString substitutes for a symbol that is text by
 * default has outlines: a colour bitmap font (such as an emoji font), which
 * fontconfig can rank best for a symbol it covers, is passed over for the next
 * font that has the code points as outlines, unless U+FE0F asks for the emoji.
 * A colour font whose glyphs do have outlines is still
 * used. Text no font covers leaves the current font. Reporting the coverage of a
 * colour font is unchanged: CTFontCopyCharacterSet and
 * CTFontGetGlyphsForCharacters still list its code points.
 *
 * Needs the four fonts of generate-color-fallback-fonts.py and a fontconfig
 * configuration that lists only them, with the colour bitmap font ranked first
 * for every request: run it in Darling through coretext-color-font-fallback.sh,
 * which makes both. */
#include <CoreText/CoreText.h>
#include <stdio.h>
#include <string.h>

static int failures;

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); failures++; } } while (0)

static bool familyIs(CTFontRef font, const char *expected) {
    CFStringRef family = font != NULL ? CTFontCopyFamilyName(font) : NULL;
    CFStringRef wanted = CFStringCreateWithCString(NULL, expected, kCFStringEncodingUTF8);
    bool same = family != NULL && CFStringCompare(family, wanted, 0) == kCFCompareEqualTo;
    if (family != NULL)
        CFRelease(family);
    CFRelease(wanted);
    return same;
}

/* Does the font's glyph for the character have an outline to draw? */
static bool hasOutline(CTFontRef font, UniChar character) {
    CGGlyph glyph = 0;
    if (!CTFontGetGlyphsForCharacters(font, &character, &glyph, 1))
        return false;
    CGPathRef path = CTFontCreatePathForGlyph(font, glyph, NULL);
    bool drawable = path != NULL && !CGRectIsEmpty(CGPathGetBoundingBox(path));
    if (path != NULL)
        CFRelease(path);
    return drawable;
}

static CTFontRef substituteFor(CTFontRef base, const UniChar *text, CFIndex length) {
    CFStringRef string = CFStringCreateWithCharacters(NULL, text, length);
    CTFontRef font = CTFontCreateForString(base, string, CFRangeMake(0, length));
    CFRelease(string);
    return font;
}

int main(void) {
    CTFontRef base = CTFontCreateWithName(CFSTR("DarlingFallbackBase"), 16, NULL);
    if (base == NULL || !familyIs(base, "DarlingFallbackBase")) {
        puts("SKIP: the test fonts are not available (run through coretext-color-font-fallback.sh)");
        return 0;
    }

    // The colour bitmap font covers the gear, as before: it is only unusable for drawing.
    CTFontRef bitmap = CTFontCreateWithName(CFSTR("DarlingFallbackBitmap"), 16, NULL);
    CHECK(bitmap != NULL && familyIs(bitmap, "DarlingFallbackBitmap"));
    if (bitmap != NULL) {
        UniChar gear = 0x2699;
        CGGlyph glyph = 0;
        CHECK(CTFontGetGlyphsForCharacters(bitmap, &gear, &glyph, 1));
        CFCharacterSetRef set = CTFontCopyCharacterSet(bitmap);
        CHECK(set != NULL && CFCharacterSetIsCharacterMember(set, gear));
        if (set != NULL)
            CFRelease(set);
        CHECK(!hasOutline(bitmap, gear));
        CFRelease(bitmap);
    }

    // The gear is covered by the colour bitmap font, which is ranked first, and by an outline font:
    // the outline font is substituted.
    UniChar gear = 0x2699;
    CTFontRef substitute = substituteFor(base, &gear, 1);
    CHECK(substitute != NULL);
    if (substitute != NULL) {
        CHECK(!familyIs(substitute, "DarlingFallbackBitmap"));
        CHECK(familyIs(substitute, "DarlingFallbackOutline"));
        CHECK(hasOutline(substitute, gear));
        CHECK(CTFontGetSize(substitute) == 16);
        CFRelease(substitute);
    }

    // Followed by the variation selector for emoji it is taken from the colour bitmap font.
    UniChar emojiGear[2] = { 0x2699, 0xFE0F };
    substitute = substituteFor(base, emojiGear, 2);
    CHECK(familyIs(substitute, "DarlingFallbackBitmap"));
    if (substitute != NULL)
        CFRelease(substitute);

    // A colour font that has outlines for its glyphs is a usable substitute.
    UniChar hammer = 0x2692;
    substitute = substituteFor(base, &hammer, 1);
    CHECK(substitute != NULL);
    if (substitute != NULL) {
        CHECK(familyIs(substitute, "DarlingFallbackLayered"));
        CHECK(hasOutline(substitute, hammer));
        CFRelease(substitute);
    }

    // Text that no single font covers gets the font of its first character that the current font
    // lacks; a code point no font has leaves the current font.
    UniChar both[2] = { 0x2699, 0x2692 };
    substitute = substituteFor(base, both, 2);
    CHECK(familyIs(substitute, "DarlingFallbackOutline"));
    if (substitute != NULL)
        CFRelease(substitute);
    UniChar surrogates[2] = { 0xDBFF, 0xDFFF }; // U+10FFFF
    substitute = substituteFor(base, surrogates, 2);
    CHECK(substitute == base);
    if (substitute != NULL)
        CFRelease(substitute);

    // A font that covers the text is kept (no substitution).
    UniChar latin = 'A';
    substitute = substituteFor(base, &latin, 1);
    CHECK(substitute == base);
    if (substitute != NULL)
        CFRelease(substitute);

    CFRelease(base);
    puts(failures == 0 ? "PASS" : "FAILED");
    return failures == 0 ? 0 : 1;
}
