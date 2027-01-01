/* Copyright (C) 2026 Lubos Dolezel */
#import "coretext-paragraph-test.h"

struct Indents {
    CGFloat first, head, tail;
    CTTextAlignment alignment;
    BOOL nsStyle;
    BOOL differentSecond;
};

/* The fixture has ASCII words. Use the actual shaped advances of each candidate break. */
static CFIndex expectedBreak(CTTypesetterRef typesetter, NSString *text, CFIndex start, CFIndex end, CGFloat width)
{
    CFIndex cluster = start, word = start;
    for (CFIndex next = start + 1; next <= end; ++next) {
        if (next != start + 1 && testWidth(typesetter, start, next - start, YES) > width)
            break;
        cluster = next;
        unichar previous = [text characterAtIndex:next - 1];
        if (next == end || previous == ' ' || previous == '\n') word = next;
    }
    if (word > start) return word;
    while (cluster < end && ([text characterAtIndex:cluster] == ' ' || [text characterAtIndex:cluster] == '\n'))
        ++cluster;
    return cluster;
}

static void checkCase(const struct Indents *item, CTFontRef font, NSString *text, CTTypesetterRef reference,
                      CGFloat width, CGFloat height)
{
    CTParagraphStyleSetting settings[] = {
        { kCTParagraphStyleSpecifierFirstLineHeadIndent, sizeof(item->first), &item->first },
        { kCTParagraphStyleSpecifierHeadIndent, sizeof(item->head), &item->head },
        { kCTParagraphStyleSpecifierTailIndent, sizeof(item->tail), &item->tail },
        { kCTParagraphStyleSpecifierAlignment, sizeof(item->alignment), &item->alignment }
    };
    CFTypeRef style;
    if (item->nsStyle) {
        NSMutableParagraphStyle *ns = [[NSMutableParagraphStyle alloc] init];
        [ns setFirstLineHeadIndent:item->first];
        [ns setHeadIndent:item->head];
        [ns setTailIndent:item->tail];
        [ns setAlignment:NSTextAlignmentCenter];
        style = (CFTypeRef)ns;
    } else {
        style = CTParagraphStyleCreate(settings, sizeof(settings) / sizeof(settings[0]));
    }
    CHECK(style != NULL);
    CFAttributedStringRef string = testString(text, font, style);
    const struct Indents plain = { 0, 0, 0, kCTTextAlignmentLeft, NO, NO };
    const struct Indents other = { 0, 7, -3, kCTTextAlignmentRight, NO, NO };
    CFIndex second = 0;
    if (item->nsStyle) {
        // Leave the continuation unstyled except for the optional second line start.
        CFMutableAttributedStringRef split = CFAttributedStringCreateMutableCopy(NULL, 0, string);
        CFAttributedStringRemoveAttribute(split, CFRangeMake(1, 15), kCTParagraphStyleAttributeName);
        CFAttributedStringRemoveAttribute(split, CFRangeMake(17, [text length] - 17), kCTParagraphStyleAttributeName);
        if (item->differentSecond) {
            second = expectedBreak(reference, text, 0, 16, width + item->tail - item->first);
            CHECK(second < 16);
            CTParagraphStyleSetting continuation[] = {
                { kCTParagraphStyleSpecifierHeadIndent, sizeof(other.head), &other.head },
                { kCTParagraphStyleSpecifierTailIndent, sizeof(other.tail), &other.tail },
                { kCTParagraphStyleSpecifierAlignment, sizeof(other.alignment), &other.alignment }
            };
            CTParagraphStyleRef next = CTParagraphStyleCreate(continuation, 3);
            CHECK(next != NULL);
            CFAttributedStringSetAttribute(split, CFRangeMake(second, 1), kCTParagraphStyleAttributeName, next);
            CFRelease(next);
        }
        CFRelease(string);
        string = split;
    }
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
    CTFrameRef frame = testFrame(setter, width, height);
    CFArrayRef lines = CTFrameGetLines(frame);
    CGFloat suggestedWidth = 0;
    CFIndex start = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(lines); ++i) {
        CFIndex paragraphEnd = start < 16 ? 16 : [text length];
        const struct Indents *current = item;
        if (item->nsStyle && start != 0 && start != 16)
            current = item->differentSecond && start == second ? &other : &plain;
        CGFloat head = start == 0 || start == 16 ? current->first : current->head;
        CGFloat right = current->tail > 0 ? current->tail : width + current->tail;
        CFIndex end = expectedBreak(reference, text, start, paragraphEnd, right - head);
        CTLineRef line = CFArrayGetValueAtIndex(lines, i);
        CFRange range = CTLineGetStringRange(line);
        CHECK(range.location == start && range.length == end - start);
        CGFloat content = testWidth(reference, start, end - start, YES);
        CGFloat flush = current->alignment == kCTTextAlignmentCenter ? 0.5 : current->alignment == kCTTextAlignmentRight;
        CGPoint origin;
        CTFrameGetLineOrigins(frame, CFRangeMake(i, 1), &origin);
        CHECK(fabs(origin.x - (head + flush * (right - head - content))) < 0.03);
        if (current->alignment == kCTTextAlignmentJustified && end < paragraphEnd && content < right - head) {
            CHECK(fabs(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - (right - head)) < 0.03);
            CHECK(fabs(CTLineGetTrailingWhitespaceWidth(line)) < 0.03);
            content = right - head;
        }
        suggestedWidth = MAX(suggestedWidth, content + head - MIN(current->tail, 0));
        start = end;
    }
    CFRange fit;
    CGSize size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL,
                                                               CGSizeMake(width, height), &fit);
    CHECK(start == (CFIndex)[text length]);
    CHECK(fit.length == start && CTFrameGetVisibleStringRange(frame).length == start);
    CHECK(fabs(size.width - suggestedWidth) < 0.03);
    CFRelease(frame);
    CFRelease(setter);
    CFRelease(string);
    CFRelease(style);
}

