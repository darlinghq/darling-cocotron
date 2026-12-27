/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The system font's advances carry the tracking that the Human Interface Guidelines list for macOS; another font's do
 * not. Everything here holds on macOS too.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

// The difference between a font's advance of "o" and the advance in its glyph data, in points.
static double trackingOf(NSFont *font)
{
	UniChar character = 'o';
	CGGlyph glyph = 0;
	CGSize advance = CGSizeZero;
	int units = 0;
	CTFontGetGlyphsForCharacters((CTFontRef) font, &character, &glyph, 1);
	CTFontGetAdvancesForGlyphs((CTFontRef) font, kCTFontOrientationDefault, &glyph, &advance, 1);
	CGFontRef graphicsFont = CTFontCopyGraphicsFont((CTFontRef) font, NULL);
	CGFontGetGlyphAdvances(graphicsFont, &glyph, 1, &units);
	double raw = (double) units * [font pointSize] / CGFontGetUnitsPerEm(graphicsFont);
	CGFontRelease(graphicsFont);
	return advance.width - raw;
}

static double widthOf(NSFont *font, NSNumber *kern)
{
	NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithObject: font forKey: NSFontAttributeName];
	if (kern != nil)
		[attributes setObject: kern forKey: NSKernAttributeName];
	NSAttributedString *attributed =
	        [[[NSAttributedString alloc] initWithString: @"oooooooooo" attributes: attributes] autorelease];
	CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) attributed);
	double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
	CFRelease(line);
	return width;
}

// The advance of "o" as CTFontGetAdvancesForGlyphs gives it.
static double advanceOfO(NSFont *font)
{
	UniChar character = 'o';
	CGGlyph glyph = 0;
	CGSize advance = CGSizeZero;
	CTFontGetGlyphsForCharacters((CTFontRef) font, &character, &glyph, 1);
	CTFontGetAdvancesForGlyphs((CTFontRef) font, kCTFontOrientationDefault, &glyph, &advance, 1);
	return advance.width;
}

int main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	// point size and points
	const double expected[][2] = {{6, 0.24},   {11, 0.06},  {12, 0},    {12.5, -0.04}, {13, -0.08},
	                              {17, -0.43}, {20, -0.45}, {26, 0.22}, {80, 0},       {100, 0}};

	for (size_t i = 0; i < sizeof(expected) / sizeof(expected[0]); i++) {
		double size = expected[i][0];
		NSFont *font = [NSFont systemFontOfSize: size];
		double wanted = expected[i][1];
		double got = trackingOf(font);
		// the listed values are rounded to a hundredth of a point
		if (fabs(got - wanted) > 0.01) {
			printf("FAIL: %g points: tracking %.4f, expected %.4f\n", size, got, wanted);
			failures++;
		}
		// A line is as wide as its advances; kerning switched off leaves the tracking in.
		if (fabs(widthOf(font, nil) - 10 * advanceOfO(font)) > 0.01 ||
		    fabs(widthOf(font, [NSNumber numberWithInt: 0]) - widthOf(font, nil)) > 0.01) {
			printf("FAIL: %g points: line %.3f, kern 0 %.3f, advances %.3f\n", size, widthOf(font, nil),
			       widthOf(font, [NSNumber numberWithInt: 0]), 10 * advanceOfO(font));
			failures++;
		}
	}
	if (fabs(trackingOf([NSFont fontWithName: @"Helvetica" size: 17])) > 0.001) {
		printf("FAIL: Helvetica has tracking\n");
		failures++;
	}

	[pool drain];
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
