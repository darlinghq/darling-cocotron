/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// CFLAGS: -framework Foundation -framework CoreText
// CTLine orders the runs of a line by the Unicode Bidirectional Algorithm. The expected orders, carets and hits are
// black-box observations of macOS 26.7.3, written as edges of the line's own glyphs.
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <math.h>

static int failures;
static void expectString(int number, const char *what, NSString *got, const char *wanted)
{
    BOOL ok = [got isEqualToString: [NSString stringWithUTF8String: wanted]];
    printf("%s case %d %s", ok ? "PASS" : "FAIL", number, what);
    if (!ok) {
        printf(": got \"%s\", expected \"%s\"", [got UTF8String], wanted);
        failures++;
    }
    printf("\n");
}

struct testCase {
    NSString *string;
    CTWritingDirection direction;
    const char *order; // string indices from left to right, "r" after those of right-to-left runs
    const char *carets; // for every index: >k and <k are the right and left edge of character k; 0 and W of the line
    const char *hits; // for every character: the indices at a quarter and three quarters of its width
};

static CTLineRef createLine(NSString *string, CTWritingDirection direction)
{
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
    CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierBaseWritingDirection, sizeof(direction), &direction };
    CTParagraphStyleRef style = CTParagraphStyleCreate(&setting, 1);
    // without kerning: it moves glyphs by offsets, off the caret positions this test takes from the glyphs
    NSDictionary *attributes = @{ (id) kCTFontAttributeName: (id) font, (id) kCTParagraphStyleAttributeName: (id) style,
                                  (id) kCTKernAttributeName: @0 };
    NSAttributedString *attributed = [[NSAttributedString alloc] initWithString: string attributes: attributes];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) attributed);
    [attributed release];
    CFRelease(style);
    CFRelease(font);
    return line;
}

static void runCase(int number, struct testCase test)
{
    CTLineRef line = createLine(test.string, test.direction);
    CFIndex length = [test.string length];
    double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    double left[64], right[64];
    for (CFIndex i = 0; i < length; i++)
        left[i] = right[i] = NAN;
    NSMutableArray *order = [NSMutableArray array];
    for (id run in (NSArray *) CTLineGetGlyphRuns(line)) {
        CFIndex count = CTRunGetGlyphCount((CTRunRef) run), indices[64];
        CGPoint positions[64];
        CGSize advances[64];
        BOOL rightToLeft = (CTRunGetStatus((CTRunRef) run) & kCTRunStatusRightToLeft) != 0;
        CTRunGetStringIndices((CTRunRef) run, CFRangeMake(0, 0), indices);
        CTRunGetPositions((CTRunRef) run, CFRangeMake(0, 0), positions);
        CTRunGetAdvances((CTRunRef) run, CFRangeMake(0, 0), advances);
        for (CFIndex i = 0; i < count; i++) {
            [order addObject: [NSString stringWithFormat: @"%ld%@", (long) indices[i], rightToLeft ? @"r" : @""]];
            left[indices[i]] = positions[i].x;
            right[indices[i]] = positions[i].x + advances[i].width;
        }
    }
    expectString(number, "order", [order componentsJoinedByString: @" "], test.order);

    NSArray *wanted = [[NSString stringWithUTF8String: test.carets] componentsSeparatedByString: @" "];
    NSMutableArray *carets = [NSMutableArray array];
    for (CFIndex i = 0; i <= length; i++) {
        double x = CTLineGetOffsetForStringIndex(line, i, NULL);
        NSString *edge = [wanted objectAtIndex: i];
        double expected = 0;
        if ([edge isEqualToString: @"W"])
            expected = width;
        else if (![edge isEqualToString: @"0"])
            expected = [edge hasPrefix: @"<"] ? left[[[edge substringFromIndex: 1] intValue]]
                                              : right[[[edge substringFromIndex: 1] intValue]];
        [carets addObject: fabs(x - expected) < 0.01 ? edge : [NSString stringWithFormat: @"%.2f(%@)", x, edge]];
    }
    expectString(number, "carets", [carets componentsJoinedByString: @" "], test.carets);

    NSMutableArray *hits = [NSMutableArray array];
    for (CFIndex i = 0; i < length; i++) {
        double w = right[i] - left[i];
        [hits addObject: [NSString stringWithFormat: @"%ld,%ld",
                (long) CTLineGetStringIndexForPosition(line, CGPointMake(left[i] + w * 0.25, 0)),
                (long) CTLineGetStringIndexForPosition(line, CGPointMake(left[i] + w * 0.75, 0))]];
    }
    expectString(number, "hits", [hits componentsJoinedByString: @" "], test.hits);
    CFRelease(line);
}

