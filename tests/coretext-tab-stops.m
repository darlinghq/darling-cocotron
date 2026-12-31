/* Copyright (C) 2026 Lubos Dolezel */
#import "coretext-paragraph-test.h"
#if __has_include(<AppKit/NSTextTab.h>)
#import <AppKit/NSTextTab.h>
#endif

struct TabCase {
    CTTextAlignment alignment;
    CGFloat fraction, interval, offset;
    BOOL nsStyle, explicitStops;
};

static void checkCase(const struct TabCase *item, CTFontRef font)
{
    NSString *text = @"aaa\tbb\tc\tdddd\n\nee";
    CFAttributedStringRef plain = testString(text, font, NULL);
    CTTypesetterRef reference = CTTypesetterCreateWithAttributedString(plain);
    CGFloat a = testWidth(reference, 0, 3, NO), b = testWidth(reference, 4, 2, NO);
    CGFloat c = testWidth(reference, 7, 1, NO), d = testWidth(reference, 9, 4, NO);
    CGFloat first = ceil(a + b + 5), last = ceil(first + b + c + 5);
    BOOL unstyled = !item->explicitStops && item->interval == 0;
    CFTypeRef style = NULL;
    if (item->nsStyle) {
        NSMutableParagraphStyle *ns = [[NSMutableParagraphStyle alloc] init];
        NSDictionary *options = [NSDictionary dictionary];
        NSTextTab *one = [[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentCenter location:first options:options];
        NSTextTab *two = [[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentCenter location:last options:options];
        [ns setTabStops:[NSArray arrayWithObjects:one, two, nil]];
        [ns setDefaultTabInterval:item->interval];
        [one release];
        [two release];
        style = (CFTypeRef)ns;
    } else if (!unstyled) {
        const void *stops[] = { NULL, NULL };
        if (item->explicitStops) {
            stops[0] = CTTextTabCreate(item->alignment, first, NULL);
            stops[1] = CTTextTabCreate(item->alignment, last, NULL);
        }
        CFArrayRef tabs = CFArrayCreate(NULL, stops, item->explicitStops ? 2 : 0, &kCFTypeArrayCallBacks);
        CTParagraphStyleSetting settings[] = {
            { kCTParagraphStyleSpecifierTabStops, sizeof(tabs), &tabs },
            { kCTParagraphStyleSpecifierDefaultTabInterval, sizeof(item->interval), &item->interval }
        };
        style = CTParagraphStyleCreate(settings, sizeof(settings) / sizeof(settings[0]));
        CFRelease(tabs);
        if (item->explicitStops) {
            CFRelease(stops[0]);
            CFRelease(stops[1]);
        }
    }
    CHECK(unstyled || style != NULL);
    CFAttributedStringRef string = testString(text, font, style);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
    CTTypesetterRef typesetter = CTFramesetterGetTypesetter(setter);
    CGFloat interval = unstyled ? 28 : item->interval;
    CGFloat firstStart = item->explicitStops ? first - b * item->fraction : (floor(a / interval) + 1) * interval;
    CGFloat secondStart = item->explicitStops ? last - c * item->fraction
                         : (floor((firstStart + b) / interval) + 1) * interval;
    CGFloat thirdStart = secondStart + c;
    if (interval > 0) thirdStart = (floor(thirdStart / interval) + 1) * interval;
    CGFloat width = thirdStart + d;
    CTFrameRef frame = testFrame(setter, width + 20, 400);
    CFArrayRef lines = CTFrameGetLines(frame);
    CHECK(CFArrayGetCount(lines) == 3);
    CTLineRef line = CFArrayGetValueAtIndex(lines, 0);
    CHECK(fabs(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - width) < 0.03);
    CHECK(fabs(CTLineGetOffsetForStringIndex(line, 4, NULL) - firstStart) < 0.03);
    CHECK(fabs(CTLineGetOffsetForStringIndex(line, 7, NULL) - secondStart) < 0.03);
    CHECK(fabs(CTLineGetOffsetForStringIndex(line, 9, NULL) - thirdStart) < 0.03);
    line = CTTypesetterCreateLineWithOffset(typesetter, CFRangeMake(0, 14), item->offset);
    CHECK(line != NULL);
    CHECK(fabs(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - (width - item->offset)) < 0.03);
    CHECK(CTTypesetterSuggestLineBreakWithOffset(typesetter, 0, width - item->offset + 2, item->offset) == 14);
    CFRelease(line);
    CFRelease(frame);
    CFRelease(setter);
    CFRelease(string);
    if (style) CFRelease(style);
    CFRelease(reference);
    CFRelease(plain);
}

static CTParagraphStyleRef leftStop(CGFloat location)
{
    CTTextTabRef tab = CTTextTabCreate(kCTTextAlignmentLeft, location, NULL);
    const void *values[] = { tab };
    CFArrayRef stops = CFArrayCreate(NULL, values, 1, &kCFTypeArrayCallBacks);
    CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierTabStops, sizeof(stops), &stops };
    CTParagraphStyleRef style = CTParagraphStyleCreate(&setting, 1);
    CFRelease(stops);
    CFRelease(tab);
    return style;
}

static void checkTabCharacter(CTFontRef font)
{
    CFAttributedStringRef plain = testString(@"aaaa b\tc", font, NULL);
    CTTypesetterRef reference = CTTypesetterCreateWithAttributedString(plain);
    CGFloat width = testWidth(reference, 0, 5, NO) + testWidth(reference, 4, 1, NO) / 2;
    CGFloat prefix = testWidth(reference, 5, 1, NO);
    CGFloat field = testWidth(reference, 7, 1, NO);
    CGFloat room = width - prefix - field;
    CHECK(room > 0);
    CGFloat early = prefix + room / 3, late = prefix + 2 * room / 3;
    CTParagraphStyleRef base = leftStop(early), changed = leftStop(late);
    const CFIndex positions[] = { 0, 5, 6, 7 };
    for (size_t i = 0; i < sizeof(positions) / sizeof(positions[0]); ++i) {
        CFMutableAttributedStringRef text = CFAttributedStringCreateMutableCopy(NULL, 0, plain);
        CFAttributedStringSetAttribute(text, CFRangeMake(0, 8), kCTParagraphStyleAttributeName, base);
        CFAttributedStringSetAttribute(text, CFRangeMake(positions[i], 1), kCTParagraphStyleAttributeName, changed);
        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(text);
        CTFrameRef frame = testFrame(setter, width, 400);
        CFArrayRef lines = CTFrameGetLines(frame);
        CHECK(CFArrayGetCount(lines) == 2);
        CTLineRef line = CFArrayGetValueAtIndex(lines, 1);
        CHECK(CTLineGetStringRange(line).location == 5);
        CGFloat expected = positions[i] == 6 ? late : early;
        CHECK(fabs(CTLineGetOffsetForStringIndex(line, 7, NULL) - expected) < 0.03);
        CHECK(fabs(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - expected - field) < 0.03);
        CFRelease(frame);
        CFRelease(setter);
        CFRelease(text);
    }
    CFRelease(changed);
    CFRelease(base);
    CFRelease(reference);
    CFRelease(plain);
}

static CTLineRef tabLine(NSString *text, CTFontRef font, CTTextAlignment alignment, const CGFloat *locations,
                         CFIndex count, CGFloat interval)
{
    CFMutableArrayRef stops = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < count; ++i) {
        CTTextTabRef tab = CTTextTabCreate(alignment, locations[i], NULL);
        CFArrayAppendValue(stops, tab);
        CFRelease(tab);
    }
    CTParagraphStyleSetting settings[] = {
        { kCTParagraphStyleSpecifierDefaultTabInterval, sizeof(interval), &interval },
        { kCTParagraphStyleSpecifierTabStops, sizeof(stops), &stops }
    };
    CTParagraphStyleRef style = CTParagraphStyleCreate(settings, locations ? 2 : 1);
    CFAttributedStringRef string = testString(text, font, style);
    CTLineRef line = CTLineCreateWithAttributedString(string);
    CHECK(line != NULL);
    CFRelease(string);
    CFRelease(style);
    CFRelease(stops);
    return line;
}

