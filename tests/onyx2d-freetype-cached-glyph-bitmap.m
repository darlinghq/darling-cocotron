/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * O2FreeTypeCachedGlyph copies the bitmap FreeType rendered into an 8 bit coverage bitmap of its own. The copy
 * must read only the bytes the bitmap owns, in the row order FreeType defines (the pitch is the offset to the next
 * row, for either sign), and refuse what it cannot read as coverage instead of reading past the buffer:
 *  - a gray or mono bitmap is copied, whatever padding its rows have and whichever way its rows run,
 *  - a pitch that is smaller than a row, a pixel mode other than gray and mono, and a missing buffer give nil.
 */
#import <Foundation/Foundation.h>
#import <Onyx2D/O2Font_freetype.h>
#include <stdio.h>
#include <string.h>

static int failures;

#define expect(condition, message) do { \
    if (!(condition)) { fprintf(stderr, "FAIL: %s\n", message); failures++; } \
} while (0)

static FT_Bitmap bitmapOf(unsigned rows, unsigned width, int pitch, unsigned char mode, unsigned char *buffer)
{
    FT_Bitmap bitmap;
    memset(&bitmap, 0, sizeof(bitmap));
    bitmap.rows = rows;
    bitmap.width = width;
    bitmap.pitch = pitch;
    bitmap.pixel_mode = mode;
    bitmap.num_grays = 256;
    bitmap.buffer = buffer;
    return bitmap;
}

static O2FreeTypeCachedGlyph *glyphOf(const FT_Bitmap *bitmap)
{
    return [[O2FreeTypeCachedGlyph alloc] initWithBitmap: bitmap left: 0 top: 0 advance: 0];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    {
        // Three columns, rows of four bytes: the padding byte is not coverage.
        unsigned char source[8] = {1, 2, 3, 0xEE, 4, 5, 6, 0xEE};
        FT_Bitmap bitmap = bitmapOf(2, 3, 4, FT_PIXEL_MODE_GRAY, source);
        O2FreeTypeCachedGlyph *glyph = glyphOf(&bitmap);
        const unsigned char expected[6] = {1, 2, 3, 4, 5, 6};
        expect(glyph != nil, "a gray bitmap with padded rows is copied");
        expect(glyph != nil && glyph->bitmap.pitch == 3 && glyph->bitmap.buffer != NULL &&
               memcmp(glyph->bitmap.buffer, expected, sizeof(expected)) == 0,
               "the copy has the rows without their padding");
        [glyph release];
    }
    {
        // A bitmap that runs up: the buffer points at the first row, the next row is a pitch below it.
        unsigned char storage[8] = {4, 5, 6, 0xEE, 1, 2, 3, 0xEE};
        FT_Bitmap bitmap = bitmapOf(2, 3, -4, FT_PIXEL_MODE_GRAY, storage + 4);
        O2FreeTypeCachedGlyph *glyph = glyphOf(&bitmap);
        const unsigned char expected[6] = {1, 2, 3, 4, 5, 6};
        expect(glyph != nil, "a gray bitmap with a negative pitch is copied");
        expect(glyph != nil && glyph->bitmap.buffer != NULL && memcmp(glyph->bitmap.buffer, expected, sizeof(expected)) == 0,
               "the rows of a bitmap with a negative pitch are in the order FreeType gives them");
        [glyph release];
    }
    {
        // Ten columns of a mono bitmap, most significant bit first, two bytes a row.
        unsigned char source[2] = {0xA5, 0x40};
        FT_Bitmap bitmap = bitmapOf(1, 10, 2, FT_PIXEL_MODE_MONO, source);
        O2FreeTypeCachedGlyph *glyph = glyphOf(&bitmap);
        const unsigned char expected[10] = {255, 0, 255, 0, 0, 255, 0, 255, 0, 255};
        expect(glyph != nil, "a mono bitmap is copied");
        expect(glyph != nil && glyph->bitmap.buffer != NULL && memcmp(glyph->bitmap.buffer, expected, sizeof(expected)) == 0,
               "a mono bitmap is unpacked into coverage bytes");
        [glyph release];
    }
    {
        // Eight columns do not fit in a pitch of four: the rows would overlap, and the last one ends past the buffer.
        unsigned char source[8] = {0};
        FT_Bitmap bitmap = bitmapOf(2, 8, 4, FT_PIXEL_MODE_GRAY, source);
        O2FreeTypeCachedGlyph *glyph = glyphOf(&bitmap);
        expect(glyph == nil, "a pitch smaller than a row is refused");
        [glyph release];
    }
    {
        // A color bitmap is four bytes a pixel, which is not coverage.
        unsigned char source[16] = {0};
        FT_Bitmap bitmap = bitmapOf(2, 2, 8, FT_PIXEL_MODE_BGRA, source);
        O2FreeTypeCachedGlyph *glyph = glyphOf(&bitmap);
        expect(glyph == nil, "a bitmap that is not gray or mono is refused");
        [glyph release];
    }
    {
        FT_Bitmap bitmap = bitmapOf(2, 2, 2, FT_PIXEL_MODE_GRAY, NULL);
        O2FreeTypeCachedGlyph *glyph = glyphOf(&bitmap);
        expect(glyph == nil, "a bitmap with rows and no buffer is refused");
        [glyph release];
    }
    {
        // Nothing to draw (a space) is not an error.
        FT_Bitmap bitmap = bitmapOf(0, 0, 0, FT_PIXEL_MODE_GRAY, NULL);
        O2FreeTypeCachedGlyph *glyph = glyphOf(&bitmap);
        expect(glyph != nil, "an empty bitmap is kept for its advance");
        [glyph release];
    }

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
