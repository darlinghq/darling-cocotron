// CFLAGS: -framework Foundation -framework CoreGraphics -framework CoreText
// Text in an ordinary font takes emoji from the emoji font of the system: characters that are emoji by default, those that
// U+FE0F follows, and sequences (flags, keycaps, joined emoji, skin tones), each of which is one glyph. Symbols that are
// text by default stay text. Which font is taken is also in coretext-emoji-fallback. The expected values are those of macOS 26. In Darling it needs an emoji font with colour
// bitmaps and an outline font with U+2714: ctest gives it those of Darling's tests/src/with-test-fonts.sh.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(condition, what) do { if (!(condition)) { \
    printf("FAIL %s: %s\n", what, #condition); failures++; \
} } while (0)

static BOOL isColor(CTFontRef font) {
    return font != NULL && (CTFontGetSymbolicTraits(font) & kCTFontTraitColorGlyphs) != 0;
}

static CTLineRef createLine(CTFontRef font, NSString *text) {
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: (id) font forKey: (id) kCTFontAttributeName];
    NSAttributedString *string = [[NSAttributedString alloc] initWithString: text attributes: attributes];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) string);
    [string release];
    return line;
}

// How wide one emoji is.
static CGFloat emojiWidth;

static void checkText(CTFontRef base, const char *what, NSString *text, BOOL emoji) {
    CTFontRef font = CTFontCreateForString(base, (CFStringRef) text, CFRangeMake(0, [text length]));
    CHECK(isColor(font) == emoji, what);
    CHECK(font != NULL && CTFontGetSize(font) == CTFontGetSize(base), what);
    if (font != NULL)
        CFRelease(font);

    CTLineRef line = createLine(base, text);
    NSArray *runs = (NSArray *) CTLineGetGlyphRuns(line);
    CHECK([runs count] == 1, what);
    if ([runs count] == 1) {
        CTRunRef run = (CTRunRef) [runs objectAtIndex: 0];
        CTFontRef used = CFDictionaryGetValue(CTRunGetAttributes(run), kCTFontAttributeName);
        CHECK(isColor(used) == emoji, what);
        CHECK(CTRunGetGlyphCount(run) == 1, what);
        if (emoji)
            CHECK(fabs(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - emojiWidth) < 0.5, what);
    }
    CFRelease(line);
}

int main(void) {
    @autoreleasepool {
        CTFontRef base = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
        CTLineRef line = createLine(base, @"\U0001F600");
        emojiWidth = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        CFRelease(line);
        CHECK(emojiWidth >= 20 && emojiWidth <= 26, "width");

        checkText(base, "grinning face", @"\U0001F600", YES);
        checkText(base, "watch", @"\u231A", YES);
        checkText(base, "star", @"\u2B50", YES);
        checkText(base, "thermometer", @"\U0001F321", YES);
        checkText(base, "check mark", @"\u2714", NO);
        checkText(base, "check mark as emoji", @"\u2714\uFE0F", YES);
        checkText(base, "heart as emoji", @"\u2764\uFE0F", YES);
        checkText(base, "copyright", @"\u00A9", NO);
        checkText(base, "copyright as emoji", @"\u00A9\uFE0F", YES);
        checkText(base, "digit", @"1", NO);
        checkText(base, "keycap", @"1\uFE0F\u20E3", YES);
        checkText(base, "flag", @"\U0001F1E9\U0001F1EA", YES);
        checkText(base, "family", @"\U0001F468\u200D\U0001F469\u200D\U0001F467", YES);
        checkText(base, "skin tone", @"\U0001F44D\U0001F3FD", YES);
        checkText(base, "copyright as emoji", @"\u00A9\uFE0F", YES);
        checkText(base, "heart on fire", @"\u2764\uFE0F\u200D\U0001F525", YES);

        // Text style: no emoji where another font has the character.
        checkText(base, "check mark as text", @"\u2714\uFE0E", NO);

        // The same when the text is in the emoji font already.
        CTFontRef emoji = CTFontCreateForString(base, CFSTR("\U0001F600"), CFRangeMake(0, 2));
        checkText(emoji, "flag in the emoji font", @"\U0001F1E9\U0001F1EA", YES);
        checkText(emoji, "heart in the emoji font", @"\u2764\uFE0F", YES);
        checkText(emoji, "heart on fire in the emoji font", @"\u2764\uFE0F\u200D\U0001F525", YES);
        CFRelease(emoji);

        // Two flags are two glyphs.
        line = createLine(base, @"\U0001F1E9\U0001F1EA\U0001F1F7\U0001F1F4");
        CHECK(CTLineGetGlyphCount(line) == 2, "two flags");
        CHECK(fabs(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - 2 * emojiWidth) < 0.5, "two flags");
        CFRelease(line);

        // A color font that has a mark and not the letter below it is not taken: the letter is still drawn.
        for (NSString *marked in [NSArray arrayWithObjects: @"a\u20E3", @"x\uFE0F\u20E3", nil]) {
            line = createLine(base, marked);
            CGGlyph glyph = 0;
            CTRunGetGlyphs((CTRunRef) [(NSArray *) CTLineGetGlyphRuns(line) objectAtIndex: 0], CFRangeMake(0, 1), &glyph);
            CHECK(glyph != 0, "a mark that only the color font has");
            CFRelease(line);
        }

        // Within text only the emoji changes its font, and the text after it follows it.
        line = createLine(base, @"a\U0001F600b");
        NSArray *runs = (NSArray *) CTLineGetGlyphRuns(line);
        CHECK([runs count] == 3, "in text");
        if ([runs count] == 3) {
            CGPoint first, second, third;
            CTRunGetPositions((CTRunRef) [runs objectAtIndex: 0], CFRangeMake(0, 1), &first);
            CTRunGetPositions((CTRunRef) [runs objectAtIndex: 1], CFRangeMake(0, 1), &second);
            CTRunGetPositions((CTRunRef) [runs objectAtIndex: 2], CFRangeMake(0, 1), &third);
            CHECK(first.x == 0 && second.x > 5, "in text");
            CHECK(fabs(third.x - second.x - emojiWidth) < 0.5, "in text");
        }
        CFRelease(line);
        CFRelease(base);
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
