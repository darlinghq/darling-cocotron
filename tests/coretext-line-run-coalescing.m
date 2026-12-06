/*
 * A CTLine splits an attribute run into CTRuns only where the text needs it: a composed character the font has no glyph
 * for (an emoji surrogate pair in a text font) gets a run of its own, and the plain characters around it stay together;
 * a base with a combining mark the font has stays in the run.
 * Before, one such character in a run made every character of that run a CTRun of its own, so a source line with a single
 * emoji in a comment became one run per character and its colour and glyph work grew with the line.
 */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok) { fprintf(stderr, "FAIL: %s\n", what); failures++; }
}
static BOOL near(double a, double b) { return fabs(a - b) < 0.01; }

static CTLineRef lineFor(NSString *string, NSFont *font)
{
    NSAttributedString *text = [[[NSAttributedString alloc] initWithString:string
            attributes:@{ (id) kCTFontAttributeName: font }] autorelease];
    return CTLineCreateWithAttributedString((CFAttributedStringRef) text);
}

// The runs cover the string without gaps or overlaps and lie one after the other along the line.
static void expectRunsTile(CTLineRef line, CFIndex length, const char *what)
{
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    CFIndex next = 0;
    double x = 0;
    BOOL ok = YES;
    for (CFIndex i = 0; i < CFArrayGetCount(runs); i++) {
        CTRunRef run = CFArrayGetValueAtIndex(runs, i);
        CFRange range = CTRunGetStringRange(run);
        CGPoint first;
        CTRunGetPositions(run, CFRangeMake(0, 1), &first);
        if (range.location != next || !near(first.x, x)) ok = NO;
        next = range.location + range.length;
        x += CTRunGetTypographicBounds(run, CFRangeMake(0, 0), NULL, NULL, NULL);
    }
    char message[128];
    snprintf(message, sizeof message, "%s: the runs tile the string and the line", what);
    expect(ok && next == length && near(x, CTLineGetTypographicBounds(line, NULL, NULL, NULL)), message);
}

int main(void)
{
    @autoreleasepool {
        NSFont *font = [NSFont userFixedPitchFontOfSize:14];

        NSString *emoji = @"ab\U0001F600cd";
        CTLineRef line = lineFor(emoji, font);
        expect(CFArrayGetCount(CTLineGetGlyphRuns(line)) == 3, "text, one emoji, text is three runs");
        expectRunsTile(line, [emoji length], "emoji");
        CTRunRef head = CFArrayGetValueAtIndex(CTLineGetGlyphRuns(line), 0);
        expect(CTRunGetStringRange(head).length == 2, "the plain characters before the emoji share a run");
        CFRelease(line);

        // A base with a combining mark the font has glyphs for needs no run of its own: the whole line is one run, the mark
        // takes no advance. Observed on macOS 26.7.3 and Mac OS X 10.14.4 ("abe" U+0301 "cd" in Menlo is one run).
        NSString *accent = @"cafe\u0301 au lait";
        UniChar accentUnits[2] = { 'e', 0x0301 };
        CGGlyph accentGlyphs[2] = { 0, 0 };
        CTFontGetGlyphsForCharacters((CTFontRef) font, accentUnits, accentGlyphs, 2);
        line = lineFor(accent, font);
        if (accentGlyphs[0] != 0 && accentGlyphs[1] != 0) {
            expect(CFArrayGetCount(CTLineGetGlyphRuns(line)) == 1, "text with an accented e the font has is one run");
            expect(near(CTLineGetTypographicBounds(line, NULL, NULL, NULL),
                        CTLineGetTypographicBounds(lineFor(@"cafe au lait", font), NULL, NULL, NULL)),
                   "the combining mark takes no advance");
        } else
            printf("note: the font has no glyph for U+0301, so the accented e takes a fallback run\n");
        expectRunsTile(line, [accent length], "accent");
        CFRelease(line);

        // Only the characters that need it are split: a long plain tail stays in one run.
        NSString *tail = @"\U0001F600 let value = compute(argument)";
        line = lineFor(tail, font);
        expect(CFArrayGetCount(CTLineGetGlyphRuns(line)) == 2, "an emoji followed by plain text is two runs");
        expectRunsTile(line, [tail length], "tail");
        CFRelease(line);

        // Plain text is one run, as before.
        line = lineFor(@"let value = compute(argument)", font);
        expect(CFArrayGetCount(CTLineGetGlyphRuns(line)) == 1, "plain text is one run");
        CFRelease(line);

        // Two attribute runs with an emoji in the second: the first stays one run.
        NSMutableAttributedString *two = [[[NSMutableAttributedString alloc] initWithString:@"import \U0001F600 Foundation"
                attributes:@{ (id) kCTFontAttributeName: font }] autorelease];
        [two addAttribute:(id) kCTForegroundColorAttributeName
                    value:(id) [[NSColor redColor] CGColor] range:NSMakeRange(0, 6)];
        line = CTLineCreateWithAttributedString((CFAttributedStringRef) two);
        expect(CFArrayGetCount(CTLineGetGlyphRuns(line)) == 4, "keyword, space, emoji, text is four runs");
        expectRunsTile(line, [[two string] length], "two attribute runs");
        CFRelease(line);
    }
    return failures ? 1 : 0;
}