// The head indents of a right-to-left line are at its right.
static void checkRightToLeft(CTFontRef font)
{
    CFAttributedStringRef plain = testString(@"\u05d0\u05d1\u05d2 \u05d3\u05d4\u05d5", font, NULL);
    CTTypesetterRef reference = CTTypesetterCreateWithAttributedString(plain);
    const CGFloat first = 5, head = 12;
    CGFloat width = head + 2 + MAX(testWidth(reference, 0, 4, YES), testWidth(reference, 4, 3, YES));
    const struct { CTTextAlignment alignment; CGFloat flush; } cases[] = {
        { kCTTextAlignmentLeft, 0 }, { kCTTextAlignmentRight, 1 }, { kCTTextAlignmentNatural, 1 },
        { kCTTextAlignmentCenter, 0.5 }
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) {
        CTParagraphStyleSetting settings[] = {
            { kCTParagraphStyleSpecifierFirstLineHeadIndent, sizeof(first), &first },
            { kCTParagraphStyleSpecifierHeadIndent, sizeof(head), &head },
            { kCTParagraphStyleSpecifierAlignment, sizeof(CTTextAlignment), &cases[i].alignment }
        };
        CTParagraphStyleRef style = CTParagraphStyleCreate(settings, 3);
        CFAttributedStringRef string = testString((NSString *)CFAttributedStringGetString(plain), font, style);
        CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(string);
        CTFrameRef frame = testFrame(setter, width, 400);
        CHECK(CFArrayGetCount(CTFrameGetLines(frame)) == 2);
        for (CFIndex line = 0; line < 2; ++line) {
            CGPoint origin;
            CTFrameGetLineOrigins(frame, CFRangeMake(line, 1), &origin);
            CGFloat room = width - (line == 0 ? first : head);
            CGFloat content = testWidth(reference, line * 4, line == 0 ? 4 : 3, YES);
            CHECK(fabs(origin.x - cases[i].flush * (room - content)) < 0.03);
        }
        CFRelease(frame);
        CFRelease(setter);
        CFRelease(string);
        CFRelease(style);
    }
    CFRelease(reference);
    CFRelease(plain);
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *text = @"aaa bbb ccc ddd\neee fff ggg hhh iii";
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
    CFAttributedStringRef string = testString(text, font, NULL);
    CTTypesetterRef reference = CTTypesetterCreateWithAttributedString(string);
    CGFloat width = testWidth(reference, 0, 11, YES) + 2;
    const struct Indents cases[] = {
        { 4, 9, -5, kCTTextAlignmentLeft, NO, NO },
        { 0, 0, width / 2, kCTTextAlignmentLeft, NO, NO },
        { width + 10, 0, 0, kCTTextAlignmentLeft, NO, NO },
        { 0, width + 10, 0, kCTTextAlignmentLeft, NO, NO },
        { 4, 9, -5, kCTTextAlignmentRight, NO, NO },
        { 4, 9, -5, kCTTextAlignmentCenter, YES, NO },
        { 4, 9, -5, kCTTextAlignmentCenter, YES, YES },
        { 5, 5, -4, kCTTextAlignmentJustified, NO, NO }
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i)
        checkCase(&cases[i], font, text, reference, width, 2000);
    checkRightToLeft(font);
    CFRelease(reference);
    CFRelease(string);
    CFRelease(font);
    [pool drain];
    puts("PASS");
    return 0;
}
