/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009 Markus Hitter <mah@jump-ing.de>

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

// Original - Christopher Lloyd <cjwl@objc.net>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSStringDrawing.h>
#import <CoreText/CoreText.h>
#include "darling-ustring.h"

// NSStringDrawingContext lives in UIFoundation, as on macOS. Drawing and measuring read the line limit
// and the wrapping of truncating line break modes from it and report their results through it.
@interface NSStringDrawingContext ()
@property NSRect totalBounds;
@property NSInteger maximumNumberOfLines;
@property BOOL wrapsForTruncationMode;
@property NSInteger numberOfLineFragments;
@property BOOL hasTruncatedRanges;
@property BOOL wantsBaselineOffset;
@property CGFloat firstBaselineOffset;
@property CGFloat baselineOffset;
@end

// The drawing and measuring entry points all funnel into the helpers below.
// drawInRect: draws with the line fragment origin, and nothing into a rect that
// has no width or height.
// Without NSStringDrawingUsesLineFragmentOrigin only the first line of the text
// counts, unwrapped and with its baseline at the rect origin; with it the rect
// origin is the top-left of the first line fragment and the text wraps to the
// rect width. Lines start at the top of the rect in flipped and unflipped
// contexts. Text too large for a rect that has both a width and a height is
// clipped to it.
//
// The line break mode of the paragraph style of the first character decides how a
// line that is too wide ends: the word and character wrapping modes wrap it,
// clipping leaves it as one line cut off at the rect, and the truncating modes
// make it one line per paragraph with an ellipsis at the end, start or middle.
// A context that wraps for the truncating modes (wrapsForTruncationMode) wraps
// those too, and only the last line that is kept, which is the last one to fit
// the height or the context's maximumNumberOfLines, gets the ellipsis when text
// is left out. The wrapping modes show the same ellipsis at the end of that last
// line when NSStringDrawingTruncatesLastVisibleLine is set.

static NSString *const ellipsisString = DARLING_USTR("…");
static NSString *const lineSeparatorString = DARLING_USTR("\u2028");

static NSSize sizeOf(NSAttributedString *text, NSSize maxSize) {
    return [[NSStringDrawer sharedStringDrawer] sizeOfAttributedString: text
                                                                inSize: maxSize];
}

static NSSize limitedSize(NSSize size) {
    if (size.width <= 0)
        size.width = NSStringDrawerLargeDimension;
    if (size.height <= 0)
        size.height = NSStringDrawerLargeDimension;
    return size;
}

static BOOL isTruncatingMode(NSLineBreakMode mode) {
    return mode == NSLineBreakByTruncatingHead || mode == NSLineBreakByTruncatingTail ||
           mode == NSLineBreakByTruncatingMiddle;
}

// The line break mode of the first character's paragraph style; word wrapping without one.
static NSLineBreakMode lineBreakModeOf(NSAttributedString *text) {
    if ([text length] == 0)
        return NSLineBreakByWordWrapping;
    NSParagraphStyle *style = [text attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL];
    return style != nil ? [style lineBreakMode] : NSLineBreakByWordWrapping;
}

// The text with the given line break mode in every paragraph style.
static NSAttributedString *settingLineBreakMode(NSAttributedString *text, NSLineBreakMode mode) {
    NSMutableAttributedString *copy = [[[NSMutableAttributedString alloc] initWithAttributedString: text] autorelease];
    NSUInteger index = 0, length = [text length];
    while (index < length) {
        NSRange range;
        NSParagraphStyle *style = [text attribute: NSParagraphStyleAttributeName
                                          atIndex: index
                            longestEffectiveRange: &range
                                          inRange: NSMakeRange(0, length)];
        NSMutableParagraphStyle *changed = style != nil
                ? [[style mutableCopy] autorelease]
                : [[[NSMutableParagraphStyle alloc] init] autorelease];
        [changed setLineBreakMode: mode];
        [copy addAttribute: NSParagraphStyleAttributeName value: changed range: range];
        index = NSMaxRange(range);
    }
    return copy;
}

