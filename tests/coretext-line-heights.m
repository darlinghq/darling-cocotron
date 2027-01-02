/* Copyright (C) 2026 Lubos Dolezel */
#import "coretext-paragraph-test.h"

struct Heights {
    CGFloat multiple, minHeight, maxHeight;
    CGFloat spacing, adjustment, minSpacing, maxSpacing;
    CGFloat paragraphAfter, paragraphBefore;
    BOOL nsStyle;
};

// The leading and the adjustment, bounded by the minimum unless that is 0, and by the maximum.
static CGFloat expectedGap(CGFloat minimum, CGFloat adjustment, CGFloat maximum, CGFloat leading)
{
    CGFloat gap = leading + adjustment;
    return MIN(maximum, minimum != 0 ? MAX(minimum, gap) : gap);
}

static void checkCase(const struct Heights *item, CTFontRef font, NSString *text, CGFloat width,
                      CGFloat height, CGFloat box, CGFloat baseline)
{
    CTParagraphStyleSetting values[] = {
        { kCTParagraphStyleSpecifierLineHeightMultiple, sizeof(CGFloat), &item->multiple },
        { kCTParagraphStyleSpecifierMinimumLineHeight, sizeof(CGFloat), &item->minHeight },
        { kCTParagraphStyleSpecifierMaximumLineHeight, sizeof(CGFloat), &item->maxHeight },
        { kCTParagraphStyleSpecifierLineSpacing, sizeof(CGFloat), &item->spacing },
        { kCTParagraphStyleSpecifierLineSpacingAdjustment, sizeof(CGFloat), &item->adjustment },
        { kCTParagraphStyleSpecifierMinimumLineSpacing, sizeof(CGFloat), &item->minSpacing },
        { kCTParagraphStyleSpecifierMaximumLineSpacing, sizeof(CGFloat), &item->maxSpacing },
        { kCTParagraphStyleSpecifierParagraphSpacing, sizeof(CGFloat), &item->paragraphAfter },
        { kCTParagraphStyleSpecifierParagraphSpacingBefore, sizeof(CGFloat), &item->paragraphBefore }
    };
    CFTypeRef style;
    if (item->nsStyle) {
        NSMutableParagraphStyle *ns = [[NSMutableParagraphStyle alloc] init];
        [ns setLineSpacing:item->spacing];
        [ns setParagraphSpacing:item->paragraphAfter];
        [ns setParagraphSpacingBefore:item->paragraphBefore];
        style = (CFTypeRef)ns;
    } else {
        style = CTParagraphStyleCreate(values, sizeof(values) / sizeof(values[0]));
    }
    CHECK(style != NULL);
    CFAttributedStringRef string = testString(text, font, style);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
    CTFrameRef frame = testFrame(setter, width, height);
    CFArrayRef lines = CTFrameGetLines(frame);
    CHECK(CFArrayGetCount(lines) == 4);

    CGFloat ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font);
    CGFloat leading = MAX(0, CTFontGetLeading(font));
    // The multiple and the limits apply to the line without its leading.
    CGFloat scaled = (box - leading) * (item->multiple > 0 ? item->multiple : 1);
    CGFloat lineHeight = MAX(item->minHeight, MIN(item->maxHeight > 0 ? item->maxHeight : scaled, scaled));
    CGFloat firstTop = baseline + scaled - (box - leading);
    if (lineHeight != scaled) {
        firstTop += floor((lineHeight - scaled) / 2);
        ascent = firstTop;
        descent = lineHeight - ascent;
    }
    // The CT settings above put MinimumLineSpacing after LineSpacing.
    CGFloat gap = expectedGap(item->nsStyle ? item->spacing : item->minSpacing, item->adjustment,
                              item->maxSpacing, leading);
    CGFloat paragraphGap = item->paragraphAfter + item->paragraphBefore;
    CGFloat top = 0;
    for (CFIndex i = 0; i < 4; ++i) {
        top = firstTop + i * (lineHeight + gap) + (i >= 2 ? paragraphGap : 0);
        CGFloat a, d, l;
        CTLineGetTypographicBounds(CFArrayGetValueAtIndex(lines, i), &a, &d, &l);
        CHECK(fabs(frameTop(frame, i, height) - top) < 0.03);
        CHECK(fabs(a - ascent) < 0.03 && fabs(d - descent) < 0.03 && fabs(l - leading) < 0.03);
    }
    CFRange fit;
    CGSize size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL,
                                                               CGSizeMake(width, CGFLOAT_MAX), &fit);
    CHECK(fit.length == (CFIndex)[text length]);
    // The size ends at the last descent. Without height settings Darling adds the leading instead of rounding up.
    BOOL sized = item->multiple > 0 || item->minHeight > 0 || item->maxHeight > 0;
    CGFloat bottom = top + descent;
    CHECK(size.height > bottom - 0.03 && size.height < bottom + 1.03);
    CHECK(!sized || fabs(size.height - ceil(bottom - 0.01)) < 0.03);
    if (gap >= 0 && paragraphGap >= 0) {
        CGFloat low = lineHeight + (lineHeight + gap) / 2;
        CTFrameRef lowFrame = testFrame(setter, width, low);
        size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL,
                                                            CGSizeMake(width, low), &fit);
        CHECK(CFArrayGetCount(CTFrameGetLines(lowFrame)) == 1);
        CHECK(fit.length == 4 && CTFrameGetVisibleStringRange(lowFrame).length == 4);
        CHECK(size.height > firstTop + descent - 0.03 && size.height < firstTop + descent + 1.03);
        CFRelease(lowFrame);
    }
    CFRelease(frame);
    CFRelease(setter);
    CFRelease(string);
    CFRelease(style);
}

