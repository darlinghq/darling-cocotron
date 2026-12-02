/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSButton imageHugsTitle] (macOS 10.12) is stored, copied with the cell, and decides where the image of a
 * button with an image to the left or to the right of its title goes when the button is wider than both:
 * NO (the default) puts the image at the button's edge, YES puts the image next to the title and places the
 * two as a group the way the title is aligned (left, centered or right). The layout was measured on macOS 26.7.3
 * (the same program, run there, passes every check below); macOS 10.14.4 draws image and title the same with
 * and without the flag. Other image positions are not changed.
 *
 * No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what, double got)
{
	printf("%s %s (%g)\n", ok ? "PASS" : "FAIL", what, got);
	if (!ok)
		failures++;
}

static NSImage *redImage(void)
{
	NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease];
	[image lockFocus];
	[[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1] setFill];
	NSRectFill(NSMakeRect(0, 0, 16, 16));
	[image unlockFocus];
	return image;
}

// Horizontal extent in points of the red image and of the black title ink of a 200 x 30 unbordered button.
typedef struct { double imageMin, imageMax, inkMin, inkMax; } Extents;

static Extents draw(BOOL hugs, NSCellImagePosition position, NSTextAlignment align)
{
	NSButton *button = [[[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 30)] autorelease];
	[button setBordered:NO];
	[button setImage:redImage()];
	[button setImagePosition:position];
	[button setAttributedTitle:[[[NSAttributedString alloc] initWithString:@"Hello"
		attributes:@{NSForegroundColorAttributeName: [NSColor blackColor], NSFontAttributeName: [NSFont systemFontOfSize:13]}] autorelease]];
	[button setAlignment:align];
	[button setImageHugsTitle:hugs];

	NSBitmapImageRep *rep = [button bitmapImageRepForCachingDisplayInRect:[button bounds]];
	[button cacheDisplayInRect:[button bounds] toBitmapImageRep:rep];
	double scale = [rep pixelsWide] / 200.0;
	Extents e = {1e9, -1, 1e9, -1};
	for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
		for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
			NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
			if ([c alphaComponent] < 0.5)
				continue;
			double px = x / scale;
			if ([c redComponent] > 0.8 && [c greenComponent] < 0.3 && [c blueComponent] < 0.3) {
				if (px < e.imageMin) e.imageMin = px;
				if (px > e.imageMax) e.imageMax = px;
			} else if ([c redComponent] < 0.4 && [c greenComponent] < 0.4 && [c blueComponent] < 0.4) {
				if (px < e.inkMin) e.inkMin = px;
				if (px > e.inkMax) e.inkMax = px;
			}
		}
	return e;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];

		NSButton *button = [[[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)] autorelease];
		expect(![button imageHugsTitle], "imageHugsTitle is NO by default", [button imageHugsTitle]);
		[button setImageHugsTitle:YES];
		expect([button imageHugsTitle], "setImageHugsTitle:YES is read back", [button imageHugsTitle]);
		expect([(NSButtonCell *) [button cell] imageHugsTitle], "the cell holds the flag", 1);
		NSButtonCell *copy = [[[button cell] copy] autorelease];
		expect([copy imageHugsTitle], "a copied cell keeps the flag", [copy imageHugsTitle]);
		[button setImageHugsTitle:NO];
		expect(![button imageHugsTitle], "setImageHugsTitle:NO is read back", [button imageHugsTitle]);

		Extents edge = draw(NO, NSImageLeft, NSTextAlignmentCenter);
		expect(edge.imageMin < 6, "left: the image is at the button's left edge by default", edge.imageMin);
		Extents hug = draw(YES, NSImageLeft, NSTextAlignmentCenter);
		double gap = hug.inkMin - hug.imageMax;
		expect(gap > 0 && gap < 10, "left: the title starts right after the hugging image", gap);
		double leftMargin = hug.imageMin, rightMargin = 200 - hug.inkMax;
		expect(fabs(leftMargin - rightMargin) < 6, "left: the image and the title are centered as a group",
		       leftMargin - rightMargin);
		expect(hug.imageMin > 40, "left: the hugging image moved away from the edge", hug.imageMin);

		edge = draw(NO, NSImageRight, NSTextAlignmentCenter);
		expect(edge.imageMax > 193, "right: the image is at the button's right edge by default", edge.imageMax);
		hug = draw(YES, NSImageRight, NSTextAlignmentCenter);
		gap = hug.imageMin - hug.inkMax;
		expect(gap > 0 && gap < 10, "right: the image starts right after the hugging title", gap);
		leftMargin = hug.inkMin; rightMargin = 200 - hug.imageMax;
		expect(fabs(leftMargin - rightMargin) < 6, "right: the title and the image are centered as a group",
		       leftMargin - rightMargin);

		Extents above = draw(NO, NSImageAbove, NSTextAlignmentCenter), aboveHug = draw(YES, NSImageAbove, NSTextAlignmentCenter);
		expect(fabs(above.imageMin - aboveHug.imageMin) < 0.5, "above: the flag changes nothing",
		       above.imageMin - aboveHug.imageMin);

		// The group follows the alignment of the title (macOS 26.7.3: image 0..15 and title 19..48 for a left aligned
		// button with the image on the left, image 151..166 and title 170..199 for a right aligned one).
		hug = draw(YES, NSImageLeft, NSTextAlignmentLeft);
		gap = hug.inkMin - hug.imageMax;
		expect(hug.imageMin < 6 && gap > 0 && gap < 10, "left, left aligned: the group is at the left edge", hug.imageMin);
		hug = draw(YES, NSImageLeft, NSTextAlignmentRight);
		gap = hug.inkMin - hug.imageMax;
		expect(hug.inkMax > 193 && gap > 0 && gap < 10, "left, right aligned: the group is at the right edge", hug.inkMax);
		hug = draw(YES, NSImageRight, NSTextAlignmentLeft);
		gap = hug.imageMin - hug.inkMax;
		expect(hug.inkMin < 6 && gap > 0 && gap < 10, "right, left aligned: the group is at the left edge", hug.inkMin);
		hug = draw(YES, NSImageRight, NSTextAlignmentRight);
		gap = hug.imageMin - hug.inkMax;
		expect(hug.imageMax > 193 && gap > 0 && gap < 10, "right, right aligned: the group is at the right edge", hug.imageMax);
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASS");
	return failures ? 1 : 0;
}