// The end of the paragraph that starts at index: where its separator starts (*contentsEnd) and where the next
// paragraph starts (the return value). The separators are the line feed, carriage return, both, next line and
// the paragraph separator. Scanning here keeps this to characterAtIndex:, which every kind of string has.
static NSUInteger paragraphEnd(NSString *string, NSUInteger index, NSUInteger *contentsEnd) {
    NSUInteger length = [string length];
    while (index < length) {
        unichar c = [string characterAtIndex: index];
        if (c == '\n' || c == 0x85 || c == 0x2029) {
            *contentsEnd = index;
            return index + 1;
        }
        if (c == '\r') {
            *contentsEnd = index;
            return index + 1 < length && [string characterAtIndex: index + 1] == '\n' ? index + 2 : index + 1;
        }
        index++;
    }
    *contentsEnd = length;
    return length;
}

// The text before its first line break.
static NSAttributedString *firstLine(NSAttributedString *text) {
    static const unichar breaks[] = {'\n', '\f', '\r', 0x85, 0x2028, 0x2029};
    NSString *characters = [NSString stringWithCharacters: breaks length: sizeof(breaks) / sizeof(breaks[0])];
    NSUInteger end = [[text string] rangeOfCharacterFromSet: [NSCharacterSet characterSetWithCharactersInString: characters]].location;
    return end == NSNotFound ? text : [text attributedSubstringFromRange: NSMakeRange(0, end)];
}

// Each paragraph that is wider than the width becomes one line ending in an ellipsis.
static NSAttributedString *ellipsizedParagraphs(NSAttributedString *text, CGFloat width,
                                                NSLineBreakMode mode, BOOL *truncated) {
    if (width <= 0)
        return text;
    NSString *plain = [text string];
    NSMutableAttributedString *result = [[[NSMutableAttributedString alloc] init] autorelease];
    NSUInteger index = 0, length = [plain length];
    while (index < length) {
        NSUInteger contentsEnd;
        NSUInteger end = paragraphEnd(plain, index, &contentsEnd);
        NSAttributedString *line = [text attributedSubstringFromRange: NSMakeRange(index, contentsEnd - index)];
        if (contentsEnd > index && sizeOf(line, NSZeroSize).width > width) {
            line = NSStringDrawerEllipsizedString(line, width, mode);
            *truncated = YES;
        }
        [result appendAttributedString: line];
        [result appendAttributedString: [text attributedSubstringFromRange: NSMakeRange(contentsEnd, end - contentsEnd)]];
        index = end;
    }
    return result;
}

// The text ended at the last line that is kept: from the start of that line to the end of its
// paragraph it is one line that fits the width and ends, starts or has its middle replaced
// with an ellipsis, as the mode says. Whatever follows is left out.
static NSAttributedString *endedAtLine(NSAttributedString *text, NSRange line, CGFloat width,
                                       NSLineBreakMode mode) {
    NSString *plain = [text string];
    NSUInteger contentsEnd;
    paragraphEnd(plain, line.location, &contentsEnd);
    NSAttributedString *rest = [text attributedSubstringFromRange: NSMakeRange(line.location, contentsEnd - line.location)];
    NSMutableAttributedString *result = [[[NSMutableAttributedString alloc]
            initWithAttributedString: [text attributedSubstringFromRange: NSMakeRange(0, line.location)]] autorelease];
    // The line must stay a line of its own, and what was wrapped before it must stay there: the ellipsis
    // can make its first word short enough to fit on the line before. A line separator in place of the
    // space the text wrapped at (or inserted where it wrapped inside a word) keeps the break.
    if (line.location > 0) {
        unichar before = [plain characterAtIndex: line.location - 1];
        if (before == ' ' || before == '\t') {
            [result replaceCharactersInRange: NSMakeRange(line.location - 1, 1) withString: lineSeparatorString];
        } else if (![[NSCharacterSet newlineCharacterSet] characterIsMember: before]) {
            NSDictionary *attributes = [text attributesAtIndex: line.location - 1 effectiveRange: NULL];
            [result appendAttributedString: [[[NSAttributedString alloc] initWithString: lineSeparatorString
                                                                              attributes: attributes] autorelease]];
        }
    }
    if ([rest length] > 0) {
        [result appendAttributedString: NSStringDrawerEllipsizedString(rest, width, mode)];
    } else {
        NSDictionary *attributes = [text attributesAtIndex: MIN(line.location, [text length] - 1) effectiveRange: NULL];
        [result appendAttributedString: [[[NSAttributedString alloc] initWithString: ellipsisString
                                                                          attributes: attributes] autorelease]];
    }
    return result;
}

