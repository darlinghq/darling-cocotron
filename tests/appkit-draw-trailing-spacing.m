// Copyright (C) 2026 Lubos Dolezel
//
// Text drawn into a rectangle starts at its top, and the line and paragraph spacing after the last line that fits counts neither for
// its height nor for whether it fits. The expected values derive from a plain line, so the test also runs on macOS.
//
// Build: clang -framework AppKit
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface NSStringDrawingContext (Named)
@property BOOL wantsBaselineOffset, wantsNumberOfLineFragments;
@property CGFloat firstBaselineOffset, baselineOffset;
@property NSInteger maximumNumberOfLines, numberOfLineFragments;
@end

enum { W = 300, H = 400 };
static NSStringDrawingOptions options = NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine;
static int failures;
static NSAttributedString *text;

static void start(NSString *string, CGFloat lineSpacing, CGFloat before, CGFloat after)
{
	NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
	[style setLineSpacing: lineSpacing];
	[style setParagraphSpacingBefore: before];
	[style setParagraphSpacing: after];
	[text release];
	text = [[NSAttributedString alloc] initWithString: string
	                                       attributes: @{ NSFontAttributeName: [NSFont fontWithName: @"Helvetica" size: 20],
		                                                  NSParagraphStyleAttributeName: style }];
}

// Where the ink of up to two lines starts, counted down from the top of a rectangle of that height; -1 without a line.
static void inkTops(CGFloat height, BOOL flipped, int tops[2])
{
	static unsigned char pixels[W * H * 4];
	memset(pixels, 0, sizeof(pixels));
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, space, kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	if (flipped) {
		CGContextTranslateCTM(context, 0, H);
		CGContextScaleCTM(context, 1, -1);
	}
	[NSGraphicsContext saveGraphicsState];
	[NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithGraphicsPort: context flipped: flipped]];
	[text drawWithRect: NSMakeRect(20, 100, 200, height) options: options];
	[NSGraphicsContext restoreGraphicsState];
	CGContextFlush(context);
	CGContextRelease(context);
	int top = flipped ? 100 : H - 100 - (int) height, count = 0;
	BOOL inside = NO;
	tops[0] = tops[1] = -1;
	for (int y = 0; y < H; y++) {
		BOOL ink = NO;
		for (int x = 0; x < W; x++)
			ink = ink || pixels[(y * W + x) * 4 + 3] > 60;
		if (ink && !inside && count < 2)
			tops[count++] = y - top;
		inside = ink;
	}
}

// second: how far the second line is below the first, or 0 when it does not fit.
static void expect(const char *name, CGFloat height, CGFloat bounds, int first, CGFloat second)
{
	NSRect rect = [text boundingRectWithSize: NSMakeSize(200, height) options: options];
	if (rect.origin.y != 0 || fabs(rect.size.height - bounds) > 0.01) {
		printf("FAIL: %s: bounds y %g height %g, expected 0 and %g\n", name, rect.origin.y, rect.size.height, bounds);
		failures++;
	}
	for (int flipped = 0; flipped < 2; flipped++) {
		int tops[2], wanted = second > 0 ? first + (int) second : -1;
		inkTops(height, flipped, tops);
		if (abs(tops[0] - first) > 1 || abs(tops[1] - wanted) > 1) {
			printf("FAIL: %s%s: lines at %d and %d, expected %d and %d\n", name, flipped ? ", flipped" : "", tops[0], tops[1], first, wanted);
			failures++;
		}
	}
}

// Drawn unflipped into a rectangle without a height, the text is above the origin and its last line ends there.
static void expectAboveOrigin(const char *name, CGFloat height, int first, CGFloat second)
{
	int tops[2], wanted = first - (int) height;
	inkTops(0, NO, tops);
	if (abs(tops[0] - wanted) > 1 || abs(tops[1] - wanted - (int) second) > 1) {
		printf("FAIL: %s, no height: lines at %d and %d, expected %d and %d\n", name, tops[0], tops[1], wanted, wanted + (int) second);
		failures++;
	}
}