int main(void)
{
    @autoreleasepool {
        const CTWritingDirection natural = kCTWritingDirectionNatural;
        struct testCase cases[] = {
            { @"abc \u05D0\u05D1\u05D2 def", natural,
              "0 1 2 3 6r 5r 4r 7 8 9 10",
              "0 >0 >1 >2 >3 <4 <5 <6 >7 >8 >9 W",
              "0,1 1,2 2,3 3,4 5,4 6,5 7,6 7,8 8,9 9,10 10,11" },
            { @"\u05D0\u05D1\u05D2 abc \u05D3\u05D4\u05D5", natural,
              "10r 9r 8r 7r 4 5 6 3r 2r 1r 0r",
              "W <0 <1 <2 <4 >4 >5 >7 <7 <8 <9 0",
              "1,0 2,1 3,2 4,3 4,5 5,6 6,7 8,7 9,8 10,9 11,10" },
            { @"\u05E9\u05DC\u05D5\u05DD 123 \u05E2\u05D5\u05DC\u05DD", natural,
              "12r 11r 10r 9r 8r 5 6 7 4r 3r 2r 1r 0r",
              "W <0 <1 <2 <3 <5 >5 >6 >8 <8 <9 <10 <11 0",
              "1,0 2,1 3,2 4,3 5,4 5,6 6,7 7,8 9,8 10,9 11,10 12,11 13,12" },
            { @"a (\u05D1\u05D2) d", natural,
              "0 1 2 4r 3r 5 6 7",
              "0 >0 >1 >2 <3 <4 >5 >6 W",
              "0,1 1,2 2,3 4,3 5,4 5,6 6,7 7,8" },
            { @"\u05D0\u05D1 (cd) \u05D4", natural,
              "8r 7r 6r 4 5 3r 2r 1r 0r",
              "W <0 <1 <2 <4 >4 >6 <6 <7 0",
              "1,0 2,1 3,2 4,3 4,5 5,6 7,6 8,7 9,8" },
            { @"Hello!", kCTWritingDirectionRightToLeft,
              "5r 0 1 2 3 4",
              "<0 >0 >1 >2 >3 >5 0",
              "0,1 1,2 2,3 3,4 4,5 6,5" },
            { @"\u0639\u062F\u062F \u0661\u0662\u0663 x", natural,
              "8 7r 4 5 6 3r 2r 1r 0r",
              "W <0 <1 <2 <4 >4 >5 >7 0 0",
              "1,0 2,1 3,2 4,3 4,5 5,6 6,7 8,7 8,9" },
            { @"x \u05D0\u05D1 1.5% y", natural,
              "0 1 5 6 7 8 4r 3r 2r 9 10",
              "0 >0 >1 <2 <3 <4 >5 >6 >7 >8 >9 W",
              "0,1 1,2 3,2 4,3 5,4 5,6 6,7 7,8 8,9 9,10 10,11" },
            { @"\u05D0\u05D1\u05D2 ", natural,
              "3r 2r 1r 0r",
              ">0 <0 <1 0 <3",
              "1,0 2,1 3,2 4,3" },
            { @"\u05D0\u05D1\u05D2", kCTWritingDirectionLeftToRight,
              "2r 1r 0r",
              "W <0 <1 0",
              "1,0 2,1 3,2" },
        };
        for (int i = 0; i < (int) (sizeof(cases) / sizeof(*cases)); i++)
            runCase(i, cases[i]);

        // Brackets of a right-to-left run are mirrored: the opening one is drawn as a closing one.
        CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
        UniChar brackets[2] = { '(', ')' };
        CGGlyph glyphs[2];
        CTFontGetGlyphsForCharacters(font, brackets, glyphs, 2);
        CTLineRef line = createLine(@"\u05D0\u05D1 (cd) \u05D4", natural);
        CGGlyph drawn[2] = { 0, 0 };
        for (id run in (NSArray *) CTLineGetGlyphRuns(line)) {
            CFIndex count = CTRunGetGlyphCount((CTRunRef) run), indices[64];
            CGGlyph runGlyphs[64];
            CTRunGetStringIndices((CTRunRef) run, CFRangeMake(0, 0), indices);
            CTRunGetGlyphs((CTRunRef) run, CFRangeMake(0, 0), runGlyphs);
            for (CFIndex i = 0; i < count; i++) {
                if (indices[i] == 3)
                    drawn[0] = runGlyphs[i];
                if (indices[i] == 6)
                    drawn[1] = runGlyphs[i];
            }
        }
        expectString(10, "mirrored brackets", [NSString stringWithFormat: @"%d %d", drawn[0], drawn[1]],
                [[NSString stringWithFormat: @"%d %d", glyphs[1], glyphs[0]] UTF8String]);
        CFRelease(line);
        CFRelease(font);

        // The space that ends a line of a right-to-left paragraph hangs to the left of it.
        line = createLine(@"ab  ", kCTWritingDirectionRightToLeft);
        double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        double space = CTLineGetTrailingWhitespaceWidth(line);
        BOOL hangs = space > 0 && fabs(CTLineGetOffsetForStringIndex(line, 4, NULL) + space) < 0.01
                && fabs(CTLineGetPenOffsetForFlush(line, 1, 400) - (400 - width + space)) < 0.01;
        expectString(11, "hanging whitespace", hangs ? @"hangs" : @"does not", "hangs");
        CFRelease(line);
    }
    if (failures) {
        printf("FAILED %d\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
