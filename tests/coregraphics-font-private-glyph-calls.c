// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
// Copyright (C) 2026 Georgii Dryndin (zitaker)
//
// QUIRK test: the private CGFontGetGlyphsForUnichars and CGFontGetGlyphPath. Neither is documented by Apple; what
// is checked is what was observed on macOS 15.8.3 (Intel) with Helvetica, Menlo and Times New Roman, reported on
// darling-cocotron#2063: the glyph of a character (0 for a character the font lacks), the outline of a glyph in
// units of the em square with the text transform applied, an empty path for a space and for a glyph number the
// font does not have, NULL for a NULL font. The glyph of a character must be the one the documented
// CGFontGetGlyphWithGlyphName gives for the glyph of the same name. The int argument of CGFontGetGlyphPath is
// not tested: only 0 was observed to work.
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdio.h>

typedef void (*GlyphsForUnichars)(CGFontRef, const UniChar *, CGGlyph *, size_t);
typedef CGPathRef (*GlyphPath)(CGFontRef, const CGAffineTransform *, int, CGGlyph);

static int failures;

static void expect(int ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void)
{
    GlyphsForUnichars forUnichars = (GlyphsForUnichars) dlsym(RTLD_DEFAULT, "CGFontGetGlyphsForUnichars");
    GlyphPath glyphPath = (GlyphPath) dlsym(RTLD_DEFAULT, "CGFontGetGlyphPath");
    expect(forUnichars != NULL, "CGFontGetGlyphsForUnichars is found by name");
    expect(glyphPath != NULL, "CGFontGetGlyphPath is found by name");
    if (forUnichars == NULL || glyphPath == NULL)
        return 1;

    static const char *const names[] = {"Helvetica", "DejaVuSans", "ArialMT", "NimbusSans-Regular", NULL};
    CGFontRef font = NULL;
    for (int i = 0; names[i] != NULL && font == NULL; i++) {
        CFStringRef name = CFStringCreateWithCString(kCFAllocatorDefault, names[i], kCFStringEncodingUTF8);
        font = CGFontCreateWithFontName(name);
        CFRelease(name);
    }
    if (font == NULL) {
        printf("SKIP no known font is installed\n");
        return 0;
    }

    // Characters to glyphs
    UniChar text[3] = {'H', 'i', 0xFFFF};
    CGGlyph glyphs[3] = {1, 1, 1};
    forUnichars(font, text, glyphs, 3);
    expect(glyphs[0] != 0 && glyphs[0] == CGFontGetGlyphWithGlyphName(font, CFSTR("H")), "H gives the glyph named H");
    expect(glyphs[1] != 0 && glyphs[1] == CGFontGetGlyphWithGlyphName(font, CFSTR("i")), "i gives the glyph named i");
    expect(glyphs[2] == 0, "a character the font does not have gives glyph 0");
    forUnichars(font, text, glyphs, 0);
    expect(glyphs[0] != 0, "no characters leave the glyphs alone");

    // Glyph outlines
    CGGlyph h = CGFontGetGlyphWithGlyphName(font, CFSTR("H"));
    CGPathRef path = glyphPath(font, NULL, 0, h);
    expect(path != NULL, "H has an outline");
    if (path != NULL) {
        CGRect box = CGPathGetBoundingBox(path);
        // In units of the em square the capital H is taller than it is wide, and well under an em high
        expect(box.size.height > 0.3 && box.size.height < 1.0, "the outline of H is in units of the em square");
        expect(box.size.height > box.size.width, "H is taller than it is wide");

        CGAffineTransform scale = CGAffineTransformMakeScale(100, 100);
        CGPathRef scaled = glyphPath(font, &scale, 0, h);
        CGRect scaledBox = scaled != NULL ? CGPathGetBoundingBox(scaled) : CGRectZero;
        expect(scaled != NULL && scaledBox.size.height > box.size.height * 99 && scaledBox.size.height < box.size.height * 101,
               "the text transform is applied to the outline");
        if (scaled != NULL)
            CGPathRelease(scaled);
        CGPathRelease(path);
    }
    // QUIRK (observed on macOS 15.8.3, Intel): a glyph the font does not have gives an empty path, not NULL
    CGPathRef missing = glyphPath(font, NULL, 0, 0xFFFF);
    expect(missing != NULL && CGPathIsEmpty(missing), "a glyph the font does not have gives an empty path");
    if (missing != NULL)
        CGPathRelease(missing);
    // QUIRK (observed on macOS 15.8.3, Intel): a space has no outline and gives an empty path, not NULL
    CGGlyph space = CGFontGetGlyphWithGlyphName(font, CFSTR("space"));
    if (space != 0) {
        CGPathRef spacePath = glyphPath(font, NULL, 0, space);
        expect(spacePath != NULL && CGPathIsEmpty(spacePath), "a space gives an empty path");
        if (spacePath != NULL)
            CGPathRelease(spacePath);
    }
    expect(glyphPath(NULL, NULL, 0, h) == NULL, "a NULL font gives NULL");

    CGFontRelease(font);
    return failures ? 1 : 0;
}
