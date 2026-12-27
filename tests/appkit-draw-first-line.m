// Copyright (C) 2026 Lubos Dolezel
//
// Without NSStringDrawingUsesLineFragmentOrigin only the first line of a text is measured and drawn, with its baseline at the
// origin of the rectangle. The expected values derive from plain lines of the same fonts, so the test also runs on macOS.
//
// Build: clang -framework AppKit
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 300, H = 400, ORIGIN = 200 };
// An attachment of a given height and place.
@interface SizedCell : NSTextAttachmentCell {
@public
	CGFloat y, height;
}
@end
@implementation SizedCell
- (NSSize) cellSize { return NSMakeSize(12, height); }
- (NSPoint) cellBaselineOffset { return NSMakePoint(0, y); }
- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view
{
	[[NSColor redColor] set];
	NSRectFill(frame);
}
- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view characterIndex: (NSUInteger) index
{
	[self drawWithFrame: frame inView: view];
}
- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view characterIndex: (NSUInteger) index layoutManager: (NSLayoutManager *) manager
{
	[self drawWithFrame: frame inView: view];
}
@end

static int failures;
static NSMutableAttributedString *text;

static BOOL near(CGFloat a, CGFloat b)
{
	return fabs(a - b) < 0.01;
}

static NSFont *helvetica(CGFloat size)
{
	return [NSFont fontWithName: @"Helvetica" size: size];
}

static CGFloat depth(CGFloat size)
{
	NSLayoutManager *manager = [[[NSLayoutManager alloc] init] autorelease];
	return [manager defaultLineHeightForFont: helvetica(size)] - [manager defaultBaselineOffsetForFont: helvetica(size)];
}

static void start(NSString *string)
{
	[text release];
	text = [[NSMutableAttributedString alloc] initWithString: string attributes: @{ NSFontAttributeName: helvetica(20) }];
}

static void shift(CGFloat offset, NSUInteger location, NSUInteger length)
{
	[text addAttribute: NSBaselineOffsetAttributeName value: @(offset) range: NSMakeRange(location, length)];
}

static void attach(CGFloat y, CGFloat height)
{
	NSTextAttachment *attachment = [[[NSTextAttachment alloc] init] autorelease];
	SizedCell *cell = [[[SizedCell alloc] initTextCell: @""] autorelease];
	cell->y = y;
	cell->height = height;
	[attachment setAttachmentCell: cell];
	[text addAttribute: NSAttachmentAttributeName value: attachment range: NSMakeRange(0, 1)];
}

static void style(void (^change)(NSMutableParagraphStyle *))
{
	NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
	change(style);
	[text addAttribute: NSParagraphStyleAttributeName value: style range: NSMakeRange(0, [text length])];
}

// The rows that drawing colours, counted up from the origin: the top and the bottom of the ink. Zeros without ink.
static void inkRows(BOOL flipped, int *top, int *bottom)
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
	[text drawWithRect: NSMakeRect(20, ORIGIN, 200, 100) options: 0];
	[NSGraphicsContext restoreGraphicsState];
	CGContextFlush(context);
	CGContextRelease(context);
	*top = *bottom = 0;
	BOOL any = NO;
	for (int y = 0; y < H; y++) {
		for (int x = 0; x < W; x++) {
			if (pixels[(y * W + x) * 4 + 3] <= 60)
				continue;
			if (!any)
				*top = H - ORIGIN - y;
			*bottom = H - ORIGIN - y - 1;
			any = YES;
			break;
		}
	}
}