static void checkOffset(CTLineRef line, CFIndex index, CGFloat expected)
{
    CHECK(fabs(CTLineGetOffsetForStringIndex(line, index, NULL) - expected) < 0.03);
}

// Tabs after the last stop, and fields that are too wide for their stop.
static void checkLastStop(CTFontRef font)
{
    NSString *many = @"a\tb\tc\td\te\tf\tg\th\ti\tj\tk\tl\tm\tn";
    CGFloat stops[] = { 60, 110 };
    CTLineRef line = tabLine(many, font, kCTTextAlignmentLeft, NULL, 0, 0);
    CGFloat m = CTLineGetOffsetForStringIndex(line, 25, NULL) - CTLineGetOffsetForStringIndex(line, 24, NULL);
    checkOffset(line, 24, 12 * 28);
    checkOffset(line, 26, 12 * 28 + m); // no thirteenth stop
    CFRelease(line);
    line = tabLine(many, font, kCTTextAlignmentLeft, NULL, 0, 40);
    checkOffset(line, 24, 12 * 28);
    checkOffset(line, 26, 12 * 28 + 40);
    CFRelease(line);
    line = tabLine(@"a\tb\tc\td", font, kCTTextAlignmentLeft, stops, 2, 40);
    checkOffset(line, 4, 110);
    checkOffset(line, 6, 150);
    CFRelease(line);

    CGFloat wide[] = { 45, 110, 160 };
    line = tabLine(@"aaa\tbbbbbbbb\tcc", font, kCTTextAlignmentRight, wide, 3, 0);
    CGFloat before = CTLineGetOffsetForStringIndex(line, 3, NULL);
    CGFloat field = CTLineGetOffsetForStringIndex(line, 12, NULL) - CTLineGetOffsetForStringIndex(line, 4, NULL);
    CHECK(before < 45 && before + field > 110 && before + field < 160);
    checkOffset(line, 4, before);
    CHECK(fabs(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - 160) < 0.03);
    CFRelease(line);
}

