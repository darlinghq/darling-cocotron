/*
 * A source editor lays code out line by line through CoreText: CTFramesetter for the lines, CTLine and CTRun for the
 * positions, CTTypesetter for wrapping, CTFrameDraw for the pixels. This lays out a multi-line Swift-like string in a
 * fixed-pitch font with colour attributes and checks the documented relations: one line per source line, constant
 * line pitch, glyph positions one advance apart, string indexes and offsets that invert each other, wrapping at a
 * width, and the coloured runs reaching the bitmap. No window server needed.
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
static BOOL near(double a, double b) { return fabs(a - b) < 0.51; }

static CGColorRef makeColor(CGFloat r, CGFloat g, CGFloat b)
{
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat c[4] = { r, g, b, 1 };
    CGColorRef color = CGColorCreate(cs, c);
    CGColorSpaceRelease(cs);
    return (CGColorRef) [(id) color autorelease];
}

int main(void)
{
    @autoreleasepool {
        NSString *source = @"import Foundation\n\nstruct Point {\n    let x: Int  // coordinate\n    func describe() -> String { \"x=\\(x)\" }\n}\nprint(Point(x: 1).describe())\nlet done = true";
        const int lineCount = 8;
        NSFont *font = [NSFont userFixedPitchFontOfSize:14];
        CTFontRef ct = (CTFontRef) font;
        UniChar sample[2] = { 'i', 'W' };
        CGGlyph glyphs[2];
        CGSize advances[2];
        expect(CTFontGetGlyphsForCharacters(ct, sample, glyphs, 2), "glyphs for i and W");
        CTFontGetAdvancesForGlyphs(ct, kCTFontOrientationHorizontal, glyphs, advances, 2);
        double cw = advances[1].width;
        expect(cw > 1 && near(advances[0].width, cw), "the fixed-pitch font has one advance for i and W");

        NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] initWithString:source] autorelease];
        NSRange all = NSMakeRange(0, [source length]);
        [text addAttribute:(id) kCTFontAttributeName value:(id) font range:all];
        [text addAttribute:(id) kCTForegroundColorAttributeName value:(id) makeColor(0, 0, 0) range:all];
        [text addAttribute:(id) kCTForegroundColorAttributeName value:(id) makeColor(1, 0, 0) range:[source rangeOfString:@"import"]];
        [text addAttribute:(id) kCTForegroundColorAttributeName value:(id) makeColor(0, 0, 1) range:[source rangeOfString:@"struct"]];

        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((CFAttributedStringRef) text);
        CGMutablePathRef path = CGPathCreateMutable();
        CGPathAddRect(path, NULL, CGRectMake(0, 0, 600, 300));
        CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
        CFArrayRef lines = CTFrameGetLines(frame);
        expect(CFArrayGetCount(lines) == lineCount, "one line per source line");
        if (CFArrayGetCount(lines) != lineCount) return 1;
        CGPoint origins[lineCount];
        CTFrameGetLineOrigins(frame, CFRangeMake(0, 0), origins);
        BOOL pitchOk = YES;
        for (int i = 1; i < lineCount; i++)
            if (!(origins[i].y < origins[i - 1].y) || !near(origins[i - 1].y - origins[i].y, origins[0].y - origins[1].y))
                pitchOk = NO;
        expect(pitchOk, "line origins descend with a constant pitch");

        CTLineRef first = CFArrayGetValueAtIndex(lines, 0);
        CFRange firstRange = CTLineGetStringRange(first);
        expect(firstRange.location == 0 && firstRange.length == 18, "the first line covers its text and the newline");
        CFArrayRef runs = CTLineGetGlyphRuns(first);
        expect(CFArrayGetCount(runs) > 0, "the first line has runs");
        if (CFArrayGetCount(runs) == 0) return 1;
        CTRunRef keyword = CFArrayGetValueAtIndex(runs, 0);
        expect(CTRunGetGlyphCount(keyword) == 6, "the first run is the six glyphs of the keyword");
        if (CTRunGetGlyphCount(keyword) < 6) return 1;
        CGColorRef runColor = (CGColorRef) CFDictionaryGetValue(CTRunGetAttributes(keyword), kCTForegroundColorAttributeName);
        expect(runColor != NULL && CGColorGetComponents(runColor)[0] > 0.9, "the keyword run carries the red colour");
        CGPoint positions[6];
        CFIndex indices[6];
        CTRunGetPositions(keyword, CFRangeMake(0, 6), positions);
        CTRunGetStringIndices(keyword, CFRangeMake(0, 6), indices);
        BOOL positionsOk = YES;
        for (int i = 0; i < 6; i++)
            if (!near(positions[i].x, i * cw) || indices[i] != i)
                positionsOk = NO;
        expect(positionsOk, "glyphs are one advance apart and map to their characters");
        BOOL offsetsOk = YES;
        for (CFIndex i = 0; i < 17; i++) {
            if (!near(CTLineGetOffsetForStringIndex(first, i, NULL), i * cw)) offsetsOk = NO;
            if (CTLineGetStringIndexForPosition(first, CGPointMake((i + 0.4) * cw, 0)) != i) offsetsOk = NO;
        }
        expect(offsetsOk, "string index offsets and hit testing invert each other");

        CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString((CFAttributedStringRef) text);
        expect(CTTypesetterSuggestLineBreak(typesetter, 0, 5.5 * cw) == 5, "a word longer than the width breaks by character");
        CFRelease(typesetter);

        CGFloat ascent, descent, leading;
        CTLineGetTypographicBounds(first, &ascent, &descent, &leading);
        CFRange fit;
        CGSize size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL, CGSizeMake(600, CGFLOAT_MAX), &fit);
        expect(fit.length == (CFIndex) [source length] && size.height > (lineCount - 1) * (ascent + descent), "the suggested size holds every line");

        int w = 600, h = 300;
        unsigned char *px = calloc(w * h, 4);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
        CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
        CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
        CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
        CTFrameDraw(frame, ctx);
        int redTop = 0, redBottom = 0, blue = 0, black = 0;
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++) {
                unsigned char *p = px + (y * w + x) * 4;
                if (p[0] > 200 && p[1] < 80 && p[2] < 80) { if (y < h / 2) redTop++; else redBottom++; }
                if (p[2] > 200 && p[0] < 80 && p[1] < 80) blue++;
                if (p[0] < 60 && p[1] < 60 && p[2] < 60) black++;
            }
        expect(redTop > 10 && redBottom == 0, "the red keyword is painted on the first line, at the top of the path");
        expect(blue > 10, "the blue keyword is painted");
        expect(black > 50, "the black text is painted");
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        free(px);
        CFRelease(frame);
        CGPathRelease(path);
        CFRelease(setter);
    }
    return failures ? 1 : 0;
}
