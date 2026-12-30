// Copyright (C) 2026 Lubos Dolezel
//
// Text drawn with antialiasing off stands on whole pixels: a glyph looks the same at every fraction of a pixel, and the
// fraction is dropped, not rounded. So a stem has the same width in every letter of a line.
// Seen on macOS 26.7.3 with Helvetica, Geneva, Monaco, Lucida Grande and Times at 9 to 18 points.
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <string.h>

enum { width = 60, height = 40 };

static void draw(unsigned char *pixels, CGFontRef font, CGGlyph glyph, double size, double x, double y, bool subpixel,
                 bool quantize)
{
	CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
	memset(pixels, 0xff, width * height);
	CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width, gray, kCGImageAlphaNone);
	CGContextSetShouldAntialias(context, false);
	CGContextSetShouldSmoothFonts(context, false);
	CGContextSetShouldSubpixelPositionFonts(context, subpixel);
	CGContextSetShouldSubpixelQuantizeFonts(context, quantize);
	CGContextSetGrayFillColor(context, 0, 1);
	CGContextSetFont(context, font);
	CGContextSetFontSize(context, size);
	CGPoint origin = CGPointMake(x, y);
	CGContextShowGlyphsAtPositions(context, &glyph, &origin, 1);
	CGContextRelease(context);
	CGColorSpaceRelease(gray);
}

int main(void)
{
	static unsigned char whole[width * height], next[width * height], other[width * height];
	int failures = 0;
	const char *names[] = { "Helvetica", "Times-Roman" };

	for (int i = 0; i < 2; i++) {
		CFStringRef name = CFStringCreateWithCString(NULL, names[i], kCFStringEncodingASCII);
		CGFontRef font = CGFontCreateWithFontName(name);
		if (font == NULL) {
			printf("FAIL no font %s\n", names[i]);
			return 1;
		}
		CGGlyph glyph = CGFontGetGlyphWithGlyphName(font, CFSTR("n"));
		for (int size = 9; size <= 18; size += 3) {
			for (int settings = 0; settings < 4; settings++) {
				draw(whole, font, glyph, size, 10, 10, settings & 1, settings & 2);
				draw(next, font, glyph, size, 11, 10, settings & 1, settings & 2);
				if (memchr(whole, 0, sizeof(whole)) == NULL || memcmp(whole, next, sizeof(whole)) == 0) {
					printf("FAIL %s %d: nothing drawn or not moved\n", names[i], size);
					failures++;
				}
				for (int part = 1; part < 8; part++) {
					draw(other, font, glyph, size, 10 + part / 8.0, 10, settings & 1, settings & 2);
					if (memcmp(whole, other, sizeof(whole)) != 0) {
						printf("FAIL %s %d, settings %d: other pixels at %d/8 across\n", names[i], size, settings, part);
						failures++;
					}
				}
			}
		}
		CGFontRelease(font);
		CFRelease(name);
	}
	printf(failures ? "FAILED\n" : "PASS\n");
	return failures != 0;
}
