/*
 * A line separator is a character of its line, so CTLineEnumerateCaretOffsets reports carets for it: a leading edge where
 * the text before it ends and a trailing edge after its advance. Before, a separator (zero advance) got none, so an empty
 * line ("\n") had no caret offset at all and a source line had none for the insertion point before its line break.
 * Each unit of CR LF has both edges. The advance is none on macOS 26; on Mac OS X 10.14 LF and CR take a space (see
 * coretext-line-separator-advance.m), so build the test against the 10.14 and the 26 SDK (-Wl,-sdk_version,10.14 and
 * -Wl,-sdk_version,26.0). Observed on macOS 26.7.3 and Mac OS X 10.14.4. Only public API is used.
 */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern uint32_t dyld_get_program_sdk_version(void);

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

static BOOL is(Caret c, double offset, CFIndex index, bool leading)
{
    return near(c.offset, offset) && c.index == index && c.leading == leading;
}

int main(void)
{
    @autoreleasepool {
        NSFont *font = [NSFont userFixedPitchFontOfSize:14];
        UniChar m = 'm', space = ' ';
        CGGlyph glyph;
        CGSize advance;
        expect(CTFontGetGlyphsForCharacters((CTFontRef) font, &m, &glyph, 1), "glyph for m");
        CTFontGetAdvancesForGlyphs((CTFontRef) font, kCTFontOrientationHorizontal, &glyph, &advance, 1);
        double cw = advance.width;
        CTFontGetGlyphsForCharacters((CTFontRef) font, &space, &glyph, 1);
        CTFontGetAdvancesForGlyphs((CTFontRef) font, kCTFontOrientationHorizontal, &glyph, &advance, 1);
        uint32_t sdk = dyld_get_program_sdk_version();
        BOOL mojave = sdk < 0x000a0f00;
        // the advance of LF and CR
        double sw = mojave ? advance.width : 0;
        Caret c[16];
        printf("linked SDK 0x%x: checking the %s behaviour\n", sdk, mojave ? "Mac OS X 10.14" : "macOS 26");

        // "ab\n": both edges of a and b, then both edges of the separator at the end of the text.
        expect(carets(@"ab\n", font, c, 16, 0) == 6, "ab + newline: six carets");
        expect(is(c[3], 2 * cw, 1, false), "the trailing edge of b ends the text");
        expect(is(c[4], 2 * cw, 2, true), "the separator has a leading edge caret at the end of the text");
        expect(is(c[5], 2 * cw + sw, 2, false), "and a trailing edge after its advance");

        // An empty line has carets.
        expect(carets(@"\n", font, c, 16, 0) == 2, "an empty line has two carets");
        expect(is(c[0], 0, 0, true) && is(c[1], sw, 0, false), "they are the edges of the separator");

        // Every separator the typesetter knows, after one character.
        NSArray *separators = @[ @"\n", @"\r", [NSString stringWithCharacters:(const unichar[]){ 0x2028 } length:1],
                                 [NSString stringWithCharacters:(const unichar[]){ 0x2029 } length:1],
                                 [NSString stringWithCharacters:(const unichar[]){ 0x0085 } length:1], @"\x0B", @"\x0C" ];
        for (NSString *separator in separators) {
            char what[96];
            UniChar s = [separator characterAtIndex:0];
            double room = s == '\n' || s == '\r' ? sw : 0;
            // QUIRK check: Mac OS X 10.14 puts the trailing edge of U+000B, U+000C and U+0085 a space after the leading
            // one, although they take no room (CTLine.m, CTLineEnumerateCaretOffsets).
            if (s == 0x000B || s == 0x000C || s == 0x0085)
                room = sw;
            int n = carets([@"a" stringByAppendingString:separator], font, c, 16, 0);
            snprintf(what, sizeof what, "a + U+%04X: four carets", s);
            expect(n == 4, what);
            snprintf(what, sizeof what, "a + U+%04X: the separator's leading edge is after a", s);
            expect(n == 4 && is(c[2], cw, 1, true), what);
            snprintf(what, sizeof what, "a + U+%04X: its trailing edge is after its advance", s);
            expect(n == 4 && is(c[3], cw + room, 1, false), what);
        }

        // CR LF: two separators, each with both edges.
        expect(carets(@"a\r\n", font, c, 16, 0) == 6, "CR LF gives four carets after a");
        expect(is(c[2], cw, 1, true) && is(c[3], cw + sw, 1, false), "the edges of the CR");
        expect(is(c[4], cw + sw, 2, true) && is(c[5], cw + 2 * sw, 2, false), "the edges of the LF");
        expect(carets(@"\r\n", font, c, 16, 0) == 4 && is(c[0], 0, 0, true) && is(c[2], sw, 1, true),
               "an empty CR LF line has the four carets of its separators");

        // A separator in the middle of a line: the text after it continues after the separator's advance.
        expect(carets(@"a\nb", font, c, 16, 0) == 6, "a separator inside a line has carets too");
        expect(is(c[2], cw, 1, true), "its leading edge is where a ends");
        expect(is(c[4], cw + sw, 2, true), "and b starts after it");

        // Text without separators is unchanged, and the block can stop the enumeration at the separator.
        expect(carets(@"ab", font, c, 16, 0) == 4, "a line without a separator has two carets per character");
        expect(carets(@"ab\n", font, c, 16, 5) == 5 && carets(@"ab\n", font, c, 16, 4) == 4, "stop ends the enumeration");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