static void checkSpacing(CFAttributedStringRef plain, CTFrameRef control, CGFloat leading, CGFloat width,
                         CGFloat height)
{
    const CTParagraphStyleSpecifier legacy = kCTParagraphStyleSpecifierLineSpacing;
    const CTParagraphStyleSpecifier minimum = kCTParagraphStyleSpecifierMinimumLineSpacing;
    const CTParagraphStyleSpecifier maximum = kCTParagraphStyleSpecifierMaximumLineSpacing;
    const CTParagraphStyleSpecifier adjustment = kCTParagraphStyleSpecifierLineSpacingAdjustment;
    const CTParagraphStyleSpecifier getters[] = { legacy, minimum, adjustment, maximum };
    const CGFloat defaultMax = 10000000;
    CGFloat box = frameTop(control, 1, height) - frameTop(control, 0, height);
    const struct {
        CTParagraphStyleSpecifier first, second;
        CGFloat firstValue, secondValue;
        CGFloat expectedMin, expectedAdjustment, expectedMax;
        CFIndex start, length;
    } cases[] = {
        { legacy, minimum, 5, 0, 0, 0, defaultMax, 0, 15 },
        { minimum, legacy, 0, 5, 5, 0, defaultMax, 0, 15 },
        { legacy, minimum, 5, 2, 2, 0, defaultMax, 0, 15 },
        { minimum, legacy, 2, 5, 5, 0, defaultMax, 0, 15 },
        { legacy, minimum, 5, 9, 9, 0, defaultMax, 0, 15 },
        { minimum, legacy, 9, 5, 5, 0, defaultMax, 0, 15 },
        { legacy, adjustment, 5, 3, 5, 3, defaultMax, 0, 15 },
        { legacy, maximum, 5, 2, 5, 0, 2, 0, 15 },
        { adjustment, minimum, 5, 9, 9, 5, defaultMax, 0, 15 },
        { adjustment, maximum, 5, 2, 0, 5, 2, 0, 15 },
        { adjustment, 0, -5, 0, 0, -5, defaultMax, 0, 15 },
        { adjustment, 0, -2 * box, 0, 0, -2 * box, defaultMax, 0, 15 },
        /* A minimum of 0 does not bound a negative adjustment, any other one does. */
        { minimum, adjustment, 0, -5, 0, -5, defaultMax, 0, 15 },
        { adjustment, minimum, -5, 0, 0, -5, defaultMax, 0, 15 },
        { legacy, adjustment, 0, -5, 0, -5, defaultMax, 0, 15 },
        { minimum, adjustment, 2, -5, 2, -5, defaultMax, 0, 15 },
        { minimum, adjustment, -3, -5, -3, -5, defaultMax, 0, 15 },
        { minimum, adjustment, -3, -1, -3, -1, defaultMax, 0, 15 },
        { adjustment, maximum, -1, -3, 0, -1, -3, 0, 15 },
        { maximum, legacy, 0, 5, 5, 0, 0, 0, 15 },
        { legacy, 0, 5, 0, 5, 0, defaultMax, 0, 1 },
        { legacy, 0, 5, 0, 5, 0, defaultMax, 4, 4 }
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) {
        CTParagraphStyleSetting settings[] = {
            { cases[i].first, sizeof(CGFloat), &cases[i].firstValue },
            { cases[i].second, sizeof(CGFloat), &cases[i].secondValue }
        };
        CTParagraphStyleRef style = CTParagraphStyleCreate(settings, cases[i].second ? 2 : 1);
        CHECK(style != NULL);
        const CGFloat expected[] = { cases[i].expectedMin, cases[i].expectedMin,
                                     cases[i].expectedAdjustment, cases[i].expectedMax };
        for (size_t j = 0; j < sizeof(getters) / sizeof(getters[0]); ++j) {
            CGFloat value;
            CHECK(CTParagraphStyleGetValueForSpecifier(style, getters[j], sizeof(value), &value));
            CHECK(fabs(value - expected[j]) < 0.01);
        }
        CFRange range = CFRangeMake(cases[i].start, cases[i].length);
        CFMutableAttributedStringRef text = CFAttributedStringCreateMutableCopy(NULL, 0, plain);
        CFAttributedStringSetAttribute(text, range, kCTParagraphStyleAttributeName, style);
        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(text);
        CTFrameRef frame = testFrame(setter, width, height);
        CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 4);
        CGFloat gap = expectedGap(cases[i].expectedMin, cases[i].expectedAdjustment, cases[i].expectedMax, leading)
                - leading;
        CGFloat shift = 0;
        for (CFIndex j = 0; j < 4; ++j) {
            CTLineRef line = CFArrayGetValueAtIndex(CTFrameGetLines(control), j);
            CFIndex start = CTLineGetStringRange(line).location;
            CHECK(fabs(frameTop(frame, j, height) - frameTop(control, j, height) - shift) < 0.03);
            if (j < 3 && start >= range.location && start < range.location + range.length)
                shift += gap;
        }
        CFRange fit;
        CGSize size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL,
                                                                   CGSizeMake(width, height), &fit);
        CHECK(fit.length == CFAttributedStringGetLength(plain));
        CHECK(fabs(size.height - (4 * box + shift)) < 1);
        CFRelease(frame);
        CFRelease(setter);
        CFRelease(text);
        CFRelease(style);
    }
}

