/*
 * A line or paragraph separator ends a line and takes no room in it. A CTLine for "import Foundation\n" is 17
 * advances wide, not 18, the separator is one glyph with a zero advance, it is drawn blank (not as the font's
 * missing glyph box), and it does not turn the rest of the attribute run into one CTRun per character. Source
 * editors measure the caret and selection rectangles of every line from these widths.
 */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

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

static int inkPixels(CTLineRef line)
{
    int w = 80, h = 40;
    unsigned char *px = calloc(w * h, 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
    CGContextSetTextPosition(ctx, 10, 12);
    CTLineDraw(line, ctx);
    int ink = 0;
    for (int i = 0; i < w * h; i++)
        if (px[i * 4] < 200) ink++;
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    free(px);
    return ink;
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
        expect(cw > 1, "the fixed-pitch font has an advance");

        NSArray *separators = @[ @"\n", @"\r", @"\r\n", [NSString stringWithCharacters:(const unichar[]){ 0x2028 } length:1], [NSString stringWithCharacters:(const unichar[]){ 0x2029 } length:1], [NSString stringWithCharacters:(const unichar[]){ 0x0085 } length:1], @"\x0B", @"\x0C" ];
        for (NSString *separator in separators) {
            NSString *source = [@"import Foundation" stringByAppendingString:separator];
            CTLineRef line = lineFor(source, font);
            char what[96];
            snprintf(what, sizeof what, "the width of a line ending in U+%04X is the text only", [separator characterAtIndex:0]);
            expect(near(CTLineGetTypographicBounds(line, NULL, NULL, NULL), 17 * cw), what);
            expect(near(CTLineGetOffsetForStringIndex(line, [source length], NULL), 17 * cw),
                   "the offset after the separator is the end of the text");
            expect(near(CTLineGetOffsetForStringIndex(line, 17, NULL), 17 * cw), "the separator starts where the text ends");
            CFArrayRef runs = CTLineGetGlyphRuns(line);
            expect(CFArrayGetCount(runs) == 1, "one attribute run is one CTRun");
            CFRelease(line);
        }

        // A separator in the middle of a line takes no room either.
        CTLineRef middle = lineFor(@"ab\ncd", font);
        expect(near(CTLineGetTypographicBounds(middle, NULL, NULL, NULL), 4 * cw), "a separator inside a line has no width");
        CFRelease(middle);

        // Two attribute runs: the colour change must not split the second run per character.
        NSMutableAttributedString *two = [[[NSMutableAttributedString alloc] initWithString:@"import Foundation\n"
                attributes:@{ (id) kCTFontAttributeName: font }] autorelease];
        [two addAttribute:(id) kCTForegroundColorAttributeName
                    value:(id) [[NSColor redColor] CGColor] range:NSMakeRange(0, 6)];
        CTLineRef colored = CTLineCreateWithAttributedString((CFAttributedStringRef) two);
        expect(CFArrayGetCount(CTLineGetGlyphRuns(colored)) == 2, "two attribute runs are two CTRuns");
        expect(near(CTLineGetTypographicBounds(colored, NULL, NULL, NULL), 17 * cw), "the coloured line is 17 advances wide");
        CFRelease(colored);

        // The separator glyph draws nothing.
        CTLineRef lone = lineFor(@"\n", font);
        expect(CTLineGetGlyphCount(lone) == 1, "the separator is one glyph");
        expect(inkPixels(lone) == 0, "the separator is drawn blank");
        CFRelease(lone);
        CTLineRef visible = lineFor(@"i", font);
        expect(inkPixels(visible) > 0, "control: a visible character does draw");
        CFRelease(visible);
    }
    return failures ? 1 : 0;
}
