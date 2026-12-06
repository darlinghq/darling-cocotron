/*
 * A CTLine splits an attribute run into CTRuns only where the text needs it: a multi-unit composed character (a
 * surrogate pair, a base with a combining mark) gets a run of its own, and the plain characters around it stay together.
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

        NSString *accent = @"cafe\u0301 au lait";
        line = lineFor(accent, font);
        expect(CFArrayGetCount(CTLineGetGlyphRuns(line)) == 3, "text, the accented e, text is three runs");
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