static void checkLineStarts(CTFontRef font, CGFloat leading, CGFloat width, CGFloat height, CGFloat box, CGFloat baseline)
{
    const CGFloat firstSpacing = 5;
    const CGFloat secondSpacing[] = { 0, 8, 2 };
    for (size_t i = 0; i < sizeof(secondSpacing) / sizeof(secondSpacing[0]); ++i) {
        NSMutableParagraphStyle *first = [[NSMutableParagraphStyle alloc] init];
        [first setLineSpacing:firstSpacing];
        CFAttributedStringRef plain = testString(@"aaa bbb", font, NULL);
        CFMutableAttributedStringRef text = CFAttributedStringCreateMutableCopy(NULL, 0, plain);
        CFAttributedStringSetAttribute(text, CFRangeMake(0, 1), kCTParagraphStyleAttributeName, (CFTypeRef)first);
        if (secondSpacing[i] > 0) {
            NSMutableParagraphStyle *second = [[NSMutableParagraphStyle alloc] init];
            [second setLineSpacing:secondSpacing[i]];
            CFAttributedStringSetAttribute(text, CFRangeMake(4, 1), kCTParagraphStyleAttributeName, (CFTypeRef)second);
            [second release];
        }
        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(text);
        CTFrameRef frame = testFrame(setter, width, height);
        CFArrayRef lines = CTFrameGetLines(frame);
        CHECK(CFArrayGetCount(lines) == 2);
        CHECK(CTLineGetStringRange(CFArrayGetValueAtIndex(lines, 1)).location == 4);
        CHECK(fabs(frameTop(frame, 0, height) - baseline) < 0.03);
        // The upper line supplies spacing even when the lower value is larger.
        CHECK(fabs(frameTop(frame, 1, height) - (baseline + box - leading + firstSpacing)) < 0.03);
        CFRange fit;
        CGSize size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL,
                                                                   CGSizeMake(width, height), &fit);
        CHECK(fit.length == 7 && fabs(size.height - (2 * box - leading + firstSpacing)) < 1);
        CFRelease(frame);
        CFRelease(setter);
        CFRelease(text);
        CFRelease(plain);
        [first release];
    }
}

