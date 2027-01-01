/* Copyright (C) 2026 Lubos Dolezel */
#ifndef CORETEXT_PARAGRAPH_TEST_H
#define CORETEXT_PARAGRAPH_TEST_H

#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#import <AppKit/NSParagraphStyle.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); \
        exit(1); \
    } \
} while (0)

static inline CFAttributedStringRef testString(NSString *text, CTFontRef font, CFTypeRef style)
{
    const void *keys[] = { kCTFontAttributeName, kCTParagraphStyleAttributeName };
    const void *values[] = { font, style };
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, style != NULL ? 2 : 1,
                                                    &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef string = CFAttributedStringCreate(NULL, (CFStringRef)text, attributes);
    CFRelease(attributes);
    return string;
}

static inline CTFrameRef testFrame(CTFramesetterRef setter, CGFloat width, CGFloat height)
{
    CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, width, height), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CGPathRelease(path);
    CHECK(frame != NULL);
    return frame;
}

static inline CTLineRef testLine(CTTypesetterRef typesetter, CFIndex start, CFIndex count)
{
    CTLineRef line = CTTypesetterCreateLine(typesetter, CFRangeMake(start, count));
    CHECK(line != NULL);
    return line;
}

static inline CGFloat testWidth(CTTypesetterRef typesetter, CFIndex start, CFIndex count, BOOL trim)
{
    CTLineRef line = testLine(typesetter, start, count);
    CGFloat width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    if (trim) width -= CTLineGetTrailingWhitespaceWidth(line);
    CFRelease(line);
    return width;
}

static inline CGFloat frameTop(CTFrameRef frame, CFIndex index, CGFloat height)
{
    CGPoint origin;
    CTFrameGetLineOrigins(frame, CFRangeMake(index, 1), &origin);
    return height - origin.y;
}

#endif
