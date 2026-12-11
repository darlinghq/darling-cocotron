/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * CTRunDrawDecorations (private; called by Xcode and SwiftUI as (run, context, {0,0})): draws the underline and the
 * strikethrough of a run, from its attributes, and no glyphs. The geometry is the public CoreText one (underline at
 * CTFontGetUnderlinePosition with CTFontGetUnderlineThickness, strikethrough at half the x-height); the pixel
 * tolerances below allow for antialiasing. Not checked against macOS: dash lengths and the gap of a double line.
 */
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

CORETEXT_EXPORT void CTRunDrawDecorations(CTRunRef run, CGContextRef context, CFRange range);

static int failures;
static int gFromContext; /* makeRun: set kCTForegroundColorFromContextAttributeName */
#define CHECK(cond, ...) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); failures++; } } while (0)

enum { W = 400, H = 200, BaselineY = 100, LeftX = 20 };

static CGContextRef bitmap(void)
{
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, 0, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(cs);
	CGContextSetRGBFillColor(c, 0, 0, 0, 1);
	CGContextSetTextMatrix(c, CGAffineTransformMakeTranslation(LeftX, BaselineY));
	return c;
}

static const unsigned char *pixel(CGContextRef c, int x, int userY)
{
	return (const unsigned char *)CGBitmapContextGetData(c) + (size_t)(H - 1 - userY) * CGBitmapContextGetBytesPerRow(c) + x * 4;
}

/* A band is a run of user-space rows where more than `minInk` pixels are inked. */
typedef struct { int count; int low[8], high[8]; int minx, maxx, segments; } Bands;

static Bands bands(CGContextRef c, int minInk)
{
	Bands b = { 0, {0}, {0}, W, -1, 0 };
	int inBand = 0;
	for (int y = 0; y < H; y++) {
		int ink = 0;
		for (int x = 0; x < W; x++)
			if (pixel(c, x, y)[3] > 128) ink++;
		if (ink > minInk && !inBand && b.count < 8) { b.low[b.count] = y; inBand = 1; }
		if (ink <= minInk && inBand) { b.high[b.count++] = y - 1; inBand = 0; }
	}
	return b;
}

static void extent(CGContextRef c, int row, Bands *b)
{
	int inSegment = 0;
	b->minx = W; b->maxx = -1; b->segments = 0;
	for (int x = 0; x < W; x++) {
		int ink = pixel(c, x, row)[3] > 128;
		if (ink) { if (x < b->minx) b->minx = x; b->maxx = x; if (!inSegment) b->segments++; }
		inSegment = ink;
	}
}

static CTRunRef makeRun(CTFontRef font, CGColorRef color, long underline, CGColorRef underlineColor, long strike, CFArrayRef *keep)
{
	CFMutableDictionaryRef attrs = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CFDictionarySetValue(attrs, kCTFontAttributeName, font);
	if (color) CFDictionarySetValue(attrs, kCTForegroundColorAttributeName, color);
	if (gFromContext) CFDictionarySetValue(attrs, kCTForegroundColorFromContextAttributeName, kCFBooleanTrue);
	if (underline) { CFNumberRef n = CFNumberCreate(NULL, kCFNumberLongType, &underline); CFDictionarySetValue(attrs, kCTUnderlineStyleAttributeName, n); CFRelease(n); }
	if (underlineColor) CFDictionarySetValue(attrs, CFSTR("NSUnderlineColor"), underlineColor);
	if (strike) { CFNumberRef n = CFNumberCreate(NULL, kCFNumberLongType, &strike); CFDictionarySetValue(attrs, CFSTR("NSStrikethrough"), n); CFRelease(n); }
	CFAttributedStringRef s = CFAttributedStringCreate(NULL, CFSTR("HHHH"), attrs);
	CTLineRef line = CTLineCreateWithAttributedString(s);
	CFRelease(s);
	CFRelease(attrs);
	CFArrayRef runs = CTLineGetGlyphRuns(line);
	CHECK(CFArrayGetCount(runs) == 1, "expected one run, got %ld", (long)CFArrayGetCount(runs));
	*keep = (CFArrayRef)line;
	return (CTRunRef)CFArrayGetValueAtIndex(runs, 0);
}

static int near(int value, double expected, double tolerance) { return value >= expected - tolerance && value <= expected + tolerance; }

