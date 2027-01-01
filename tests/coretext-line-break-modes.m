/* Copyright (C) 2026 Lubos Dolezel */
#import "coretext-paragraph-test.h"

struct BreakCase {
    CTLineBreakMode mode;
    BOOL nsStyle;
};

static BOOL hasEllipsis(CTLineRef line, CTFontRef font)
{
    UniChar character = 0x2026;
    CGGlyph ellipsis;
    CHECK(CTFontGetGlyphsForCharacters(font, &character, &ellipsis, 1));
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex i = 0; i < CFArrayGetCount(runs); ++i) {
        CTRunRef run = CFArrayGetValueAtIndex(runs, i);
        for (CFIndex j = 0; j < CTRunGetGlyphCount(run); ++j) {
            CGGlyph glyph;
            CTRunGetGlyphs(run, CFRangeMake(j, 1), &glyph);
            if (glyph == ellipsis) return YES;
        }
    }
    return NO;
}

static void checkCase(const struct BreakCase *item, CTFontRef font)
{
    BOOL wraps = item->mode <= kCTLineBreakByCharWrapping;
    NSString *text = wraps ? @"aaa bbb ccc" : @"abcdefghijklmnopqrstuvwxyz abc defghijklmnopqrstuvwxyz\nxyz";
    CFAttributedStringRef plain = testString(text, font, NULL);
    CTTypesetterRef reference = CTTypesetterCreateWithAttributedString(plain);
    CGFloat width = wraps ? (testWidth(reference, 0, 5, NO) + testWidth(reference, 0, 6, NO)) / 2
                         : (testWidth(reference, 0, 10, NO) + testWidth(reference, 0, 11, NO)) / 2;
    CFTypeRef style;
    if (item->nsStyle) {
        NSMutableParagraphStyle *ns = [[NSMutableParagraphStyle alloc] init];
        [ns setLineBreakMode:(NSLineBreakMode)item->mode];
        style = (CFTypeRef)ns;
    } else {
        CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierLineBreakMode, sizeof(item->mode), &item->mode };
        style = CTParagraphStyleCreate(&setting, 1);
    }
    CHECK(style != NULL);
    CFAttributedStringRef string = testString(text, font, style);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
    CTFrameRef frame = testFrame(setter, width, 400);
    CFArrayRef lines = CTFrameGetLines(frame);
    CFIndex count = CFArrayGetCount(lines);
    CHECK(count >= 2);
    CTLineRef first = CFArrayGetValueAtIndex(lines, 0);
    CFRange range = CTLineGetStringRange(first);
    CGFloat measured = CTLineGetTypographicBounds(first, NULL, NULL, NULL);
    CHECK(range.location == 0);
    if (wraps) {
        CHECK(range.length == (item->mode == kCTLineBreakByWordWrapping ? 4 : 5));
        CHECK(fabs(measured - testWidth(reference, 0, range.length, NO)) < 0.03);
    } else {
        CHECK(count == 2 && range.length == 55);
        CTLineRef last = CFArrayGetValueAtIndex(lines, 1);
        CFRange finalRange = CTLineGetStringRange(last);
        CHECK(finalRange.location == 55 && finalRange.length == 3);
        CHECK(fabs(CTLineGetTypographicBounds(last, NULL, NULL, NULL) - testWidth(reference, 55, 3, NO)) < 0.03);
        if (item->mode == kCTLineBreakByClipping) {
            CHECK(fabs(measured - testWidth(reference, 0, 55, NO)) < 0.03);
            CHECK(measured > width && !hasEllipsis(first, font));
        } else {
            CHECK(measured <= width + 0.03 && hasEllipsis(first, font));
            CHECK(CTLineGetGlyphCount(first) < 55);
        }
    }
    CFRange fit;
    CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL, CGSizeMake(width, 400), &fit);
    CHECK(fit.length == (CFIndex)[text length] && CTFrameGetVisibleStringRange(frame).length == fit.length);
    CFRelease(frame);
    CFRelease(setter);
    CFRelease(string);
    CFRelease(style);
    CFRelease(reference);
    CFRelease(plain);
}

