/*
 * CTLineGetStringIndexForPosition past the end of a line terminated by a line or
 * paragraph separator must return the index before the trailing separator rather
 * than the index after it, and must stay monotonic across trailing separator
 * advances (e.g. CRLF under Mojave metrics). Trailing non-separator whitespace
 * still returns the index past the whitespace.
 */
#import <CoreFoundation/CoreFoundation.h>
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static CTLineRef lineFor(NSString *string, CTFontRef font)
{
    NSAttributedString *text = [[[NSAttributedString alloc] initWithString:string
            attributes:@{ (id)kCTFontAttributeName: (id)font }] autorelease];
    return CTLineCreateWithAttributedString((CFAttributedStringRef)text);
}

int main(void)
{
    @autoreleasepool {
        CTFontRef font = CTFontCreateWithName(CFSTR("Menlo"), 14.0, NULL);
        if (font == NULL) {
            font = CTFontCreateUIFontForLanguage(kCTFontUIFontUserFixedPitch, 14.0, NULL);
        }
        expect(font != NULL, "fixed-pitch CTFont created");
        if (font == NULL) {
            return 1;
        }

        UniChar chars[2] = { 'a', ' ' };
        CGGlyph glyphs[2];
        CGSize advs[2];
        expect(CTFontGetGlyphsForCharacters(font, chars, glyphs, 2), "glyphs for a and space");
        CTFontGetAdvancesForGlyphs(font, kCTFontOrientationHorizontal, glyphs, advs, 2);
        double cw = advs[0].width;
        double sw = advs[1].width;

        NSArray *separators = @[
            @"\n",
            @"\r",
            @"\r\n",
            [NSString stringWithCharacters:(const unichar[]){ 0x2028 } length:1],
            [NSString stringWithCharacters:(const unichar[]){ 0x2029 } length:1],
            [NSString stringWithCharacters:(const unichar[]){ 0x0085 } length:1],
            @"\x0B",
            @"\x0C",
        ];

        for (NSString *sep in separators) {
            NSString *s = [@"abc" stringByAppendingString:sep];
            CTLineRef line = lineFor(s, font);
            double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
            expect(CTLineGetStringIndexForPosition(line, CGPointMake(-10.0, 0.0)) == 0,
                   "negative x returns 0");
            expect(CTLineGetStringIndexForPosition(line, CGPointMake(width, 0.0)) == 3,
                   "typographic width clamps before separator");
            expect(CTLineGetStringIndexForPosition(line, CGPointMake(500.0, 0.0)) == 3,
                   "trailing separator should clamp before separator");
            CFRelease(line);

            CTLineRef emptyLine = lineFor(sep, font);
            expect(CTLineGetStringIndexForPosition(emptyLine, CGPointMake(-10.0, 0.0)) == 0,
                   "separator-only negative x returns 0");
            expect(CTLineGetStringIndexForPosition(emptyLine, CGPointMake(500.0, 0.0)) == 0,
                   "separator-only line should clamp to 0");
            CFRelease(emptyLine);
        }

        // Sweep x through trailing \r\n advance (catches mid-CRLF non-monotonicity under Mojave metrics)
        CTLineRef crlf = lineFor(@"abc\r\n", font);
        CFIndex prev = 0;
        for (int step = 0; step <= 20; step++) {
            double x = (3.0 * cw + 2.5 * sw) * ((double)step / 20.0);
            CFIndex idx = CTLineGetStringIndexForPosition(crlf, CGPointMake(x, 0.0));
            expect(idx >= prev && idx <= 3, "abc\\r\\n index must be monotonic and <= 3");
            prev = idx;
        }
        expect(CTLineGetStringIndexForPosition(crlf, CGPointMake(3.0 * cw + sw, 0.0)) == 3,
               "abc\\r\\n at 3*cw + sw must return 3");
        CFRelease(crlf);

        CTLineRef crlfOnly = lineFor(@"\r\n", font);
        expect(CTLineGetStringIndexForPosition(crlfOnly, CGPointMake(sw, 0.0)) == 0,
               "\\r\\n at sw must return 0");
        CFRelease(crlfOnly);

        // Trailing non-separator space before \n is preserved
        CTLineRef spaceBeforeNL = lineFor(@"abc \n", font);
        expect(CTLineGetStringIndexForPosition(spaceBeforeNL, CGPointMake(500.0, 0.0)) == 4,
               "abc \\n past end returns 4");
        CFRelease(spaceBeforeNL);

        // Empty string
        CTLineRef empty = lineFor(@"", font);
        expect(CTLineGetStringIndexForPosition(empty, CGPointMake(500.0, 0.0)) == 0,
               "empty string returns 0");
        CFRelease(empty);

        // Line without trailing separator returns end of string
        CTLineRef plain = lineFor(@"abc", font);
        expect(CTLineGetStringIndexForPosition(plain, CGPointMake(500.0, 0.0)) == 3,
               "plain line past end returns 3");
        CFRelease(plain);

        // Trailing space (non-separator) returns index after space
        CTLineRef trailingSpace = lineFor(@"abc ", font);
        expect(CTLineGetStringIndexForPosition(trailingSpace, CGPointMake(500.0, 0.0)) == 4,
               "trailing space past end returns 4");
        CFRelease(trailingSpace);

        // Non-zero range.location subrange via CTTypesetterCreateLine
        NSAttributedString *subAttr = [[[NSAttributedString alloc] initWithString:@"0123abc\n"
                attributes:@{ (id)kCTFontAttributeName: (id)font }] autorelease];
        CTTypesetterRef ts = CTTypesetterCreateWithAttributedString((CFAttributedStringRef)subAttr);
        CTLineRef subLine = CTTypesetterCreateLine(ts, CFRangeMake(4, 4));
        expect(CTLineGetStringIndexForPosition(subLine, CGPointMake(-10.0, 0.0)) == 4,
               "subrange {4,4} negative x returns 4");
        expect(CTLineGetStringIndexForPosition(subLine, CGPointMake(500.0, 0.0)) == 7,
               "subrange {4,4} past end returns 7");
        CFRelease(subLine);

        CTLineRef sepOnlySub = CTTypesetterCreateLine(ts, CFRangeMake(7, 1));
        expect(CTLineGetStringIndexForPosition(sepOnlySub, CGPointMake(500.0, 0.0)) == 7,
               "separator-only subrange {7,1} returns 7");
        CFRelease(sepOnlySub);

        CTLineRef endEmptySub = CTTypesetterCreateLine(ts, CFRangeMake(8, 0));
        expect(CTLineGetStringIndexForPosition(endEmptySub, CGPointMake(500.0, 0.0)) == 8,
               "empty subrange at end {8,0} returns 8");
        CFRelease(endEmptySub);

        CTLineRef autoLenSub = CTTypesetterCreateLine(ts, CFRangeMake(4, 0));
        expect(CTLineGetStringIndexForPosition(autoLenSub, CGPointMake(500.0, 0.0)) == 7,
               "auto-length subrange {4,0} returns 7");
        CFRelease(autoLenSub);
        CFRelease(ts);

        CFRelease(font);
    }

    fprintf(stderr, "%s fails=%d\n", failures ? "FAILED" : "PASSED", failures);
    return failures != 0;
}