// Bounds of the ink of a single line, with the baseline at y == 0, y up.
static NSRect inkBounds(NSAttributedString *text) {
    // the glyphs of the text system, which draws this string: one per character
    NSMutableAttributedString *plain = [[text mutableCopy] autorelease];
    [plain addAttribute: @"KTDefaultFeaturesDisabled" value: [NSNumber numberWithBool: YES]
                  range: NSMakeRange(0, [plain length])];
    text = plain;
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) text);
    NSRect bounds = NSZeroRect;
    BOOL any = NO;
    for (id run in (NSArray *) CTLineGetGlyphRuns(line)) {
        CFIndex count = CTRunGetGlyphCount((CTRunRef) run);
        if (count == 0)
            continue;
        NSDictionary *attributes = (NSDictionary *) CTRunGetAttributes((CTRunRef) run);
        CTFontRef font = (CTFontRef) [attributes objectForKey: (id) kCTFontAttributeName];
        if (font == NULL)
            continue;
        CGGlyph *glyphs = malloc(sizeof(CGGlyph) * count);
        CGPoint *positions = malloc(sizeof(CGPoint) * count);
        CGRect *rects = malloc(sizeof(CGRect) * count);
        CTRunGetGlyphs((CTRunRef) run, CFRangeMake(0, count), glyphs);
        CTRunGetPositions((CTRunRef) run, CFRangeMake(0, count), positions);
        CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationDefault, glyphs, rects, count);
        for (CFIndex i = 0; i < count; i++) {
            if (CGRectIsEmpty(rects[i]))
                continue;
            NSRect r = NSOffsetRect(NSRectFromCGRect(rects[i]), positions[i].x, positions[i].y);
            bounds = any ? NSUnionRect(bounds, r) : r;
            any = YES;
        }
        free(glyphs);
        free(positions);
        free(rects);
    }
    CFRelease(line);
    return bounds;
}

typedef struct {
    NSSize size;
    NSUInteger lines;
    BOOL truncated;
    // Distances from the top of the text to the baselines of its first and last line.
    CGFloat firstBaseline, lastBaseline;
} TextLayout;

