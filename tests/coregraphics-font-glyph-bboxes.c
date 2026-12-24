// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
// Copyright (C) 2026 Georgii Dryndin (zitaker)
//
// CGFontGetGlyphBBoxes, from the CGFont Reference (Mac OS X 10.5 and later): it gets the bounding box of each glyph
// in an array, in glyph space units, and returns false if the boxes cannot be retrieved for any reason. The font
// bounding box (CGFontGetFontBBox) is documented as the union of the bounding boxes of all the glyphs of the font,
// so the box of every glyph lies inside it. What is not documented, and so not checked here, is the result for a
// glyph that the font does not have.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;

static void expect(int ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// The box of a glyph lies inside the box of the font (with a unit of rounding)
static int inside(CGRect box, CGRect font)
{
    return box.origin.x >= font.origin.x - 1 && box.origin.y >= font.origin.y - 1 &&
           box.origin.x + box.size.width <= font.origin.x + font.size.width + 1 &&
           box.origin.y + box.size.height <= font.origin.y + font.size.height + 1;
}

int main(void)
{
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

    CFStringRef hName = CFSTR("H");
    CFStringRef iName = CFSTR("i");
    CGGlyph glyphs[2] = {CGFontGetGlyphWithGlyphName(font, hName), CGFontGetGlyphWithGlyphName(font, iName)};
    CGRect boxes[2];
    CGRect fontBox = CGFontGetFontBBox(font);

    expect(glyphs[0] != 0 && glyphs[1] != 0, "the glyphs of H and i are found");
    expect(CGFontGetGlyphBBoxes(font, glyphs, 2, boxes), "the boxes of two glyphs are retrieved");
    expect(boxes[0].size.width > 0 && boxes[0].size.height > 0, "the box of H has a size");
    expect(boxes[1].size.width > 0 && boxes[1].size.height > 0, "the box of i has a size");
    expect(inside(boxes[0], fontBox) && inside(boxes[1], fontBox), "the box of a glyph lies inside the box of the font");
    expect(boxes[0].size.height > boxes[0].size.width / 4, "H is taller than it is narrow, so the box is not swapped");

    // The same box one glyph at a time
    CGRect single;
    expect(CGFontGetGlyphBBoxes(font, &glyphs[1], 1, &single) && single.origin.x == boxes[1].origin.x &&
           single.origin.y == boxes[1].origin.y && single.size.width == boxes[1].size.width &&
           single.size.height == boxes[1].size.height,
           "a glyph has the same box alone and in an array");

    // Arguments that give no boxes
    expect(CGFontGetGlyphBBoxes(font, glyphs, 0, boxes), "no glyphs is not an error");
    expect(!CGFontGetGlyphBBoxes(NULL, glyphs, 2, boxes), "a NULL font gives false");
    expect(!CGFontGetGlyphBBoxes(font, NULL, 2, boxes), "NULL glyphs give false");
    expect(!CGFontGetGlyphBBoxes(font, glyphs, 2, NULL), "NULL boxes give false");

    CGFontRelease(font);
    return failures ? 1 : 0;
}