int main(void)
{
	CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 80, NULL);
	double pos = CTFontGetUnderlinePosition(font), thick = CTFontGetUnderlineThickness(font), xh = CTFontGetXHeight(font);
	printf("underline position %g thickness %g x-height %g\n", pos, thick, xh);
	CHECK(pos < 0 && thick > 2 && xh > 10, "the font has no usable metrics");
	CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1), blue = CGColorCreateGenericRGB(0, 0, 1, 1);
	CFArrayRef keep;
	Bands b;

	/* No decoration attribute: nothing is drawn (the glyphs are not drawn by this function either). */
	CGContextRef c = bitmap();
	CTRunRef run = makeRun(font, NULL, 0, NULL, 0, &keep);
	double width = CTRunGetTypographicBounds(run, CFRangeMake(0, 0), NULL, NULL, NULL);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	b = bands(c, 0);
	CHECK(b.count == 0, "undecorated run drew %d bands", b.count);
	CGContextRelease(c); CFRelease(keep);

	/* Single underline in its own colour: one band at the font's position and thickness, over the run's width. */
	c = bitmap();
	run = makeRun(font, NULL, 1, red, 0, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	b = bands(c, (int)width / 2);
	CHECK(b.count == 1, "single underline: %d bands", b.count);
	if (b.count == 1) {
		int mid = (b.low[0] + b.high[0]) / 2;
		CHECK(near(mid, BaselineY + pos, 1.5), "underline centre %d, expected %g", mid, BaselineY + pos);
		CHECK(near(b.high[0] - b.low[0] + 1, thick, 1.5), "underline height %d, expected %g", b.high[0] - b.low[0] + 1, thick);
		extent(c, mid, &b);
		CHECK(near(b.minx, LeftX, 1) && near(b.maxx, LeftX + width - 1, 1.5), "underline spans %d..%d, expected %d..%g", b.minx, b.maxx, LeftX, LeftX + width);
		const unsigned char *p = pixel(c, LeftX + (int)width / 2, mid);
		CHECK(p[0] > 200 && p[1] < 60 && p[2] < 60, "underline colour %d %d %d, expected red", p[0], p[1], p[2]);
	}
	CGContextRelease(c); CFRelease(keep);

	/* Without its own colour the line takes the run's foreground colour. */
	c = bitmap();
	run = makeRun(font, blue, 1, NULL, 0, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	{ const unsigned char *p = pixel(c, LeftX + (int)width / 2, BaselineY + (int)pos);
	  CHECK(p[2] > 200 && p[0] < 60 && p[1] < 60, "foreground-coloured underline %d %d %d, expected blue", p[0], p[1], p[2]); }
	CGContextRelease(c); CFRelease(keep);

	/* The context colour is used when the run asks for it (as CTRunDraw does), not the run's blue. */
	c = bitmap();
	CGContextSetRGBFillColor(c, 1, 0, 0, 1);
	gFromContext = 1;
	run = makeRun(font, blue, 1, NULL, 0, &keep);
	gFromContext = 0;
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	{ const unsigned char *p = pixel(c, LeftX + (int)width / 2, BaselineY + (int)pos);
	  CHECK(p[0] > 200 && p[2] < 60, "from-context underline %d %d %d, expected red", p[0], p[1], p[2]); }
	CGContextRelease(c); CFRelease(keep);

	/* Dashes use the fill colour like a solid line (the stroke colour is green here). */
	c = bitmap();
	CGContextSetRGBFillColor(c, 1, 0, 0, 1);
	CGContextSetRGBStrokeColor(c, 0, 1, 0, 1);
	run = makeRun(font, NULL, 1 | 0x200, NULL, 0, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	{ int red = 0, other = 0;
	  for (int x = 0; x < W; x++) { const unsigned char *p = pixel(c, x, BaselineY + (int)pos); if (p[3] > 128 && p[0] > 200 && p[1] < 60) red++; else if (p[3] > 128) other++; }
	  CHECK(red > 20 && other == 0, "dashed underline: %d red pixels, %d others", red, other); }
	CGContextRelease(c); CFRelease(keep);

	/* A line's own colour does not leak into the next line: a red underline, then a strikethrough without a colour
	 * of its own on a run without a foreground colour, is drawn in the context's black. */
	c = bitmap();
	run = makeRun(font, NULL, 1, red, 1, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	{ const unsigned char *u = pixel(c, LeftX + (int)width / 2, BaselineY + (int)pos);
	  const unsigned char *k = pixel(c, LeftX + (int)width / 2, BaselineY + (int)(xh / 2));
	  CHECK(u[0] > 200 && u[1] < 60 && u[2] < 60, "underline %d %d %d, expected red", u[0], u[1], u[2]);
	  CHECK(k[3] > 128 && k[0] < 60 && k[1] < 60 && k[2] < 60, "strikethrough %d %d %d, expected black", k[0], k[1], k[2]); }
	/* The text matrix applied to the lines does not leak to the caller: a rect filled afterwards sits at its own place. */
	CGContextFillRect(c, CGRectMake(10, 30, 20, 10));
	CHECK(pixel(c, 15, 35)[3] > 128, "rect filled after the call is not at its untranslated position");
	CHECK(pixel(c, 15 + LeftX, 35 + BaselineY)[3] == 0, "the text matrix leaked into the caller's CTM");
	CGContextRelease(c); CFRelease(keep);

	/* Thick: about twice the thickness. */
	c = bitmap();
	run = makeRun(font, NULL, 2, NULL, 0, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	b = bands(c, (int)width / 2);
	CHECK(b.count == 1 && near(b.high[0] - b.low[0] + 1, 2 * thick, 1.5), "thick underline: %d bands, height %d, expected %g", b.count, b.count ? b.high[0] - b.low[0] + 1 : 0, 2 * thick);
	CGContextRelease(c); CFRelease(keep);

	/* Double: two lines. */
	c = bitmap();
	run = makeRun(font, NULL, 9, NULL, 0, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	b = bands(c, (int)width / 2);
	CHECK(b.count == 2, "double underline: %d bands", b.count);
	CGContextRelease(c); CFRelease(keep);

	/* Dashed: the line is broken into several segments. */
	c = bitmap();
	run = makeRun(font, NULL, 1 | 0x200, NULL, 0, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	extent(c, BaselineY + (int)pos, &b);
	CHECK(b.segments > 3, "dashed underline has %d segments", b.segments);
	CGContextRelease(c); CFRelease(keep);

	/* Strikethrough crosses at half the x-height; no underline is drawn for it. */
	c = bitmap();
	run = makeRun(font, NULL, 0, NULL, 1, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	b = bands(c, (int)width / 2);
	CHECK(b.count == 1, "strikethrough: %d bands", b.count);
	if (b.count == 1)
		CHECK(near((b.low[0] + b.high[0]) / 2, BaselineY + xh / 2, 1.5), "strikethrough centre %d, expected %g", (b.low[0] + b.high[0]) / 2, BaselineY + xh / 2);
	CGContextRelease(c); CFRelease(keep);

	/* A range limits the span: glyphs 1 and 2 of 4. */
	c = bitmap();
	run = makeRun(font, NULL, 1, NULL, 0, &keep);
	CGPoint positions[4]; CGSize advances[4];
	CTRunGetPositions(run, CFRangeMake(0, 4), positions);
	CTRunGetAdvances(run, CFRangeMake(0, 4), advances);
	CTRunDrawDecorations(run, c, CFRangeMake(1, 2));
	extent(c, BaselineY + (int)pos, &b);
	CHECK(near(b.minx, LeftX + positions[1].x, 1) && near(b.maxx, LeftX + positions[2].x + advances[2].width - 1, 1.5),
	      "range underline spans %d..%d, expected %g..%g", b.minx, b.maxx, LeftX + positions[1].x, LeftX + positions[2].x + advances[2].width);
	CGContextRelease(c); CFRelease(keep);

	/* The text matrix moves the line; degenerate arguments draw nothing and do not crash. */
	c = bitmap();
	CGContextSetTextMatrix(c, CGAffineTransformMakeTranslation(LeftX + 50, BaselineY - 30));
	run = makeRun(font, NULL, 1, NULL, 0, &keep);
	CTRunDrawDecorations(run, c, CFRangeMake(0, 0));
	extent(c, BaselineY - 30 + (int)pos, &b);
	CHECK(near(b.minx, LeftX + 50, 1), "translated underline starts at %d", b.minx);
	CTRunDrawDecorations(NULL, c, CFRangeMake(0, 0));
	CTRunDrawDecorations(run, NULL, CFRangeMake(0, 0));
	CTRunDrawDecorations(run, c, CFRangeMake(99, 1));
	CGContextRelease(c); CFRelease(keep);

	CGColorRelease(red); CGColorRelease(blue); CFRelease(font);
	printf(failures ? "FAILED %d\n" : "PASS\n", failures);
	return failures != 0;
}