// Lays the text out in the size with the line limit and truncation described at the top. *drawn
// receives the string that is laid out, which differs from text where it is wrapped or ended with
// an ellipsis.
static TextLayout layoutText(NSAttributedString *text, NSSize size, NSStringDrawingOptions options,
                             NSStringDrawingContext *context, NSAttributedString **drawn) {
    NSStringDrawer *drawer = [NSStringDrawer sharedStringDrawer];
    NSLineBreakMode mode = lineBreakModeOf(text);
    BOOL truncatingMode = isTruncatingMode(mode);
    NSSize limit = limitedSize(size);
    TextLayout layout = {NSZeroSize, 0, NO, 0, 0};

    if ((options & NSStringDrawingUsesLineFragmentOrigin) == 0) {
        // One line that is cut off at the width, or ends in an ellipsis there.
        text = firstLine(text);
        if (truncatingMode)
            text = ellipsizedParagraphs(text, size.width, mode, &layout.truncated);
        *drawn = text;
        NSUInteger lines = 0;
        layout.size = [drawer sizeOfAttributedString: text
                                       fittingInSize: NSMakeSize(NSStringDrawerLargeDimension, NSStringDrawerLargeDimension)
                                maximumNumberOfLines: 0
                                       lastLineRange: NULL
                                       hasHiddenText: NULL
                                       numberOfLines: &lines
                                       firstBaseline: &layout.firstBaseline
                                        lastBaseline: &layout.lastBaseline];
        layout.lines = lines;
        return layout;
    }

    NSInteger contextLines = context != nil ? [context maximumNumberOfLines] : 0;
    NSUInteger maximumLines = contextLines > 0 ? (NSUInteger) contextLines : 0;
    BOOL wraps = context != nil && [context wrapsForTruncationMode];
    NSUInteger lines = 0;

    if (truncatingMode && !wraps) {
        // A line per paragraph; the line limit does not apply.
        NSAttributedString *string = ellipsizedParagraphs(text, size.width, mode, &layout.truncated);
        *drawn = string;
        layout.size = [drawer sizeOfAttributedString: string
                                       fittingInSize: limit
                                maximumNumberOfLines: 0
                                       lastLineRange: NULL
                                       hasHiddenText: NULL
                                       numberOfLines: &lines
                                       firstBaseline: &layout.firstBaseline
                                        lastBaseline: &layout.lastBaseline];
    } else {
        // The truncating modes wrap here, and only the last line is truncated below. A context that
        // wraps for truncation makes the lines of the clipping mode wrap as well.
        BOOL wrapsLines = truncatingMode || (mode == NSLineBreakByClipping && wraps);
        NSAttributedString *string = wrapsLines ? settingLineBreakMode(text, NSLineBreakByWordWrapping) : text;
        NSRange last;
        BOOL hidden;
        layout.size = [drawer sizeOfAttributedString: string
                                       fittingInSize: limit
                                maximumNumberOfLines: maximumLines
                                       lastLineRange: &last
                                       hasHiddenText: &hidden
                                       numberOfLines: &lines
                                       firstBaseline: &layout.firstBaseline
                                        lastBaseline: &layout.lastBaseline];
        if (hidden && (truncatingMode || (options & NSStringDrawingTruncatesLastVisibleLine) != 0)) {
            string = endedAtLine(string, last, limit.width, truncatingMode ? mode : NSLineBreakByTruncatingTail);
            layout.size = [drawer sizeOfAttributedString: string
                                           fittingInSize: limit
                                    maximumNumberOfLines: maximumLines
                                           lastLineRange: NULL
                                           hasHiddenText: NULL
                                           numberOfLines: &lines
                                           firstBaseline: &layout.firstBaseline
                                            lastBaseline: &layout.lastBaseline];
            layout.truncated = YES;
        }
        *drawn = string;
    }
    layout.lines = lines;
    return layout;
}

// Bounding rect relative to the rect origin the string would be drawn at.
// *drawn receives the string that is actually laid out (it differs from text
// when lines are wrapped for a truncating mode or the last visible line is
// truncated).
static NSRect boundsOf(NSAttributedString *text, NSSize size, NSStringDrawingOptions options,
                       NSStringDrawingContext *context, NSAttributedString **drawn, TextLayout *result) {
    BOOL lineFragmentOrigin = (options & NSStringDrawingUsesLineFragmentOrigin) != 0;
    BOOL empty = [text length] == 0;
    NSAttributedString *laidOut = text;
    TextLayout layout = layoutText(text, size, options, context, &laidOut);
    text = laidOut;
    if (drawn != NULL)
        *drawn = text;
    if (result != NULL)
        *result = layout;

    NSSize used = layout.size;
    // A text that starts with a line break has nothing before it; an empty one is as high as a line of the default font, as on macOS 26.
    if (!lineFragmentOrigin && (empty || [text length] > 0))
        used = sizeOf(text, NSZeroSize);
    NSRect bounds;
    if (empty && !lineFragmentOrigin) {
        bounds = NSMakeRect(0, -ceil(-[[NSFont systemFontOfSize: 12] descender]), 0, used.height);
    } else if (lineFragmentOrigin) {
        bounds = NSMakeRect(0, 0, used.width, used.height);
    } else {
        CGFloat width = size.width > 0 ? MIN(used.width, size.width) : used.width;
        bounds = NSMakeRect(0, layout.firstBaseline - used.height, width, used.height);
    }

    if ((options & NSStringDrawingUsesDeviceMetrics) != 0 && [text length] > 0) {
        NSRect ink = inkBounds(text);
        if (!NSIsEmptyRect(ink)) {
            // The ink rectangle replaces the typographic one; the line
            // fragment origin variant keeps the rect pinned to y == 0.
            bounds.origin.x = ink.origin.x;
            bounds.size = ink.size;
            bounds.origin.y = lineFragmentOrigin ? 0 : ink.origin.y;
        }
    }
    return bounds;
}

