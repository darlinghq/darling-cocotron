/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The system font as a font of its own: its weights, its digits and what font lists say about it. Everything here
 * holds on macOS too.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(condition) \
	do { \
		if (!(condition)) { \
			printf("FAIL: line %d: %s\n", __LINE__, #condition); \
			failures++; \
		} \
	} while (0)

static CGFloat widthOf(NSString *string, NSFont *font)
{
	// The line's width: a string's size may round each advance at small sizes.
	NSAttributedString *attributed = [[[NSAttributedString alloc]
	        initWithString: string
	            attributes: [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName]] autorelease];
	CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) attributed);
	CGFloat width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
	CFRelease(line);
	return width;
}

int main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	NSString *text = @"The quick brown fox jumps over the lazy dog";

	for (int size = 9; size <= 36; size += 3) {
		NSFont *regular = [NSFont systemFontOfSize: size];
		NSFont *medium = [NSFont systemFontOfSize: size weight: NSFontWeightMedium];
		NSFont *bold = [NSFont boldSystemFontOfSize: size];

		CHECK([regular pointSize] == size);
		CHECK([regular ascender] == [medium ascender]);
		CHECK([regular ascender] == [bold ascender]);
		CHECK(widthOf(text, medium) > widthOf(text, regular));
		CHECK(widthOf(text, bold) > widthOf(text, medium));
		CHECK(([[NSFontManager sharedFontManager] traitsOfFont: bold] & NSBoldFontMask) != 0);
		CHECK(([[NSFontManager sharedFontManager] traitsOfFont: regular] & NSBoldFontMask) == 0);

		// A font made again from its descriptor measures the same.
		CHECK(widthOf(text, [NSFont fontWithDescriptor: [medium fontDescriptor] size: size]) == widthOf(text, medium));
		CHECK(widthOf(text, [NSFont fontWithDescriptor: [bold fontDescriptor] size: size]) == widthOf(text, bold));

		// Proportional digits in the system font, digits of one width in the font that asks for them.
		CHECK(widthOf(@"1111111111", regular) < widthOf(@"0000000000", regular));
		NSFont *tabular = [NSFont monospacedDigitSystemFontOfSize: size weight: NSFontWeightRegular];
		CHECK(fabs(widthOf(@"1111111111", tabular) - widthOf(@"0000000000", tabular)) < 0.01);
		CHECK(fabs(widthOf(@"8888888888", tabular) - widthOf(@"0000000000", tabular)) < 0.01);
		CHECK(widthOf(@"1111111111", [NSFont fontWithDescriptor: [tabular fontDescriptor] size: size]) ==
		      widthOf(@"1111111111", tabular));
		NSFont *tabularBold = [NSFont monospacedDigitSystemFontOfSize: size weight: NSFontWeightBold];
		CHECK(fabs(widthOf(@"1111111111", tabularBold) - widthOf(@"0000000000", tabularBold)) < 0.01);
		CHECK(widthOf(text, tabularBold) > widthOf(text, tabular));

		// Characters that the system font does not have are still drawn and measured.
		CHECK(widthOf(@"漢字", regular) > size);
	}

	CHECK([[[NSFont systemFontOfSize: 13] familyName] hasPrefix: @"."]);
	// A cell with text starts with the system font; a text view does not have to.
	NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @"a"] autorelease];
	CHECK([[[cell font] familyName] isEqualToString: [[NSFont systemFontOfSize: 13] familyName]]);
	CHECK([[cell font] pointSize] == 13);
	// Fixing attributes leaves an attachment in the system font, whatever characters that has.
	NSTextAttachment *attachment = [[[NSTextAttachment alloc] init] autorelease];
	NSMutableAttributedString *attached = [[[NSMutableAttributedString alloc]
	        initWithAttributedString: [NSAttributedString attributedStringWithAttachment: attachment]] autorelease];
	[attached addAttribute: NSFontAttributeName value: [NSFont systemFontOfSize: 20] range: NSMakeRange(0, 1)];
	[attached fixAttributesInRange: NSMakeRange(0, 1)];
	CHECK([[[attached attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL] fontName]
	        isEqualToString: [[NSFont systemFontOfSize: 20] fontName]]);

	// Nor is a face of the system font listed under another family's name.
	for (NSString *family in [[NSFontManager sharedFontManager] availableFontFamilies]) {
		CHECK(![family hasPrefix: @"."]);
		for (NSArray *member in [[NSFontManager sharedFontManager] availableMembersOfFontFamily: family])
			CHECK(![[member objectAtIndex: 0] hasPrefix: @"."]);
	}

	[pool drain];
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