static void checkClippingStart(CTFontRef font)
{
    CFAttributedStringRef plain = testString(@"aaaa bbb ccc", font, NULL);
    CTTypesetterRef reference = CTTypesetterCreateWithAttributedString(plain);
    CGFloat width = testWidth(reference, 0, 5, NO) + testWidth(reference, 4, 1, NO) / 2;
    CHECK(testWidth(reference, 5, 7, NO) > width);
    CTLineBreakMode mode = kCTLineBreakByClipping;
    CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierLineBreakMode, sizeof(mode), &mode };
    CTParagraphStyleRef clip = CTParagraphStyleCreate(&setting, 1);
    const CFIndex starts[] = { 0, 5, 6 };
    for (size_t i = 0; i < sizeof(starts) / sizeof(starts[0]); ++i) {
        CFMutableAttributedStringRef text = CFAttributedStringCreateMutableCopy(NULL, 0, plain);
        CFAttributedStringSetAttribute(text, CFRangeMake(starts[i], 1), kCTParagraphStyleAttributeName, clip);
        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(text);
        CTFrameRef frame = testFrame(setter, width, 400);
        CFArrayRef lines = CTFrameGetLines(frame);
        CHECK(CFArrayGetCount(lines) == (CFIndex)i + 1);
        CFRange range = CTLineGetStringRange(CFArrayGetValueAtIndex(lines, i));
        CHECK(range.location == (i == 0 ? 0 : i == 1 ? 5 : 9));
        CHECK(range.location + range.length == 12);
        CFRelease(frame);
        CFRelease(setter);
        CFRelease(text);
    }
    CFRelease(clip);
    CFRelease(reference);
    CFRelease(plain);
}

static CTFrameRef modeFrame(NSString *text, CTFontRef font, CTLineBreakMode mode, CGFloat width)
{
    CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierLineBreakMode, sizeof(mode), &mode };
    CTParagraphStyleRef style = CTParagraphStyleCreate(&setting, 1);
    CFAttributedStringRef string = testString(text, font, style);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
    CTFrameRef frame = testFrame(setter, width, 400);
    CFRelease(setter);
    CFRelease(string);
    CFRelease(style);
    return frame;
}

static CFRange lineRange(CTFrameRef frame, CFIndex index)
{
    CFArrayRef lines = CTFrameGetLines(frame);
    CHECK(index < CFArrayGetCount(lines));
    return CTLineGetStringRange(CFArrayGetValueAtIndex(lines, index));
}

// A separator that does not end the paragraph ends the line in every mode.
static void checkSeparators(CTFontRef font)
{
    NSString *text = @"aa\u2028bb\vcc\fdd";
    for (CTLineBreakMode mode = kCTLineBreakByWordWrapping; mode <= kCTLineBreakByTruncatingMiddle; ++mode) {
        CTFrameRef frame = modeFrame(text, font, mode, 300);
        CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 4);
        for (CFIndex i = 0; i < 4; ++i) {
            CFRange range = lineRange(frame, i);
            CHECK(range.location == 3 * i && range.length == (i == 3 ? 2 : 3));
        }
        CFRelease(frame);
        // U+0085, which a string literal cannot name
        unichar next[] = {'a', 'a', 0x0085, 'b', 'b'};
        frame = modeFrame([NSString stringWithCharacters:next length:5], font, mode, 300);
        CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 2 && lineRange(frame, 0).length == 3);
        CFRelease(frame);
    }
}

// The range of a frame can end within a word.
static void checkRangeWithinWord(CTFontRef font)
{
    CFAttributedStringRef string = testString(@"aaa bbb ccc", font, NULL);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
    CTTypesetterRef typesetter = CTFramesetterGetTypesetter(setter);
    CGFloat part = testWidth(typesetter, 4, 6, NO), whole = testWidth(typesetter, 4, 7, NO);
    const CGFloat widths[] = { (part + whole) / 2, whole + 1 };
    for (int i = 0; i < 2; ++i) {
        CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, widths[i], 300), NULL);
        CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(4, 6), path, NULL);
        CGPathRelease(path);
        CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 2 - i);
        CHECK(lineRange(frame, 0).location == 4 && lineRange(frame, 0).length == (i == 0 ? 4 : 6));
        CHECK(i == 1 || (lineRange(frame, 1).location == 8 && lineRange(frame, 1).length == 2));
        CFRelease(frame);
    }
    CFRelease(setter);
    CFRelease(string);
}