static void checkParagraphBoundary(CFAttributedStringRef plain, CTFrameRef control, CGFloat width, CGFloat height)
{
    CFArrayRef lines = CTFrameGetLines(control);
    CFIndex last = CTLineGetStringRange(CFArrayGetValueAtIndex(lines, 1)).location;
    CFIndex next = CTLineGetStringRange(CFArrayGetValueAtIndex(lines, 2)).location;
    CGFloat amount = (frameTop(control, 1, height) - frameTop(control, 0, height)) / 2;
    const struct {
        CTParagraphStyleSpecifier spec;
        CFIndex index;
        CGFloat shift;
    } cases[] = {
        { kCTParagraphStyleSpecifierParagraphSpacing, 0, 0 },
        { kCTParagraphStyleSpecifierParagraphSpacing, last, amount },
        { kCTParagraphStyleSpecifierParagraphSpacing, next - 1, 0 },
        { kCTParagraphStyleSpecifierParagraphSpacingBefore, last, 0 },
        { kCTParagraphStyleSpecifierParagraphSpacingBefore, next, amount },
        { kCTParagraphStyleSpecifierParagraphSpacingBefore, next + 1, 0 }
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) {
        CTParagraphStyleSetting setting = { cases[i].spec, sizeof(amount), &amount };
        CTParagraphStyleRef style = CTParagraphStyleCreate(&setting, 1);
        CFMutableAttributedStringRef text = CFAttributedStringCreateMutableCopy(NULL, 0, plain);
        CFAttributedStringSetAttribute(text, CFRangeMake(cases[i].index, 1), kCTParagraphStyleAttributeName, style);
        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(text);
        CTFrameRef frame = testFrame(setter, width, height);
        CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 4);
        for (CFIndex j = 0; j < 4; ++j) {
            CGFloat expected = frameTop(control, j, height) + (j >= 2 ? cases[i].shift : 0);
            CHECK(fabs(frameTop(frame, j, height) - expected) < 0.03);
        }
        CFRelease(frame);
        CFRelease(setter);
        CFRelease(text);
        CFRelease(style);
    }
}