static void expect(const char *name, CGFloat below, CGFloat height, int top, int bottom)
{
	NSRect bounds = [text boundingRectWithSize: NSZeroSize options: 0];
	if (!near(bounds.origin.y, -below) || !near(bounds.size.height, height)) {
		printf("FAIL: %s: bounds y %g height %g, expected %g and %g\n", name, bounds.origin.y, bounds.size.height, -below, height);
		failures++;
	}
	for (int flipped = 0; flipped < 2; flipped++) {
		int inkTop, inkBottom;
		inkRows(flipped, &inkTop, &inkBottom);
		if (abs(inkTop - top) > 1 || abs(inkBottom - bottom) > 1) {
			printf("FAIL: %s%s: ink from %d to %d, expected %d to %d\n", name, flipped ? ", flipped" : "", inkTop, inkBottom, top, bottom);
			failures++;
		}
	}
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		start(@"HH");
		CGFloat height = [text size].height, below = depth(20), width = [text size].width;
		int top, bottom, largeTop, largeBottom;
		inkRows(NO, &top, &bottom);
		if (top < 10 || bottom != 0) {
			printf("FAIL: the letters of a plain line go from %d to %d\n", top, bottom);
			failures++;
		}
		expect("one line", below, height, top, bottom);

		start(@"HH\nHHHH");
		expect("two paragraphs", below, height, top, bottom);
		if (!near([text boundingRectWithSize: NSZeroSize options: 0].size.width, width)) {
			printf("FAIL: the second paragraph counts for the width\n");
			failures++;
		}
		NSSize size = [[text string] sizeWithAttributes: @{ NSFontAttributeName: helvetica(20) }];
		if (!near(size.height, 2 * height) || !near(size.width, [text size].width)) {
			printf("FAIL: -sizeWithAttributes: answers %g x %g for two lines\n", size.width, size.height);
			failures++;
		}
		start(@"HH\u2028HHHH");
		expect("a line separator", below, height, top, bottom);
		start(@"HH\n");
		expect("a newline at the end", below, height, top, bottom);
		start(@"\nHH");
		expect("a newline at the start", 0, 0, 0, 0);

		start([NSString stringWithFormat: @"HH%CHH", (unichar) 0x0C]);
		expect("a form feed", below, height, top, bottom);
		start(@"");
		if ([text boundingRectWithSize: NSZeroSize options: 0].size.height < 10) {
			printf("FAIL: an empty string has no height\n");
			failures++;
		}

		start(@"HH");
		shift(-6, 0, 2);
		expect("lowered", below + 6, height + 6, top - 6, bottom - 6);
		start(@"HH");
		shift(-6, 0, 1);
		expect("a lowered first character", below + 6, height + 6, top, bottom - 6);
		start(@"HH");
		shift(6, 0, 2);
		expect("raised", below, height + 6, top + 6, bottom + 6);
		start(@"\uFFFCH");
		attach(0, 40);
		expect("a tall attachment first", below, 40 + below, 40, 0);
		start(@"\uFFFCH");
		attach(-4, 12);
		expect("a lowered attachment first", below, height, top, -4);
		start(@"\uFFFCH");
		attach(-10, 40);
		expect("a tall and lowered attachment first", 10, 40, 30, -10);

		start(@"\u05E9\u05DC\u05D5\u05DD abc");
		style(^(NSMutableParagraphStyle *style) {
			[style setBaseWritingDirection: NSWritingDirectionRightToLeft];
		});
		if (!near([text boundingRectWithSize: NSZeroSize options: 0].size.width, [text size].width)) {
			printf("FAIL: width %g of a right to left line, expected %g\n", [text boundingRectWithSize: NSZeroSize options: 0].size.width,
			       [text size].width);
			failures++;
		}

		start(@"HH\nHH");
		style(^(NSMutableParagraphStyle *style) {
			[style setLineSpacing: 5];
			[style setParagraphSpacing: 9];
			[style setParagraphSpacingBefore: 7];
		});
		expect("spacing", below, height, top, bottom);

		start(@"H");
		[text addAttribute: NSFontAttributeName value: helvetica(36) range: NSMakeRange(0, 1)];
		CGFloat largeHeight = [text size].height, largeBelow = depth(36);
		inkRows(NO, &largeTop, &largeBottom);
		start(@"HH\nH");
		[text addAttribute: NSFontAttributeName value: helvetica(36) range: NSMakeRange(1, 1)];
		expect("a larger second character", largeBelow, largeHeight, largeTop, largeBottom);
		start(@"HH\nH");
		[text addAttribute: NSFontAttributeName value: helvetica(36) range: NSMakeRange(3, 1)];
		expect("a larger second paragraph", below, height, top, bottom);
	}
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
