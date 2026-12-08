/*
 * A line or paragraph separator ends a line. On macOS 26 it takes no room: a CTLine for "import Foundation\n" is 17
 * advances wide, not 18, and the separator is one glyph with a zero advance. On Mac OS X 10.14 LF and CR take the room of
 * a space, which is trailing whitespace, and the other separators none. Either way the separator is drawn blank (not as
 * the font's missing glyph box), and it does not turn the rest of the attribute run into one CTRun per character.
 * Which of the two a program gets depends on the SDK it was linked against (10.14 or older: Mac OS X 10.14), so build
 * the test twice: with -Wl,-sdk_version,10.14 and with -Wl,-sdk_version,26.0.
 */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern uint32_t dyld_get_program_sdk_version(void);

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

        // QUIRK check (CTLine.m, lineSeparatorsHaveMojaveMetrics): a program linked against the 10.14 SDK or older sees the
        // separators as Mac OS X 10.14.4 measures them, a newer one as macOS 26.7.3 does. Build the test against both.
        uint32_t sdk = dyld_get_program_sdk_version();
        BOOL mojave = sdk < 0x000a0f00;
        UniChar space = ' ';
        CGGlyph spaceGlyph;
        CGSize spaceAdvance;
        CTFontGetGlyphsForCharacters((CTFontRef) font, &space, &spaceGlyph, 1);
        CTFontGetAdvancesForGlyphs((CTFontRef) font, kCTFontOrientationHorizontal, &spaceGlyph, &spaceAdvance, 1);
        double sw = spaceAdvance.width;
        printf("linked SDK 0x%x: checking the %s behaviour\n", sdk, mojave ? "Mac OS X 10.14" : "macOS 26");

        NSArray *separators = @[ @"\n", @"\r", @"\r\n", [NSString stringWithCharacters:(const unichar[]){ 0x2028 } length:1], [NSString stringWithCharacters:(const unichar[]){ 0x2029 } length:1], [NSString stringWithCharacters:(const unichar[]){ 0x0085 } length:1], @"\x0B", @"\x0C" ];
        for (NSString *separator in separators) {
            NSString *source = [@"import Foundation" stringByAppendingString:separator];
            CTLineRef line = lineFor(source, font);
            UniChar first = [separator characterAtIndex:0];
            // Mac OS X 10.14: LF and CR take the room of a space each, and that room is trailing whitespace.
            double room = 0;
            if (mojave)
                for (NSUInteger i = 0; i < [separator length]; i++)
                    if ([separator characterAtIndex:i] == '\n' || [separator characterAtIndex:i] == '\r')
                        room += sw;
            char what[128];
            snprintf(what, sizeof what, "the width of a line ending in U+%04X is the text%s", first, room > 0 ? " and a space per LF or CR" : " only");
            expect(near(CTLineGetTypographicBounds(line, NULL, NULL, NULL), 17 * cw + room), what);
            snprintf(what, sizeof what, "U+%04X: the trailing whitespace is %.3f", first, room);
            expect(near(CTLineGetTrailingWhitespaceWidth(line), room), what);
            expect(near(CTLineGetOffsetForStringIndex(line, [source length], NULL), 17 * cw + room),
                   "the offset after the separator is the end of the line");
            expect(near(CTLineGetOffsetForStringIndex(line, 17, NULL), 17 * cw), "the separator starts where the text ends");
            // Mac OS X 10.14: U+2028/U+2029 get a run of their own when the font has no glyph for them.
            CGGlyph own = 0;
            CTFontGetGlyphsForCharacters((CTFontRef) font, &first, &own, 1);
            CFIndex wantRuns = mojave && (first == 0x2028 || first == 0x2029) && own == 0 ? 2 : 1;
            CFArrayRef runs = CTLineGetGlyphRuns(line);
            snprintf(what, sizeof what, "U+%04X: one attribute run is %ld CTRun%s", first, (long) wantRuns, wantRuns > 1 ? "s" : "");
            expect(CFArrayGetCount(runs) == wantRuns, what);
            CFRelease(line);
        }

        // A separator in the middle of a line: no room, or a space's on Mac OS X 10.14.
        CTLineRef middle = lineFor(@"ab\ncd", font);
        expect(near(CTLineGetTypographicBounds(middle, NULL, NULL, NULL), 4 * cw + (mojave ? sw : 0)),
               "a separator inside a line has the width of its system");
        CFRelease(middle);

        // Two attribute runs: the colour change must not split the second run per character.
        NSMutableAttributedString *two = [[[NSMutableAttributedString alloc] initWithString:@"import Foundation\n"
                attributes:@{ (id) kCTFontAttributeName: font }] autorelease];
        [two addAttribute:(id) kCTForegroundColorAttributeName
                    value:(id) [[NSColor redColor] CGColor] range:NSMakeRange(0, 6)];
        CTLineRef colored = CTLineCreateWithAttributedString((CFAttributedStringRef) two);
        expect(CFArrayGetCount(CTLineGetGlyphRuns(colored)) == 2, "two attribute runs are two CTRuns");
        expect(near(CTLineGetTypographicBounds(colored, NULL, NULL, NULL), 17 * cw + (mojave ? sw : 0)),
               "the coloured line is 17 advances wide (and a space on Mac OS X 10.14)");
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
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