// Which character of a line supplies its height settings.
static void checkHeightCharacter(CFAttributedStringRef plain, CTFrameRef control, CGFloat width, CGFloat height)
{
    CFArrayRef lines = CTFrameGetLines(control);
    CFIndex second = CTLineGetStringRange(CFArrayGetValueAtIndex(lines, 1)).location;
    CGFloat box = frameTop(control, 1, height) - frameTop(control, 0, height);
    const struct {
        CTParagraphStyleSpecifier spec;
        CGFloat value;
    } settings[] = {
        { kCTParagraphStyleSpecifierLineHeightMultiple, 1.5 },
        { kCTParagraphStyleSpecifierMinimumLineHeight, 2 * box },
        { kCTParagraphStyleSpecifierMaximumLineHeight, box / 2 }
    };
    for (size_t i = 0; i < sizeof(settings) / sizeof(settings[0]); ++i) {
        for (CFIndex index = second - 1; index <= second + 1; ++index) {
            CTParagraphStyleSetting setting = { settings[i].spec, sizeof(CGFloat), &settings[i].value };
            CTParagraphStyleRef style = CTParagraphStyleCreate(&setting, 1);
            CFMutableAttributedStringRef text = CFAttributedStringCreateMutableCopy(NULL, 0, plain);
            CFAttributedStringSetAttribute(text, CFRangeMake(index, 1), kCTParagraphStyleAttributeName, style);
            CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(text);
            CTFrameRef frame = testFrame(setter, width, height);
            CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 4);
            CHECK(fabs(frameTop(frame, 0, height) - frameTop(control, 0, height)) < 0.03);
            CGFloat moved = frameTop(frame, 1, height) - frameTop(control, 1, height);
            CGFloat below = frameTop(frame, 2, height) - frameTop(control, 2, height);
            if (index != second)
                CHECK(fabs(moved) < 0.03 && fabs(below) < 0.03);
            else if (settings[i].value < box && settings[i].spec == kCTParagraphStyleSpecifierMaximumLineHeight)
                CHECK(moved < -1 && below < moved - 1);
            else
                CHECK(moved > 1 && below >= moved - 0.03);
            CFRelease(frame);
            CFRelease(setter);
            CFRelease(text);
            CFRelease(style);
        }
    }
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *text = @"aaa bbb\nccc ddd";
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
    CFAttributedStringRef string = testString(text, font, NULL);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
    CTTypesetterRef typesetter = CTFramesetterGetTypesetter(setter);
    CGFloat width = 2 + MAX(MAX(testWidth(typesetter, 0, 4, NO), testWidth(typesetter, 4, 4, NO)),
                           MAX(testWidth(typesetter, 8, 4, NO), testWidth(typesetter, 12, 3, NO)));
    CGFloat height = 600;
    CTFrameRef frame = testFrame(setter, width, height);
    CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 4);
    /* The captures establish the adjustments. The default box includes platform font padding. */
    CGFloat baseline = frameTop(frame, 0, height);
    CGFloat box = frameTop(frame, 1, height) - baseline;
    CHECK(box >= CTFontGetAscent(font) + CTFontGetDescent(font) - 0.03);
    CGFloat leading = MAX(0, CTFontGetLeading(font));
    checkSpacing(string, frame, leading, width, height);
    checkLineStarts(font, leading, width, height, box, baseline);
    checkParagraphBoundary(string, frame, width, height);
    checkHeightCharacter(string, frame, width, height);
    const struct Heights cases[] = {
        { 0, 0, 0, 5, 0, 0, 100, 0, 0, NO },
        { 0, 0, 0, 0, 6, 10, 30, 0, 0, NO },
        { 0, 0, 0, 0, -5, 0, 100, 0, 0, NO },
        { 0, 0, 0, 0, -2 * box, 0, 100, 0, 0, NO },
        { 1.5, 0, 0, 0, 6, 0, 100, 0, 0, NO },
        { 0.5, 0, 0, 0, 0, 0, 100, 0, 0, NO },
        { 0.9, 0, 0, 0, 0, 0, 100, 0, 0, NO },
        { 1.1, 33, 0, 0, 0, 0, 100, 0, 0, NO },
        { 0, 30.5, 0, 0, 0, 0, 100, 0, 0, NO },
        { 0, 0, 20.3, 0, 0, 0, 100, 0, 0, NO },
        { 1.5, 0, box + 1, 0, 0, 0, 100, 0, 0, NO },
        { 0, box + 10, box - 2, 0, 0, 0, 100, 0, 0, NO },
        { 0, 0, 0, 5, 0, 0, 100, 10, 30, YES }
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i)
        checkCase(&cases[i], font, text, width, height, box, baseline);
    CFRelease(frame);
    CFRelease(setter);
    CFRelease(string);
    CFRelease(font);
    [pool drain];
    puts("PASS");
    return 0;
}