static void report(NSStringDrawingContext *context, NSRect bounds, TextLayout layout) {
    if (context == nil)
        return;
    [context setTotalBounds: bounds];
    [context setNumberOfLineFragments: (NSInteger) layout.lines];
    [context setHasTruncatedRanges: layout.truncated];
    BOOL baselines = [context wantsBaselineOffset];
    [context setFirstBaselineOffset: baselines ? layout.firstBaseline : 0];
    [context setBaselineOffset: baselines ? layout.lastBaseline : 0];
}

static NSRect boundingRect(NSAttributedString *text, NSSize size, NSStringDrawingOptions options,
                           NSStringDrawingContext *context) {
    TextLayout layout;
    NSRect bounds = boundsOf(text, size, options, context, NULL, &layout);
    report(context, bounds, layout);
    return bounds;
}

static void drawInRect(NSAttributedString *text, NSRect rect, NSStringDrawingOptions options,
                       NSStringDrawingContext *context) {
    NSAttributedString *drawn = text;
    TextLayout layout;
    NSRect bounds = boundsOf(text, rect.size, options, context, &drawn, &layout);
    report(context, bounds, layout);
    if ([drawn length] == 0)
        return;

    BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];
    NSStringDrawer *drawer = [NSStringDrawer sharedStringDrawer];

    if ((options & NSStringDrawingUsesLineFragmentOrigin) != 0) {
        NSSize limit = limitedSize(rect.size);
        NSSize used = layout.size;
        // A container as tall as the kept lines, so no clipped extra line is drawn.
        NSSize container = NSMakeSize(limit.width, used.height);
        // Unflipped, the first line is at the top of the rect. A rect without a height has the text end at its origin.
        // The layout can be higher than the kept lines, by the spacing after them.
        NSPoint point = rect.origin;
        if (!flipped)
            point.y = (rect.size.height > 0 ? NSMaxY(rect) : rect.origin.y + used.height) -
                      [drawer sizeOfAttributedString: drawn inSize: container].height;
        CGContextRef port = NSCurrentGraphicsPort();
        CGContextSaveGState(port);
        // Text that fits is not clipped, so that antialiasing and glyphs reaching out of
        // their line are kept at the edges of a rect of just its size.
        if (rect.size.width > 0 && rect.size.height > 0 &&
            (used.width > rect.size.width || used.height > rect.size.height))
            CGContextClipToRect(port, NSRectToCGRect(rect));
        else if (rect.size.width > 0 && lineBreakModeOf(drawn) == NSLineBreakByClipping)
            CGContextClipToRect(port, CGRectMake(rect.origin.x, rect.origin.y - NSStringDrawerLargeDimension,
                                                 rect.size.width, 3 * NSStringDrawerLargeDimension));
        [drawer drawAttributedString: drawn atPoint: point inSize: container];
        CGContextRestoreGState(port);
        return;
    }

    // Single line with its baseline on the rect origin, clipped to the width.
    NSSize used = sizeOf(drawn, NSZeroSize);
    NSPoint point = rect.origin;
    point.y += flipped ? -layout.firstBaseline : layout.firstBaseline - used.height;

    CGContextRef port = NSCurrentGraphicsPort();
    CGContextSaveGState(port);
    if (rect.size.width > 0)
        CGContextClipToRect(port, CGRectMake(rect.origin.x, rect.origin.y - used.height * 2,
                                             rect.size.width, used.height * 4));
    [drawer drawAttributedString: drawn atPoint: point inSize: NSZeroSize];
    CGContextRestoreGState(port);
}

