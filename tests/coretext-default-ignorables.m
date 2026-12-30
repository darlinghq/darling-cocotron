/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Default-ignorable and bidirectional control characters are invisible and take no room, whatever glyph the font has for
 * them. The glyph expectations are those of black-box CTLine calls on macOS 26.7.3 (QUIRK checks, see
 * CoreText/KTDefaultIgnorables.h). AppKit string measuring and drawing must agree with CoreText.
 */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures, checks;
static void expect(BOOL ok, const char *what, unsigned c)
{
    checks++;
    if (!ok) { fprintf(stderr, "FAIL: U+%04X %s\n", c, what); failures++; }
}
static BOOL near(double a, double b) { return fabs(a - b) < 0.01; }

static CTLineRef lineFor(NSString *string, NSFont *font)
{
    NSAttributedString *text = [[[NSAttributedString alloc] initWithString:string
            attributes:@{ NSFontAttributeName: font }] autorelease];
    return CTLineCreateWithAttributedString((CFAttributedStringRef) text);
}

// The pixels of a line drawn by CoreText, or of a string drawn by AppKit.
static void render(NSString *string, NSFont *font, BOOL appkit, unsigned char *px, int w, int h)
{
    memset(px, 0, w * h * 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
    if (appkit) {
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithGraphicsPort:ctx flipped:NO]];
        [string drawAtPoint:NSMakePoint(10, 10) withAttributes:@{ NSFontAttributeName: font }];
        [NSGraphicsContext restoreGraphicsState];
    } else {
        CTLineRef line = lineFor(string, font);
        CGContextSetTextPosition(ctx, 10, 12);
        CTLineDraw(line, ctx);
        CFRelease(line);
    }
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
}

static CFIndex glyphsOf(CTLineRef line, CGGlyph *glyphs, CGSize *advances)
{
    CFIndex total = 0;
    for (id run in (NSArray *) CTLineGetGlyphRuns(line)) {
        CFIndex n = CTRunGetGlyphCount((CTRunRef) run);
        CTRunGetGlyphs((CTRunRef) run, CFRangeMake(0, 0), glyphs + total);
        CTRunGetAdvances((CTRunRef) run, CFRangeMake(0, 0), advances + total);
        total += n;
    }
    return total;
}

// A character that is only ever invisible asks for no fallback font, also where the font has no glyph for it.
static void expectNoFallback(NSFont *font, unsigned short c)
{
    unichar texts[3][3] = { { c, 'a', 'b' }, { 'a', c, 'b' }, { 'a', 'b', c } };
    NSString *wanted = [(NSString *) CTFontCopyPostScriptName((CTFontRef) font) autorelease];
    for (int i = 0; i < 3; i++) {
        CTLineRef line = lineFor([NSString stringWithCharacters:texts[i] length:3], font);
        for (id run in (NSArray *) CTLineGetGlyphRuns(line)) {
            CTFontRef used = CFDictionaryGetValue(CTRunGetAttributes((CTRunRef) run), kCTFontAttributeName);
            expect([[(NSString *) CTFontCopyPostScriptName(used) autorelease] isEqualToString:wanted],
                    "uses no fallback font", c);
        }
        CFRelease(line);
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        static const unsigned short deleted[] = { 0x00AD, 0x061C, 0x115F, 0x1160, 0x17B4, 0x200B, 0x200E, 0x200F,
                0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2060, 0x2061, 0x2064, 0x2065, 0x2066, 0x2067, 0x2068, 0x2069,
                0x206A, 0x206F, 0x3164, 0xFE00, 0xFEFF, 0xFFA0, 0xFFF0, 0xFFF9, 0xFFFB };
        static const unsigned short blank[] = { 0x034F, 0x200C, 0x200D };
        NSFont *fonts[] = { [NSFont systemFontOfSize:14], [NSFont userFixedPitchFontOfSize:14] };
        unsigned char *a = malloc(80 * 40 * 4), *b = malloc(80 * 40 * 4);

        for (int f = 0; f < 2; f++) {
            NSFont *font = fonts[f];
            for (int i = 0; i < (int) (sizeof(deleted) / sizeof(*deleted)); i++)
                expectNoFallback(font, deleted[i]);
            NSDictionary *attributes = @{ NSFontAttributeName: font };
            CTLineRef plain = lineFor(@"ab", font);
            double width = CTLineGetTypographicBounds(plain, NULL, NULL, NULL);
            double second = CTLineGetOffsetForStringIndex(plain, 1, NULL);
            double measured = [@"ab" sizeWithAttributes:attributes].width;
            int total = sizeof(deleted) / sizeof(*deleted) + sizeof(blank) / sizeof(*blank);

            for (int i = 0; i < total; i++) {
                BOOL isBlank = i >= (int) (sizeof(deleted) / sizeof(*deleted));
                unsigned short c = isBlank ? blank[i - sizeof(deleted) / sizeof(*deleted)] : deleted[i];
                unichar middle[] = { 'a', c, 'b' };
                NSString *string = [NSString stringWithCharacters:middle length:3];
                CTLineRef line = lineFor(string, font);
                CGGlyph glyphs[16];
                CGSize advances[16];
                CFIndex count = glyphsOf(line, glyphs, advances);

                expect(near(CTLineGetTypographicBounds(line, NULL, NULL, NULL), width), "width in a line", c);
                expect(near(CTLineGetOffsetForStringIndex(line, 2, NULL), second), "offset of the next character", c);
                expect(CTLineGetStringRange(line).length == 3, "string range", c);
                if (isBlank)
                    expect(count == 3 && advances[1].width == 0, "one glyph of no advance", c);
                else
                    expect(count == 2, "no glyph in the middle", c);
                expect(near([string sizeWithAttributes:attributes].width, measured), "AppKit width", c);
                for (int appkit = 0; appkit < 2; appkit++) {
                    render(@"ab", font, appkit, a, 80, 40);
                    render(string, font, appkit, b, 80, 40);
                    expect(memcmp(a, b, 80 * 40 * 4) == 0, appkit ? "AppKit drawing" : "CoreText drawing", c);
                }
                CFRelease(line);

                NSString *alone = [NSString stringWithCharacters:&c length:1];
                line = lineFor(alone, font);
                count = glyphsOf(line, glyphs, advances);
                expect(near(CTLineGetTypographicBounds(line, NULL, NULL, NULL), 0), "width alone", c);
                expect(count == 1 && advances[0].width == 0, "one glyph alone", c);
                if (!isBlank)
                    expect(glyphs[0] == 0xFFFF, "glyph 0xFFFF alone", c);
                CFRelease(line);
            }

            unichar lead[] = { 0x200E, 'a', 'b' }, trail[] = { 'a', 'b', 0x200E };
            for (int i = 0; i < 2; i++) {
                CTLineRef line = lineFor([NSString stringWithCharacters:i ? trail : lead length:3], font);
                CGGlyph glyphs[16];
                CGSize advances[16];
                CFIndex count = glyphsOf(line, glyphs, advances);
                expect(count == (i ? 2 : 3), i ? "trailing: no glyph" : "leading: glyph kept", 0x200E);
                if (!i)
                    expect(glyphs[0] == 0xFFFF && advances[0].width == 0, "leading glyph 0xFFFF", 0x200E);
                expect(near(CTLineGetTypographicBounds(line, NULL, NULL, NULL), width), "width at an end", 0x200E);
                CFRelease(line);
            }
            CFRelease(plain);
        }
        free(a);
        free(b);
    }
    printf("%d checks, %d failures\n%s\n", checks, failures, failures ? "FAILED" : "PASSED");
    return failures != 0;
}
