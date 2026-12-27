// CFLAGS: -framework Cocoa
// fixFontAttributeInRange: gives a composed character sequence one font. The sequences below need the emoji font, or a font
// other than Helvetica that has all of it. Expected values: macOS 26. In Darling this needs an installed emoji font with
// colour bitmaps, such as Noto Color Emoji.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(condition, what) do { if (!(condition)) { \
    printf("FAIL %s: %s\n", what, #condition); failures++; \
} } while (0)

static BOOL isEmoji(NSFont *font) {
    return ([[font fontDescriptor] symbolicTraits] & kCTFontTraitColorGlyphs) != 0;
}

static NSMutableAttributedString *fixed(NSString *text, NSRange range) {
    NSFont *font = [NSFont fontWithName: @"Helvetica" size: 20];
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName];
    NSMutableAttributedString *string =
            [[[NSMutableAttributedString alloc] initWithString: text attributes: attributes] autorelease];
    [string fixFontAttributeInRange: range];
    return string;
}

// The text stands between two letters, which keep their font.
static void checkText(const char *what, NSString *sequence, BOOL emoji) {
    NSUInteger length = [sequence length];
    NSString *text = [NSString stringWithFormat: @"a%@b", sequence];
    NSMutableAttributedString *string = fixed(text, NSMakeRange(0, length + 2));
    NSFont *first = [string attribute: NSFontAttributeName atIndex: 1 effectiveRange: NULL];
    CHECK(isEmoji(first) == emoji, what);
    CHECK([first pointSize] == 20, what);
    for (NSUInteger i = 0; i < length + 2; i++) {
        NSFont *font = [string attribute: NSFontAttributeName atIndex: i effectiveRange: NULL];
        if (i > 0 && i <= length)
            CHECK([[font fontName] isEqual: [first fontName]], what);
        else
            CHECK(!isEmoji(font), what);
    }
}

int main(void) {
    @autoreleasepool {
        checkText("heart", @"\u2764", NO);
        checkText("heart as emoji", @"\u2764\uFE0F", YES);
        checkText("heart as text", @"\u2764\uFE0E", NO);
        checkText("flag", @"\U0001F1E9\U0001F1EA", YES);
        checkText("family", @"\U0001F468\u200D\U0001F469\u200D\U0001F467", YES);
        checkText("keycap", @"1\uFE0F\u20E3", YES);
        checkText("skin tone", @"\U0001F44D\U0001F3FD", YES);
        checkText("heart on fire", @"\u2764\uFE0F\u200D\U0001F525", YES);
        checkText("accent", @"e\u0301", NO);
        checkText("Hebrew with a point", @"\u05D0\u05B8", NO);

        // When no font has all of a sequence, none is taken that would lose the glyph of its first character.
        for (NSString *marked in @[ @"a\u20E3", @"\u4E2D\u20E3" ]) {
            NSFont *font = [fixed(marked, NSMakeRange(0, 2)) attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
            unichar first = [marked characterAtIndex: 0];
            CGGlyph glyph = 0;
            CHECK(CTFontGetGlyphsForCharacters((CTFontRef) font, &first, &glyph, 1), "a mark in no font of its letter");
        }

        // A range that ends inside a sequence is extended to all of it.
        NSMutableAttributedString *string = fixed(@"\U0001F468\u200D\U0001F469", NSMakeRange(0, 2));
        CHECK(isEmoji([string attribute: NSFontAttributeName atIndex: 4 effectiveRange: NULL]), "part of a sequence");

        // The text after a sequence that one run begins and the next one ends is still looked at.
        string = fixed(@"\U0001F468\u200D\U0001F469x\U0001F680", NSMakeRange(0, 0));
        [string addAttribute: NSForegroundColorAttributeName value: [NSColor redColor] range: NSMakeRange(2, 6)];
        [string fixFontAttributeInRange: NSMakeRange(0, 8)];
        CHECK(isEmoji([string attribute: NSFontAttributeName atIndex: 4 effectiveRange: NULL]), "after two runs");
        CHECK(!isEmoji([string attribute: NSFontAttributeName atIndex: 5 effectiveRange: NULL]), "after two runs");
        CHECK(isEmoji([string attribute: NSFontAttributeName atIndex: 7 effectiveRange: NULL]), "after two runs");

        // A sequence of which only the start has the emoji font already.
        NSFont *emoji = [fixed(@"\u2764\uFE0F", NSMakeRange(0, 2)) attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
        string = fixed(@"\u2764\uFE0F", NSMakeRange(0, 0));
        [string addAttribute: NSFontAttributeName value: emoji range: NSMakeRange(0, 1)];
        [string fixFontAttributeInRange: NSMakeRange(0, 2)];
        CHECK(isEmoji([string attribute: NSFontAttributeName atIndex: 1 effectiveRange: NULL]), "half in the emoji font");

        // The same in a text storage, which fixes its attributes itself.
        NSDictionary *attributes = [NSDictionary dictionaryWithObject: [NSFont fontWithName: @"Helvetica" size: 20]
                                                               forKey: NSFontAttributeName];
        NSTextStorage *storage = [[[NSTextStorage alloc] initWithString: @"a" attributes: attributes] autorelease];
        [storage replaceCharactersInRange: NSMakeRange(1, 0) withString: @"\u2764\uFE0F"];
        [storage ensureAttributesAreFixedInRange: NSMakeRange(0, 3)];
        CHECK(isEmoji([storage attribute: NSFontAttributeName atIndex: 1 effectiveRange: NULL]), "text storage");
        CHECK(isEmoji([storage attribute: NSFontAttributeName atIndex: 2 effectiveRange: NULL]), "text storage");
        CHECK(!isEmoji([storage attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL]), "text storage");

        // A letter with very many accents takes no more than its share of time.
        NSString *accents = [@"a" stringByPaddingToLength: 50000 withString: @"\u0301" startingAtIndex: 0];
        NSDate *start = [NSDate date];
        fixed(accents, NSMakeRange(0, 50000));
        CHECK(-[start timeIntervalSinceNow] < 2, "many accents");

        BOOL raised = NO;
        @try {
            fixed(@"abc", NSMakeRange(5, 1));
        } @catch (NSException *exception) {
            raised = YES;
        }
        CHECK(raised, "range beyond the text");
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