// drawInRect:, which draws nothing into a rect without a width or a height.
static void drawWithin(NSAttributedString *text, NSRect rect) {
    if (rect.size.width > 0 && rect.size.height > 0)
        drawInRect(text, rect, NSStringDrawingUsesLineFragmentOrigin, nil);
}

static NSAttributedString *attributedString(NSString *string, NSDictionary *attributes) {
    return [[[NSAttributedString alloc] initWithString: string
                                            attributes: attributes] autorelease];
}

// An empty string has no characters to carry the attributes. It has no width, and the height and descender of a line
// with them, as on macOS 26 (black-box). Test: tests/appkit-string-drawing-baselines.m
static NSRect boundingRectOfString(NSString *string, NSDictionary *attributes, NSSize size,
                                   NSStringDrawingOptions options, NSStringDrawingContext *context) {
    BOOL empty = [string length] == 0;
    TextLayout layout;
    NSRect bounds = boundsOf(attributedString(empty ? @" " : string, attributes), size, options, context, NULL, &layout);
    if (empty)
        bounds.size.width = 0;
    report(context, bounds, layout);
    return bounds;
}

@implementation NSString (NSStringDrawing)

- (void) drawAtPoint: (NSPoint) point
        withAttributes: (NSDictionary *) attributes
{
    [[NSStringDrawer sharedStringDrawer] drawString: self
                                     withAttributes: attributes
                                            atPoint: point
                                             inSize: NSZeroSize];
}

- (void) drawInRect: (NSRect) rect withAttributes: (NSDictionary *) attributes {
    drawWithin(attributedString(self, attributes), rect);
}

- (NSSize) sizeWithAttributes: (NSDictionary *) attributes {
    NSSize size = sizeOf(attributedString([self length] > 0 ? self : @" ", attributes), NSZeroSize);
    if ([self length] == 0)
        size.width = 0;
    return size;
}

- (NSRect) boundingRectWithSize: (NSSize) size
                        options: (NSStringDrawingOptions) options
                     attributes: (NSDictionary *) attributes
                        context: (NSStringDrawingContext *) context
{
    return boundingRectOfString(self, attributes, size, options, context);
}

- (NSRect) boundingRectWithSize: (NSSize) size
                        options: (NSStringDrawingOptions) options
                     attributes: (NSDictionary *) attributes
{
    return [self boundingRectWithSize: size options: options attributes: attributes context: nil];
}

- (void) drawWithRect: (NSRect) rect
              options: (NSStringDrawingOptions) options
           attributes: (NSDictionary *) attributes
              context: (NSStringDrawingContext *) context
{
    drawInRect(attributedString(self, attributes), rect, options, context);
}

- (void) drawWithRect: (NSRect) rect
              options: (NSStringDrawingOptions) options
           attributes: (NSDictionary *) attributes
{
    [self drawWithRect: rect options: options attributes: attributes context: nil];
}

@end

@implementation NSAttributedString (NSStringDrawing)

- (void) drawAtPoint: (NSPoint) point {
    [[NSStringDrawer sharedStringDrawer] drawAttributedString: self
                                                      atPoint: point
                                                       inSize: NSZeroSize];
}

- (void) drawInRect: (NSRect) rect {
    drawWithin(self, rect);
}

- (void) drawWithRect: (NSRect) rect
              options: (NSStringDrawingOptions) options
              context: (NSStringDrawingContext *) context
{
    drawInRect(self, rect, options, context);
}

- (void) drawWithRect: (NSRect) rect options: (NSStringDrawingOptions) options {
    [self drawWithRect: rect options: options context: nil];
}

- (NSRect) boundingRectWithSize: (NSSize) size
                        options: (NSStringDrawingOptions) options
                        context: (NSStringDrawingContext *) context
{
    return boundingRect(self, size, options, context);
}

- (NSRect) boundingRectWithSize: (NSSize) size options: (NSStringDrawingOptions) options {
    return [self boundingRectWithSize: size options: options context: nil];
}

- (NSSize) size {
    return [[NSStringDrawer sharedStringDrawer]
            sizeOfAttributedString: self
                            inSize: NSZeroSize];
}

@end
