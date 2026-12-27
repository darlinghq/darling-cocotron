// Copyright (C) 2026 Darling contributors
//
// The kerning and tracking attributes add their value after each glyph of a line. Kerning 0 only switches the pair kerning of the
// font off. Widths are compared with those of the same line without the attribute. Everything here holds on macOS 26.7.3 too.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#ifndef FONT_NAME
#define FONT_NAME "Helvetica"
#endif

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)
static bool same(double a, double b) { return fabs(a - b) < 0.001; }

// The attribute applies to `range`, or to all of the string when it is empty.
static CTLineRef lineWith(NSString *string, NSDictionary *extra, NSRange range)
{
    CTFontRef font = CTFontCreateWithName(CFSTR(FONT_NAME), 20, NULL);
    NSMutableAttributedString *text = [[[NSMutableAttributedString alloc]
            initWithString: string
                attributes: [NSDictionary dictionaryWithObject: (id) font forKey: (id) kCTFontAttributeName]] autorelease];
    CFRelease(font);
    [text addAttributes: extra range: range.length > 0 ? range : NSMakeRange(0, [string length])];
    return (CTLineRef) [(id) CTLineCreateWithAttributedString((CFAttributedStringRef) text) autorelease];
}
static NSDictionary *value(CFStringRef key, double number)
{
    return [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: number] forKey: (id) key];
}
static double widthOf(CTLineRef line) { return CTLineGetTypographicBounds(line, NULL, NULL, NULL); }
static double width(NSString *string, NSDictionary *extra) { return widthOf(lineWith(string, extra, NSMakeRange(0, 0))); }
static double trailing(NSString *string, NSDictionary *extra)
{
    return CTLineGetTrailingWhitespaceWidth(lineWith(string, extra, NSMakeRange(0, 0)));
}
// Where the glyph of a character starts. (The caret before it is elsewhere: macOS puts it into the middle of the added room.)
static double start(CTLineRef line, CFIndex character)
{
    for (id run in (NSArray *) CTLineGetGlyphRuns(line)) {
        for (CFIndex i = 0; i < CTRunGetGlyphCount((CTRunRef) run); ++i) {
            CFIndex index = 0;
            CGPoint position = {0, 0};
            CTRunGetStringIndices((CTRunRef) run, CFRangeMake(i, 1), &index);
            CTRunGetPositions((CTRunRef) run, CFRangeMake(i, 1), &position);
            if (index == character)
                return position.x;
        }
    }
    return NAN;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSDictionary *none = [NSDictionary dictionary];
    const CFStringRef keys[] = {kCTKernAttributeName, kCTTrackingAttributeName};
    const char *names[] = {"kerning", "tracking"};

    CHECK([(id) kCTKernAttributeName isEqual: @"NSKern"], "the kerning attribute is NSKern, as in AppKit");
    double plain = width(@"AVAT", none), unpaired = width(@"AVAT", value(kCTKernAttributeName, 0));
    for (int i = 0; i < 2; ++i) {
        CHECK(same(width(@"AVAT", value(keys[i], 3)), plain + 12), "%s 3 widens 4 glyphs by 12, pairs stay kerned", names[i]);
        CHECK(same(width(@"AVAT", value(keys[i], -2)), plain - 8), "%s -2 narrows them by 8", names[i]);
        CHECK(same(start(lineWith(@"AVAT", value(keys[i], 3), NSMakeRange(0, 0)), 2),
                   start(lineWith(@"AVAT", none, NSMakeRange(0, 0)), 2) + 6), "%s moves the third glyph by 6", names[i]);
        CTLineRef part = lineWith(@"abcd", value(keys[i], 3), NSMakeRange(1, 1)), whole = lineWith(@"abcd", none, NSMakeRange(0, 0));
        CHECK(same(widthOf(part), widthOf(whole) + 3), "%s of one character adds to that one", names[i]);
        CHECK(same(start(part, 1), start(whole, 1)) && same(start(part, 2), start(whole, 2) + 3), "%s comes after its glyph", names[i]);
        CHECK(same(width(@"xe\u0301y", value(keys[i], 3)), width(@"xe\u0301y", none) + 9), "a base and its mark get %s once", names[i]);
        CHECK(same(width(@"a\u200Db", value(keys[i], 3)), width(@"a\u200Db", none) + 6), "a joiner gets no %s", names[i]);
        CHECK(same(width(@"a\u4E2Db", value(keys[i], 3)), width(@"a\u4E2Db", none) + 9), "a glyph of a fallback font gets %s", names[i]);
    }

    NSMutableDictionary *both = [NSMutableDictionary dictionaryWithDictionary: value(kCTTrackingAttributeName, 3)];
    [both setObject: [NSNumber numberWithInt: 5] forKey: (id) kCTKernAttributeName];
    CHECK(same(width(@"AVAT", both), plain + 12), "tracking replaces kerning");
    [both setObject: [NSNumber numberWithInt: 0] forKey: (id) kCTTrackingAttributeName];
    CHECK(same(width(@"AVAT", both), plain), "tracking 0 replaces kerning too");
    [both setObject: [NSNumber numberWithInt: 3] forKey: (id) kCTTrackingAttributeName];
    [both setObject: [NSNumber numberWithInt: 0] forKey: (id) kCTKernAttributeName];
    CHECK(same(width(@"AVAT", both), unpaired + 12), "kerning 0 switches pair kerning off next to tracking");

    CHECK(same(trailing(@"ab  ", value(kCTKernAttributeName, 3)), trailing(@"ab  ", none) + 6), "trailing spaces are as wide as kerned");
    CHECK(trailing(@"AVAT", value(kCTKernAttributeName, 3)) == 0, "kerning is no trailing whitespace");
    // QUIRK: see CTLineGetTrailingWhitespaceWidth
    CHECK(same(trailing(@"AVAT", value(kCTTrackingAttributeName, 3)), 3), "the tracking of the last glyph is trailing whitespace");
    CHECK(same(trailing(@"ab  ", value(kCTTrackingAttributeName, 3)), trailing(@"ab  ", none) + 9), "and adds to that of the spaces");
    CHECK(trailing(@"AVAT", value(kCTTrackingAttributeName, -2)) == 0, "unless it is negative");

    printf(failures ? "RESULT %d failure(s)\n" : "PASS: coretext-line-kerning\n", failures);
    [pool release];
    return failures != 0;
}
