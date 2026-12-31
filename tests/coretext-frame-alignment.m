/* Copyright (C) 2026 Lubos Dolezel
 *
 * Where CTFramesetter frames put their lines for each paragraph alignment.
 * The expectations hold on macOS 26.7.3.  No display needed. */
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); return 1; } } while (0)

static const CGFloat frameWidth = 70;

/* The pen position of each line against the one its alignment asks for. */
static BOOL placed(NSString *text, CTTextAlignment alignment, BOOL styled, CGFloat flush)
{
	CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
	CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierAlignment, sizeof(alignment), &alignment };
	CTParagraphStyleRef style = CTParagraphStyleCreate(&setting, 1);
	NSMutableDictionary *attributes = [@{ (id)kCTFontAttributeName : (__bridge id)font } mutableCopy];
	if (styled)
		attributes[(id)kCTParagraphStyleAttributeName] = (__bridge id)style;
	CFAttributedStringRef string = CFAttributedStringCreate(NULL, (__bridge CFStringRef)text,
								(__bridge CFDictionaryRef)attributes);
	CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString(string);
	CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, frameWidth, 200), NULL);
	CTFrameRef frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0), path, NULL);
	CFArrayRef lines = CTFrameGetLines(frame);
	BOOL ok = CFArrayGetCount(lines) > 0;
	for (CFIndex i = 0; i < CFArrayGetCount(lines); i++) {
		CTLineRef line = (CTLineRef)CFArrayGetValueAtIndex(lines, i);
		CGPoint origin;
		CTFrameGetLineOrigins(frame, CFRangeMake(i, 1), &origin);
		CGFloat width = CTLineGetTypographicBounds(line, NULL, NULL, NULL)
			- CTLineGetTrailingWhitespaceWidth(line);
		ok = ok && fabs(origin.x - (frameWidth - width) * flush) < 0.5;
	}
	CFRelease(frame);
	CGPathRelease(path);
	CFRelease(framesetter);
	CFRelease(string);
	CFRelease(style);
	CFRelease(font);
	return ok;
}

int main(void)
{
	@autoreleasepool {
		NSString *wrapped = @"aaaa bbbbbb cc";
		CHECK(placed(wrapped, kCTTextAlignmentLeft, YES, 0));
		CHECK(placed(wrapped, kCTTextAlignmentCenter, YES, 0.5));
		CHECK(placed(wrapped, kCTTextAlignmentRight, YES, 1));
		CHECK(placed(@"ab   ", kCTTextAlignmentRight, YES, 1));
		/* A line wider than the frame hangs out on both sides. */
		CHECK(placed(@"m", kCTTextAlignmentCenter, YES, 0.5));

		/* The natural alignment follows the direction of the paragraph. */
		NSString *hebrew = @"\u05e9\u05dc\u05d5\u05dd";
		CHECK(placed(hebrew, kCTTextAlignmentNatural, NO, 1));
		CHECK(placed(hebrew, kCTTextAlignmentLeft, YES, 0));
		CHECK(placed(@"abc", kCTTextAlignmentNatural, NO, 0));
	}
	puts("PASS");
	return 0;
}
