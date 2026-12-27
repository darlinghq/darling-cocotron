/* Copyright (C) 2026 Lubos Dolezel */
/* The pixel row a glyph's baseline lands on in a bitmap context: a fraction of a
 * pixel does not move the glyph up, so programs that place single glyph bitmaps
 * by their bounding rectangles get an even baseline. Black box, macOS 26.7.3.
 * Any font of the host does. */
#include <CoreText/CoreText.h>
#include <stdio.h>
#include <string.h>

#define SIDE 64

static int failures;
static unsigned char pixels[SIDE * SIDE];

/* The first and last painted rows of a "z" with its baseline at device row
 * coordinate y (counted up from the bottom edge). */
static void rows(CTFontRef font, double y, int flipped, double scale, int *top, int *bottom)
{
	UniChar character = 'z';
	CGGlyph glyph = 0;
	CTFontGetGlyphsForCharacters(font, &character, &glyph, 1);

	memset(pixels, 0, sizeof(pixels));
	CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
	CGContextRef context = CGBitmapContextCreate(pixels, SIDE, SIDE, 8, SIDE, gray,
			(CGBitmapInfo) kCGImageAlphaNone);
	CGColorSpaceRelease(gray);
	CGContextSetGrayFillColor(context, 1, 1);
	CGPoint position = CGPointMake(8 / scale, y / scale);
	if (flipped) {
		CGContextTranslateCTM(context, 0, SIDE);
		CGContextScaleCTM(context, scale, -scale);
		CGContextSetTextMatrix(context, CGAffineTransformMakeScale(1, -1));
		position.y = (SIDE - y) / scale;
	} else {
		CGContextScaleCTM(context, scale, scale);
		CGContextSetTextMatrix(context, CGAffineTransformIdentity);
	}
	CGContextSetTextPosition(context, position.x, position.y);
	CGPoint zero = { 0, 0 };
	CTFontDrawGlyphs(font, &glyph, &zero, 1, context);
	CGContextRelease(context);

	*top = SIDE;
	*bottom = -1;
	for (int row = 0; row < SIDE; row++)
		for (int column = 0; column < SIDE; column++)
			if (pixels[row * SIDE + column] >= 8) {
				if (row < *top)
					*top = row;
				*bottom = row;
			}
}

int main(void)
{
	CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 13, NULL);
	const double fractions[] = { 0.1, 0.25, 0.5, 0.75, 0.9, 0.99 };
	const struct { int flipped; double scale; } ways[] = { { 0, 1 }, { 1, 1 }, { 0, 2 }, { 1, 2 } };

	for (int way = 0; way < 4; way++) {
		int top, bottom, nextTop, nextBottom;
		rows(font, 24, ways[way].flipped, ways[way].scale, &top, &bottom);
		rows(font, 25, ways[way].flipped, ways[way].scale, &nextTop, &nextBottom);
		if (bottom < 0 || nextBottom != bottom - 1 || nextTop != top - 1) {
			fprintf(stderr, "FAIL way %d: rows %d..%d at 24, %d..%d at 25\n",
					way, top, bottom, nextTop, nextBottom);
			failures++;
		}
		for (int i = 0; i < 6; i++) {
			int t, b;
			rows(font, 24 + fractions[i], ways[way].flipped, ways[way].scale, &t, &b);
			if (t != top || b != bottom) {
				fprintf(stderr, "FAIL way %d at 24 + %g: rows %d..%d, not %d..%d\n",
						way, fractions[i], t, b, top, bottom);
				failures++;
			}
		}
		/* Within rounding error of the next row it is the next row. */
		int t, b;
		rows(font, 25 - 1e-9, ways[way].flipped, ways[way].scale, &t, &b);
		if (t != nextTop || b != nextBottom) {
			fprintf(stderr, "FAIL way %d just below 25: rows %d..%d\n", way, t, b);
			failures++;
		}
	}
	CFRelease(font);

	if (failures == 0)
		puts("PASS");
	return failures != 0;
}
