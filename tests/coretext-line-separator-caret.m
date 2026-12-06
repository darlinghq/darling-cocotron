/*
 * A line separator is a character of its line, so CTLineEnumerateCaretOffsets reports a caret for it: on its leading edge,
 * where the text before it ends. Before, a separator (zero advance) got none, so an empty line ("\n") had no caret offset at all
 * and a source line had none for the insertion point before its line break. The trailing edge of a separator is on the next
 * line and is not reported. CR LF is one separator. Only public API is used.
 */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok) { fprintf(stderr, "FAIL: %s\n", what); failures++; }
}
static BOOL near(double a, double b) { return fabs(a - b) < 0.01; }

typedef struct { double offset; CFIndex index; bool leading; } Caret;

static int carets(NSString *string, NSFont *font, Caret *out, int capacity, int stopAfter)
{
    NSAttributedString *text = [[[NSAttributedString alloc] initWithString:string
            attributes:@{ (id) kCTFontAttributeName: font }] autorelease];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) text);
    __block int count = 0;
    memset(out, 0xff, capacity * sizeof(Caret));
    CTLineEnumerateCaretOffsets(line, ^(double offset, CFIndex index, bool leading, bool *stop) {
        if (count < capacity) {
            out[count].offset = offset;
            out[count].index = index;
            out[count].leading = leading;
        }
        count++;
        if (stopAfter > 0 && count == stopAfter)
            *stop = true;
    });
    CFRelease(line);
    return count;
}

int main(void)
{
    @autoreleasepool {
        NSFont *font = [NSFont userFixedPitchFontOfSize:14];
        UniChar m = 'm';
        CGGlyph glyph;
        CGSize advance;
        expect(CTFontGetGlyphsForCharacters((CTFontRef) font, &m, &glyph, 1), "glyph for m");
        CTFontGetAdvancesForGlyphs((CTFontRef) font, kCTFontOrientationHorizontal, &glyph, &advance, 1);
        double cw = advance.width;
        Caret c[16];

        // "ab\n": both edges of a and b, then the separator's leading edge at the end of the text.
        expect(carets(@"ab\n", font, c, 16, 0) == 5, "ab + newline: five carets");
        expect(near(c[3].offset, 2 * cw) && c[3].index == 1 && !c[3].leading, "the trailing edge of b ends the text");
        expect(near(c[4].offset, 2 * cw) && c[4].index == 2 && c[4].leading, "the separator has a leading edge caret at the end of the text");

        // An empty line has a caret.
        expect(carets(@"\n", font, c, 16, 0) == 1, "an empty line has one caret");
        expect(near(c[0].offset, 0) && c[0].index == 0 && c[0].leading, "it is at the start of the line, before the separator");

        // Every separator the typesetter knows, after one character.
        NSArray *separators = @[ @"\n", @"\r", [NSString stringWithCharacters:(const unichar[]){ 0x2028 } length:1],
                                 [NSString stringWithCharacters:(const unichar[]){ 0x2029 } length:1],
                                 [NSString stringWithCharacters:(const unichar[]){ 0x0085 } length:1], @"\x0B", @"\x0C" ];
        for (NSString *separator in separators) {
            char what[96];
            int n = carets([@"a" stringByAppendingString:separator], font, c, 16, 0);
            snprintf(what, sizeof what, "a + U+%04X: three carets", [separator characterAtIndex:0]);
            expect(n == 3, what);
            snprintf(what, sizeof what, "a + U+%04X: the separator's caret is after a", [separator characterAtIndex:0]);
            expect(n == 3 && near(c[2].offset, cw) && c[2].index == 1 && c[2].leading, what);
        }

        // CR LF is one separator: one caret, for the index of the CR (the LF is not a position of its own).
        expect(carets(@"a\r\n", font, c, 16, 0) == 3, "CR LF is one separator");
        expect(near(c[2].offset, cw) && c[2].index == 1 && c[2].leading, "its caret is at the CR");
        expect(carets(@"\r\n", font, c, 16, 0) == 1 && c[0].index == 0 && near(c[0].offset, 0), "an empty CR LF line has one caret");

        // A separator in the middle of a line: the text after it continues at the same offset.
        expect(carets(@"a\nb", font, c, 16, 0) == 5, "a separator inside a line has a caret too");
        expect(near(c[2].offset, cw) && c[2].index == 1 && c[2].leading, "it is where a ends");
        expect(near(c[3].offset, cw) && c[3].index == 2 && c[3].leading, "and b starts at the same offset");

        // Text without separators is unchanged, and the block can stop the enumeration at the separator.
        expect(carets(@"ab", font, c, 16, 0) == 4, "a line without a separator has two carets per character");
        expect(carets(@"ab\n", font, c, 16, 5) == 5 && carets(@"ab\n", font, c, 16, 4) == 4, "stop ends the enumeration");
    }
    return failures ? 1 : 0;
}