// What a drawing context reports: the lines, and how far the last baseline is below the first.
static void expectReport(const char *name, CGFloat height, NSInteger maximum, NSInteger lines, CGFloat distance)
{
	NSStringDrawingContext *context = [[[NSStringDrawingContext alloc] init] autorelease];
	[context setWantsBaselineOffset: YES];
	[context setWantsNumberOfLineFragments: YES];
	[context setMaximumNumberOfLines: maximum];
	[text boundingRectWithSize: NSMakeSize(200, height) options: options context: context];
	CGFloat found = [context baselineOffset] - [context firstBaselineOffset];
	if ([context numberOfLineFragments] != lines || fabs(found - distance) > 0.01) {
		printf("FAIL: %s: reports %ld lines and baselines %g apart, expected %ld and %g\n", name, (long) [context numberOfLineFragments],
		       found, (long) lines, distance);
		failures++;
	}
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		int tops[2];
		start(@"HH", 0, 0, 0);
		CGFloat line = [text size].height;
		inkTops(150, YES, tops);
		int first = tops[0];
		if (first < 1 || first > 10) {
			printf("FAIL: a plain line starts at %d\n", first);
			failures++;
		}
		expect("one line", 150, line, first, 0);

		start(@"HH\nHH", 0, 0, 0);
		expect("two lines", 150, 2 * line, first, line);
		expect("two lines, room for one", line + 10, line, first, 0);
		start(@"HH\nHH", 0, 0, 9);
		expect("paragraph spacing", 150, 2 * line + 9, first, line + 9);
		expectAboveOrigin("paragraph spacing", 2 * line + 9, first, line + 9);
		expect("paragraph spacing, room for one", line + 10, line, first, 0);
		expect("paragraph spacing, room for one without it", line + 4, line, first, 0);
		start(@"HH\nHH", 0, 7, 0);
		expect("spacing before", 150, 2 * line + 7, first, line + 7);
		expect("spacing before, room for one", line + 10, line, first, 0);
		start(@"HH\nHH", 5, 0, 0);
		expect("line spacing", 150, 2 * line + 5, first, line + 5);
		expectAboveOrigin("line spacing", 2 * line + 5, first, line + 5);
		expect("line spacing, room for one", line + 10, line, first, 0);
		// With truncation macOS leaves out the spacing between these lines when it draws unflipped.
		options = NSStringDrawingUsesLineFragmentOrigin;
		start(@"HH\nHH\nHH", 5, 0, 9);
		expect("the second line fits without its spacing", 2 * line + 14 + 2, 2 * line + 14, first, line + 14);
		options |= NSStringDrawingTruncatesLastVisibleLine;

		// The spacing is that of the style of the paragraph's first character.
		NSMutableAttributedString *mixed = [[[NSMutableAttributedString alloc] initWithAttributedString: text] autorelease];
		[mixed removeAttribute: NSParagraphStyleAttributeName range: NSMakeRange(1, [mixed length] - 1)];
		[text release];
		text = [mixed copy];
		expect("style on the first letter only", 150, 3 * line + 14, first, line + 14);
		expect("style on the first letter only, room for one", line + 10, line, first, 0);

		// Wrapped lines, with one word on each.
		start(@"HHHHHHHHHH HHHHHHHHHH HHHHHHHHHH", 5, 0, 9);
		expect("wrapped", 150, 3 * line + 10, first, line + 5);
		expect("wrapped, room for two without the spacing", 2 * line + 5 + 2, 2 * line + 5, first, line + 5);

		start(@"HH\n", 0, 0, 0);
		expect("a newline at the end", 150, 2 * line, first, 0);
		expect("a newline at the end, room for one", line + 10, line, first, 0);
		start(@"HH\n", 5, 0, 9);
		expect("a newline at the end with spacing", 150, 2 * line + 14, first, 0);
		expect("a newline at the end with spacing, room for one", line + 20, line, first, 0);
		expectReport("a newline at the end with spacing", 150, 0, 2, line + 14);
		expectReport("a newline at the end with spacing, room for one", line + 20, 0, 1, 0);
		expectReport("a newline at the end with spacing, one line at most", 150, 1, 1, 0);
	}
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
