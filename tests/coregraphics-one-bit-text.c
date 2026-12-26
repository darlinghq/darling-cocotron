// Copyright (C) 2026 Lubos Dolezel
//
// Text drawn with antialiasing off keeps the thin strokes of small glyphs: "t" and "f" have a crossbar, a row wider than their
// stem, from 9 points up, as observed black-box on Mac OS X 10.14.4 (i386) with Helvetica, Geneva, Monaco and Lucida Grande.
// The glyphs' shapes are not compared.
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
	static unsigned char pixels[32 * 32];
	CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
	CGContextRef context = CGBitmapContextCreate(pixels, 32, 32, 8, 32, gray, kCGImageAlphaNone);
	CGFontRef font = CGFontCreateWithFontName(CFSTR("Helvetica"));
	int failures = 0;

	if (!context || !font) {
		printf("FAIL no context or font\n");
		return 1;
	}
	CGContextSetShouldAntialias(context, false);
	CGContextSetShouldSmoothFonts(context, false);
	CGContextSetFont(context, font);
	for (int size = 9; size <= 14; size++) {
		CGContextSetFontSize(context, size);
		for (const char *c = "tf"; *c; c++) {
			const char name[2] = { *c, 0 };
			CFStringRef glyphName = CFStringCreateWithCString(NULL, name, kCFStringEncodingASCII);
			CGGlyph glyph = CGFontGetGlyphWithGlyphName(font, glyphName);
			CFRelease(glyphName);
			if (!glyph) {
				printf("FAIL no glyph for %c\n", *c);
				return 1;
			}
			memset(pixels, 255, sizeof(pixels));
			CGContextSetGrayFillColor(context, 0, 1);
			CGContextShowGlyphsAtPoint(context, 8, 8, &glyph, 1);
			int first = -1, last = -1, widest = 0;
			for (int y = 0; y < 32; y++)
				if (memchr(pixels + y * 32, 0, 32)) {
					if (first < 0)
						first = y;
					last = y;
				}
			// the widest of the rows in the upper two thirds of the glyph
			for (int y = first; y >= 0 && y < first + (last - first + 1) * 2 / 3; y++) {
				int ink = 0;
				for (int x = 0; x < 32; x++)
					ink += pixels[y * 32 + x] == 0;
				if (ink > widest)
					widest = ink;
			}
			if (widest < 2) {
				printf("FAIL %c at %d points: no crossbar (widest row %d)\n", *c, size, widest);
				failures++;
			}
		}
	}
	printf(failures ? "FAILED: %d\n" : "PASSED\n", failures);
	return failures != 0;
}
