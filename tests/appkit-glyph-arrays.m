/*
 * NSGlyph is a 32-bit type on every architecture. Programs hold glyphs in arrays of it, so everything that fills or
 * reads such an array has to step by four bytes, and must leave what follows the array alone.
 *
 * Build: clang -framework Foundation -framework AppKit -o appkit-glyph-arrays appkit-glyph-arrays.m
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(name, ...) do { \
	if (__VA_ARGS__) printf("ok   %s\n", name); \
	else { printf("FAIL %s\n", name); failures++; } \
} while (0)

enum { kGuard = 0x5a5a5a5a, kSize = 32 };

static void fill(uint32_t *array) {
	for (int i = 0; i < kSize; i++)
		array[i] = kGuard;
}

// Nothing was written from the given element on.
static BOOL intact(const uint32_t *array, int from) {
	for (int i = from; i < kSize; i++)
		if (array[i] != kGuard)
			return NO;
	return YES;
}

@interface Storage : NSObject <NSGlyphStorage> {
@public
	NSAttributedString *text;
	uint32_t glyphs[kSize];
	NSUInteger count;
}
@end

@implementation Storage
- (NSUInteger) layoutOptions { return 0; }
- (NSAttributedString *) attributedString { return text; }
- (void) insertGlyphs: (const NSGlyph *) inserted length: (NSUInteger) length
	forStartingGlyphAtIndex: (NSUInteger) glyphIndex characterIndex: (NSUInteger) characterIndex
{
	for (NSUInteger i = 0; i < length && glyphIndex + i < kSize; i++)
		glyphs[glyphIndex + i] = ((const uint32_t *) inserted)[i];
	count = glyphIndex + length;
}
- (void) setIntAttribute: (NSInteger) attribute value: (NSInteger) value forGlyphAtIndex: (NSUInteger) index {}
@end

int main(void) {
	@autoreleasepool {
		CHECK("NSGlyph has 32 bits", sizeof(NSGlyph) == 4);
		CHECK("NSNullGlyph", NSNullGlyph == 0);
		CHECK("NSControlGlyph", NSControlGlyph == 0x00FFFFFF);

		NSFont *font = [NSFont fontWithName: @"Helvetica" size: 100];
		NSString *string = @"AiW";
		unichar characters[3];
		CGGlyph expected[3];
		[string getCharacters: characters range: NSMakeRange(0, 3)];
		CTFontGetGlyphsForCharacters((CTFontRef) font, characters, expected, 3);
		CHECK("the font has three different glyphs", expected[0] != 0 && expected[0] != expected[1] &&
			expected[1] != expected[2] && expected[0] != expected[2]);

		NSAttributedString *text = [[[NSAttributedString alloc] initWithString: string
			attributes: @{ NSFontAttributeName: font }] autorelease];
		NSTextStorage *storage = [[[NSTextStorage alloc] initWithAttributedString: text] autorelease];
		NSLayoutManager *manager = [[[NSLayoutManager alloc] init] autorelease];
		NSTextContainer *container = [[[NSTextContainer alloc] initWithContainerSize: NSMakeSize(1000, 1000)] autorelease];
		[manager addTextContainer: container];
		[storage addLayoutManager: manager];
		[manager glyphRangeForTextContainer: container];

		// Glyphs out. The layout manager may end them with a null glyph.
		uint32_t glyphs[kSize];
		fill(glyphs);
		NSUInteger count = [manager getGlyphs: (NSGlyph *) glyphs range: NSMakeRange(0, 3)];
		CHECK("getGlyphs:range: count", count == 3);
		CHECK("getGlyphs:range: glyphs", glyphs[0] == expected[0] && glyphs[1] == expected[1] && glyphs[2] == expected[2]);
		CHECK("getGlyphs:range: writes nothing behind them", (glyphs[3] == kGuard || glyphs[3] == 0) && intact(glyphs, 4));

		fill(glyphs);
		NSUInteger indexes[4] = { 9, 9, 9, 9 };
		count = [manager getGlyphsInRange: NSMakeRange(1, 2) glyphs: (NSGlyph *) glyphs characterIndexes: indexes
			glyphInscriptions: NULL elasticBits: NULL];
		CHECK("getGlyphsInRange: count", count == 2);
		CHECK("getGlyphsInRange: glyphs", glyphs[0] == expected[1] && glyphs[1] == expected[2]);
		CHECK("getGlyphsInRange: writes nothing behind them", (glyphs[2] == kGuard || glyphs[2] == 0) && intact(glyphs, 3));
		CHECK("getGlyphsInRange: character indexes", indexes[0] == 1 && indexes[1] == 2);

		// Glyphs to an object that stores them.
		Storage *glyphStorage = [[[Storage alloc] init] autorelease];
		glyphStorage->text = text;
		fill(glyphStorage->glyphs);
		NSUInteger glyphIndex = 0, characterIndex = 0;
		[[NSGlyphGenerator sharedGlyphGenerator] generateGlyphsForGlyphStorage: glyphStorage desiredNumberOfCharacters: 3
			glyphIndex: &glyphIndex characterIndex: &characterIndex];
		CHECK("insertGlyphs: count", glyphStorage->count == 3 && glyphIndex == 3 && characterIndex == 3);
		CHECK("insertGlyphs: glyphs", glyphStorage->glyphs[0] == expected[0] && glyphStorage->glyphs[1] == expected[1] &&
			glyphStorage->glyphs[2] == expected[2]);

		// Glyphs in.
		uint32_t given[kSize];
		fill(given);
		for (int i = 0; i < 3; i++)
			given[i] = expected[i];
		CGSize advances[3];
		CTFontGetAdvancesForGlyphs((CTFontRef) font, kCTFontOrientationHorizontal, expected, advances, 3);
		NSSize advancements[4];
		memset(advancements, 0, sizeof(advancements));
		advancements[3].width = -7;
		[font getAdvancements: advancements forGlyphs: (const NSGlyph *) given count: 3];
		CHECK("getAdvancements:forGlyphs:count:", fabs(advancements[0].width - advances[0].width) < 0.01 &&
			fabs(advancements[1].width - advances[1].width) < 0.01 &&
			fabs(advancements[2].width - advances[2].width) < 0.01 && advancements[3].width == -7);

		CGFloat widest = 0;
		NSInteger elements = 0;
		for (int i = 0; i < 3; i++) {
			NSBezierPath *one = [NSBezierPath bezierPath];
			[one moveToPoint: NSZeroPoint];
			[one appendBezierPathWithGlyphs: (NSGlyph *) &given[i] count: 1 inFont: font];
			widest = MAX(widest, NSMaxX([one bounds]));
			elements += [one elementCount];
		}
		CHECK("the glyphs have outlines", widest > 60 && elements > 20);
		NSBezierPath *path = [NSBezierPath bezierPath];
		[path moveToPoint: NSZeroPoint];
		[path appendBezierPathWithGlyphs: (NSGlyph *) given count: 3 inFont: font];
		NSBezierPath *single = [NSBezierPath bezierPath];
		[single moveToPoint: NSZeroPoint];
		for (int i = 0; i < 3; i++)
			[single appendBezierPathWithGlyphs: (NSGlyph *) &given[i] count: 1 inFont: font];
		CHECK("appendBezierPathWithGlyphs:count:inFont:", [path elementCount] == [single elementCount] &&
			NSEqualRects([path bounds], [single bounds]));

		// 5 is NSNativeShortGlyphPacking in the macOS SDK; macOS packs nothing for another value.
		CGGlyph packed[8];
		memset(packed, 0x5a, sizeof(packed));
		NSConvertGlyphsToPackedGlyphs((NSGlyph *) given, 3, (NSMultibyteGlyphPacking) 5, (char *) packed);
		CHECK("NSConvertGlyphsToPackedGlyphs", packed[0] == expected[0] && packed[1] == expected[1] &&
			packed[2] == expected[2] && packed[4] == 0x5a5a);
	}
	printf("%d failure(s)\n", failures);
	return failures != 0;
}