// The tab itself supplies the default interval, in a frame and in a line of its own.
static void checkIntervalCharacter(CTFontRef font)
{
    for (CFIndex index = 2; index <= 4; ++index) {
        CFArrayRef none = CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
        CFMutableAttributedStringRef text = CFAttributedStringCreateMutable(NULL, 0);
        CFAttributedStringReplaceString(text, CFRangeMake(0, 0), CFSTR("aaa\tbb"));
        CFAttributedStringSetAttribute(text, CFRangeMake(0, 6), kCTFontAttributeName, font);
        for (int i = 0; i < 2; ++i) {
            CGFloat interval = i == 0 ? 40 : 70;
            CTParagraphStyleSetting settings[] = {
                { kCTParagraphStyleSpecifierDefaultTabInterval, sizeof(interval), &interval },
                { kCTParagraphStyleSpecifierTabStops, sizeof(none), &none }
            };
            CTParagraphStyleRef style = CTParagraphStyleCreate(settings, 2);
            CFAttributedStringSetAttribute(text, i == 0 ? CFRangeMake(0, 6) : CFRangeMake(index, 1),
                                           kCTParagraphStyleAttributeName, style);
            CFRelease(style);
        }
        CGFloat expected = index == 3 ? 70 : 40;
        CTLineRef line = CTLineCreateWithAttributedString(text);
        checkOffset(line, 4, expected);
        CFRelease(line);
        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(text);
        CTFrameRef frame = testFrame(setter, 500, 400);
        checkOffset(CFArrayGetValueAtIndex(CTFrameGetLines(frame), 0), 4, expected);
        CFRelease(frame);
        CFRelease(setter);
        CFRelease(text);
        CFRelease(none);
    }
}

static CGFloat runLeft(CTLineRef line, CFIndex index, CGFloat *width)
{
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex i = 0; i < CFArrayGetCount(runs); ++i) {
        CTRunRef run = CFArrayGetValueAtIndex(runs, i);
        CFRange range = CTRunGetStringRange(run);
        if (index < range.location || index >= range.location + range.length)
            continue;
        CGPoint position;
        CTRunGetPositions(run, CFRangeMake(0, 1), &position);
        *width = CTRunGetTypographicBounds(run, CFRangeMake(0, 0), NULL, NULL, NULL);
        return position.x;
    }
    CHECK(!"no run");
    return 0;
}

// The stops of a right-to-left line are measured from its right edge.
static void checkRightToLeft(CTFontRef font)
{
    NSString *text = @"\u05d0\u05d1\t\u05d2\u05d3";
    CGFloat stop = 90;
    const struct { CTTextAlignment alignment; CGFloat fraction; } cases[] = {
        { kCTTextAlignmentRight, 0 }, { kCTTextAlignmentNatural, 0 }, { kCTTextAlignmentCenter, 0.5 },
        { kCTTextAlignmentLeft, 1 }
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) {
        CTLineRef line = tabLine(text, font, cases[i].alignment, &stop, 1, 0);
        CGFloat field, before;
        CGFloat total = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        CHECK(fabs(runLeft(line, 3, &field)) < 0.03);
        CHECK(fabs(total - field - (stop - field * cases[i].fraction)) < 0.03);
        CGFloat left = runLeft(line, 0, &before);
        CHECK(fabs(left + before - total) < 0.03);
        CFRelease(line);
    }
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
    checkTabCharacter(font);
    checkLastStop(font);
    checkIntervalCharacter(font);
    checkRightToLeft(font);
    const struct TabCase cases[] = {
        { kCTTextAlignmentLeft, 0, 0, 3, NO, YES },
        { kCTTextAlignmentCenter, 0.5, 0, 0, NO, YES },
        { kCTTextAlignmentRight, 1, 0, 0, NO, YES },
        { kCTTextAlignmentNatural, 0, 0, 0, NO, YES },
        { kCTTextAlignmentLeft, 0, 0, 0, NO, NO },
        { kCTTextAlignmentLeft, 0, 40, 0, NO, NO },
        { kCTTextAlignmentCenter, 0.5, 0, 0, YES, YES }
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i)
        checkCase(&cases[i], font);
    CFRelease(font);
    [pool drain];
    puts("PASS");
    return 0;
}
