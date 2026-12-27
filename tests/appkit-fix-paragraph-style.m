// Copyright (C) 2026 Lubos Dolezel
//
// Each paragraph gets the paragraph style of its first character, in an attributed string that is asked for it and in a text storage
// after every edit. The expected values were observed on macOS 26, where the test runs too.
//
// Build: clang -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

static NSParagraphStyle *styleWithSpacing(int spacing)
{
	NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
	[style setLineSpacing: spacing];
	return style;
}

// The map of a string has a character for each of its own: the line spacing of the style, or '.' without one.
static NSMutableAttributedString *stringWithMap(NSString *string, const char *map)
{
	NSMutableAttributedString *result = [[[NSMutableAttributedString alloc] initWithString: string] autorelease];
	for (NSUInteger i = 0; i < [string length]; i++)
		if (map[i] != '.')
			[result addAttribute: NSParagraphStyleAttributeName value: styleWithSpacing(map[i] - '0') range: NSMakeRange(i, 1)];
	return result;
}

static void expect(const char *name, NSAttributedString *string, const char *expected)
{
	char found[32] = "";
	for (NSUInteger i = 0; i < [string length] && i < sizeof(found) - 1; i++) {
		NSParagraphStyle *style = [string attribute: NSParagraphStyleAttributeName atIndex: i effectiveRange: NULL];
		found[i] = style == nil ? '.' : '0' + (int) [style lineSpacing];
	}
	if (strcmp(found, expected) != 0) {
		printf("FAIL: %s: %s, expected %s\n", name, found, expected);
		failures++;
	}
}

static void expectFixed(const char *name, NSString *string, const char *map, NSUInteger location, NSUInteger length, const char *expected)
{
	NSMutableAttributedString *text = stringWithMap(string, map);
	[text fixParagraphStyleAttributeInRange: NSMakeRange(location, length)];
	expect(name, text, expected);
}

static void expectEdited(const char *name, void (^edit)(NSTextStorage *), const char *expected)
{
	NSTextStorage *storage = [[[NSTextStorage alloc] initWithString: @""] autorelease];
	[storage setAttributedString: stringWithMap(@"abcd\nefgh", "111112222")];
	edit(storage);
	expect(name, storage, expected);
}

// Counts how often its attributes are looked up.
@interface CountingString : NSMutableAttributedString {
	NSMutableAttributedString *_contents;
	@public NSUInteger lookups;
}
@end

@implementation CountingString
- (instancetype) initWithAttributedString: (NSAttributedString *) string
{
	if ((self = [super init]))
		_contents = [string mutableCopy];
	return self;
}
- (void) dealloc
{
	[_contents release];
	[super dealloc];
}
- (NSString *) string
{
	return [_contents string];
}
- (NSDictionary *) attributesAtIndex: (NSUInteger) index effectiveRange: (NSRangePointer) range
{
	lookups++;
	return [_contents attributesAtIndex: index effectiveRange: range];
}
- (void) replaceCharactersInRange: (NSRange) range withString: (NSString *) string
{
	[_contents replaceCharactersInRange: range withString: string];
}
- (void) setAttributes: (NSDictionary *) attributes range: (NSRange) range
{
	[_contents setAttributes: attributes range: range];
}
@end

// The work grows with the length of the text, also when many paragraphs of many runs share a style.
static void expectLinear(void)
{
	enum { paragraphs = 300 };
	NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] init] autorelease];
	for (int i = 0; i < paragraphs; i++)
		[text appendAttributedString: [[[NSAttributedString alloc] initWithString: @"abcd\n"] autorelease]];
	[text addAttribute: NSParagraphStyleAttributeName value: styleWithSpacing(1) range: NSMakeRange(0, [text length])];
	for (NSUInteger i = 0; i < [text length]; i += 2)
		[text addAttribute: NSUnderlineStyleAttributeName value: [NSNumber numberWithInt: 1] range: NSMakeRange(i, 1)];
	CountingString *counting = [[[CountingString alloc] initWithAttributedString: text] autorelease];
	[counting fixParagraphStyleAttributeInRange: NSMakeRange(0, [counting length])];
	if (counting->lookups > 10 * [text length]) {
		printf("FAIL: %lu attribute lookups for %lu characters\n", (unsigned long) counting->lookups, (unsigned long) [text length]);
		failures++;
	}
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		NSString *two = @"abcd\nefgh";
		expectFixed("whole string", two, "123412345", 0, 9, "111112222");
		expectFixed("first characters without a style", two, ".1122.333", 0, 9, ".........");
		expectFixed("inside a paragraph", two, "123412345", 2, 1, "122222345");
		expectFixed("inside a paragraph, no length", two, "123412345", 2, 0, "122222345");
		expectFixed("a newline", two, "123412345", 4, 1, "123442345");
		expectFixed("start of the string, no length", two, "123412345", 0, 0, "123412345");
		expectFixed("start of a paragraph, no length", two, "123412345", 5, 0, "123412345");
		expectFixed("start of a paragraph", two, "123412345", 5, 1, "123412222");
		expectFixed("parts of two paragraphs", two, "123412345", 3, 3, "123332222");
		expectFixed("end of the string", two, "123412345", 9, 0, "123412345");
		expectFixed("past the end", two, "123412345", 7, 5, "123412333");
		expectFixed("empty string", @"", "", 0, 0, "");
		expectFixed("empty paragraphs", @"\n\nab", "1234", 0, 4, "1233");
		expectFixed("carriage return and newline", @"ab\r\ncd", "123456", 0, 6, "111155");

		const struct { unichar character; BOOL ends; } separators[] = {
			{ '\r', YES }, { 0x2029, YES }, { '\v', NO }, { '\f', NO }, { 0x85, NO }, { 0x2028, NO },
		};
		for (size_t i = 0; i < sizeof(separators) / sizeof(separators[0]); i++) {
			char name[32];
			snprintf(name, sizeof(name), "separator U+%04X", separators[i].character);
			expectFixed(name, [NSString stringWithFormat: @"ab%Ccd", separators[i].character], "12345", 0, 5,
			            separators[i].ends ? "11144" : "11111");
		}

		expectLinear();

		NSString *const style = NSParagraphStyleAttributeName;
		expectEdited("text set", ^(NSTextStorage *s) { [s setAttributedString: stringWithMap(@"abcd\nefgh", "123412345")]; }, "111112222");
		expectEdited("text inserted", ^(NSTextStorage *s) { [s replaceCharactersInRange: NSMakeRange(2, 0) withString: @"x"]; }, "1111112222");
		expectEdited("style of a middle letter", ^(NSTextStorage *s) { [s addAttribute: style value: styleWithSpacing(7) range: NSMakeRange(2, 1)]; }, "111112222");
		expectEdited("style of the first letter", ^(NSTextStorage *s) { [s addAttribute: style value: styleWithSpacing(7) range: NSMakeRange(0, 1)]; }, "777772222");
		expectEdited("style across a newline", ^(NSTextStorage *s) { [s addAttribute: style value: styleWithSpacing(7) range: NSMakeRange(3, 4)]; }, "111117777");
		expectEdited("paragraphs joined", ^(NSTextStorage *s) { [s deleteCharactersInRange: NSMakeRange(4, 1)]; }, "11111111");
		expectEdited("style of the first letter removed", ^(NSTextStorage *s) { [s removeAttribute: style range: NSMakeRange(0, 1)]; }, "....." "2222");
	}
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