// Whitespace at the end counts for the suggested width with character wrapping only.
static void checkSuggestedWidth(CTFontRef font)
{
    for (CTLineBreakMode mode = kCTLineBreakByWordWrapping; mode <= kCTLineBreakByTruncatingMiddle; ++mode) {
        CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierLineBreakMode, sizeof(mode), &mode };
        CTParagraphStyleRef style = CTParagraphStyleCreate(&setting, 1);
        CFAttributedStringRef string = testString(@"Menu ", font, style);
        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
        CTTypesetterRef typesetter = CTFramesetterGetTypesetter(setter);
        const CGFloat limits[] = { CGFLOAT_MAX, 200 };
        for (int i = 0; i < 2; ++i) {
            CGSize size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL,
                                                                       CGSizeMake(limits[i], CGFLOAT_MAX), NULL);
            CHECK(fabs(size.width - testWidth(typesetter, 0, 5, mode != kCTLineBreakByCharWrapping)) < 0.01);
        }
        CFRelease(setter);
        CFRelease(string);
        CFRelease(style);
    }
}

// Spaces stay on the line they end with word wrapping, and only where they fit with character wrapping.
static void checkSpaces(CTFontRef font)
{
    CTFrameRef frame = modeFrame(@"aa bb", font, kCTLineBreakByWordWrapping, 23);
    CHECK(lineRange(frame, 0).length == 3 && lineRange(frame, 1).length == 2);
    CFRelease(frame);
    frame = modeFrame(@"aa bb", font, kCTLineBreakByCharWrapping, 23);
    CHECK(lineRange(frame, 0).length == 2 && lineRange(frame, 1).length == 2 && lineRange(frame, 2).length == 1);
    CFRelease(frame);
    // too narrow for one character
    frame = modeFrame(@"W  W", font, kCTLineBreakByWordWrapping, 15);
    CHECK(lineRange(frame, 0).length == 3 && lineRange(frame, 1).length == 1);
    CFRelease(frame);
    frame = modeFrame(@"W  W", font, kCTLineBreakByCharWrapping, 15);
    CHECK(lineRange(frame, 0).length == 1 && lineRange(frame, 1).length == 2 && lineRange(frame, 2).length == 1);
    CFRelease(frame);
}

// Widths that leave no room for the ellipsis (20 points wide).
static void checkNoRoom(CTFontRef font)
{
    NSString *text = @"iiiiWWWWiiii bbb";
    const CTLineBreakMode modes[] = { kCTLineBreakByTruncatingHead, kCTLineBreakByTruncatingTail };
    for (size_t i = 0; i < 2; ++i) {
        CTFrameRef frame = modeFrame(text, font, modes[i], 15);
        CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 0 && CTFrameGetVisibleStringRange(frame).length == 0);
        CFRelease(frame);
    }
    const struct { CGFloat width; CFIndex glyphs; } middle[] = { { 5, 0 }, { 10, 1 }, { 15, 1 }, { 19, 2 } };
    for (size_t i = 0; i < sizeof(middle) / sizeof(middle[0]); ++i) {
        CTFrameRef frame = modeFrame(text, font, kCTLineBreakByTruncatingMiddle, middle[i].width);
        CFArrayRef lines = CTFrameGetLines(frame);
        CHECK(CFArrayGetCount(lines) == (middle[i].glyphs ? 1 : 0));
        if (middle[i].glyphs) {
            CTLineRef line = CFArrayGetValueAtIndex(lines, 0);
            CHECK(CTLineGetGlyphCount(line) == middle[i].glyphs && lineRange(frame, 0).length == 16);
        }
        CFRelease(frame);
    }
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
    checkClippingStart(font);
    checkSeparators(font);
    checkRangeWithinWord(font);
    checkSuggestedWidth(font);
    checkSpaces(font);
    checkNoRoom(font);
    const struct BreakCase cases[] = {
        { kCTLineBreakByWordWrapping, NO }, { kCTLineBreakByCharWrapping, NO },
        { kCTLineBreakByClipping, NO }, { kCTLineBreakByTruncatingHead, NO },
        { kCTLineBreakByTruncatingTail, NO }, { kCTLineBreakByTruncatingMiddle, NO },
        { kCTLineBreakByCharWrapping, YES }
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i)
        checkCase(&cases[i], font);
    CFRelease(font);
    [pool drain];
    puts("PASS");
    return 0;
}
