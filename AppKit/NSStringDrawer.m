/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>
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

#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSLayoutManager.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTextContainer.h>
#import <AppKit/NSTypesetter.h>
#import <AppKit/NSTextStorage.h>
#import <AppKit/NSView.h>
#import <AppKit/AKThreadShared.h>
#import <ApplicationServices/ApplicationServices.h>
#include "darling-ustring.h"

const CGFloat NSStringDrawerLargeDimension = 1000000.;

@interface NSStringDrawer_CacheItem : NSObject {
    @public
    NSString* _string;
    NSDictionary* _attributes;
    NSAttributedString* _attributedString;
    NSSize _maxSize;
}

-(instancetype) initWithString: (NSString *) string
                    attributes: (NSDictionary *) attribs
                       maxSize: (NSSize) size;
-(instancetype) initWithAttributedString: (NSAttributedString *) string
                                 maxSize: (NSSize) size;
-(instancetype) initWithCopiedString: (NSString *) string
                          attributes: (NSDictionary *) attribs
                             maxSize: (NSSize) size;
-(instancetype) initWithCopiedAttributedString: (NSAttributedString *) string
                                       maxSize: (NSSize) size;
@end

@interface NSStringDrawer_Engine : NSObject {
    NSTextStorage *_textStorage;
    NSLayoutManager *_layoutManager;
    NSTextContainer *_textContainer;
}

- (instancetype) initWithString: (NSString *) string
                     attributes: (NSDictionary *) attributes
                        maxSize: (NSSize) size;
- (instancetype) initWithAttributedString: (NSAttributedString *) string
                                  maxSize: (NSSize) size;
- (void) drawAtPoint: (NSPoint) point;
@end

@interface NSLayoutManager (NSStringDrawerLineHeight)
- (CGFloat) _lineHeightForFont: (NSFont *) font;
@end

// The layout manager that strings are measured and drawn with as a whole. Its lines of the system font are a little
// taller than the lines of a text view at some sizes; see -[NSFont _systemStringLineHeight].
@interface NSFont (NSStringDrawerLineHeight)
- (CGFloat) _systemStringLineHeight;
@end

__attribute__((visibility("hidden")))
@interface NSStringDrawerLayoutManager : NSLayoutManager {
    NSAttributedString *_unfixedString;
}
// The string as it was given, before -fixAttributesInRange: gave characters that its fonts lack another one.
- (void) setUnfixedString: (NSAttributedString *) string;
- (void) setUnfixedString: (NSString *) string attributes: (NSDictionary *) attributes;
@end

@implementation NSStringDrawerLayoutManager

- (void) setUnfixedString: (NSAttributedString *) string {
    // Copied: the caller may change its string later.
    NSAttributedString *copy = [string copy];
    [_unfixedString release];
    _unfixedString = copy;
}

- (void) setUnfixedString: (NSString *) string attributes: (NSDictionary *) attributes {
    [_unfixedString release];
    _unfixedString = [[NSAttributedString alloc] initWithString: string attributes: attributes];
}

- (void) dealloc {
    [_unfixedString release];
    [super dealloc];
}

// UIFoundation's typesetter asks which font gives a line its height and baseline. As on macOS 10.14.4 and 26.7.3
// (black-box), it is the font the string has, not one that stands in for it: a line of a string or a label is as tall
// with such glyphs as without, and they may reach above and below it.
- (NSDictionary *) _lineMetricsAttributesAtIndex: (NSUInteger) index {
    return index < [_unfixedString length] ? [_unfixedString attributesAtIndex: index effectiveRange: NULL] : nil;
}

// NSTypesetter and NSLayoutManager ask for the height of a line of a font here.
- (CGFloat) _lineHeightForFont: (NSFont *) font {
    CGFloat height = [font _systemStringLineHeight];
    return height > 0 ? height : [font defaultLineHeightForFont];
}

// UIFoundation's typesetter asks. As on macOS 26 (black-box), a string that is only an attachment is measured with the room of
// its font, which a line of a text view does not have.
- (BOOL) _attachmentLinesHaveFontRoom {
    return YES;
}

// UIFoundation's typesetter asks. A drawn string's last line needs no room for the spacing after it: it is drawn into a
// container as tall as the lines that are kept (macOS 26.7.3; test: appkit-draw-trailing-spacing.m).
- (BOOL) _paragraphSpacingAfterLastLineFits {
    return YES;
}

// UIFoundation's typesetter asks. As on macOS 26.7.3 (black-box), a drawn string with natural alignment is at the left also
// when its paragraph style says right to left.
- (BOOL) _naturalAlignmentIsLeft {
    return YES;
}

@end

// Where a string is measured or drawn without a size, a tail indent that is measured from the leading margin does not
// wrap it (macOS 26).
static NSParagraphStyle *unboundedStyle(NSParagraphStyle *style) {
    if (style == nil || [style tailIndent] <= 0)
        return style;
    NSMutableParagraphStyle *changed = [[style mutableCopy] autorelease];
    [changed setTailIndent: 0];
    return changed;
}

static NSAttributedString *unboundedString(NSAttributedString *string) {
    NSMutableAttributedString *changed = nil;
    NSRange range;
    for (NSUInteger at = 0; at < [string length]; at = NSMaxRange(range)) {
        NSParagraphStyle *style = [string attribute: NSParagraphStyleAttributeName atIndex: at effectiveRange: &range];
        NSParagraphStyle *unbounded = unboundedStyle(style);
        if (unbounded == style)
            continue;
        if (changed == nil)
            changed = [[string mutableCopy] autorelease];
        [changed addAttribute: NSParagraphStyleAttributeName value: unbounded range: range];
    }
    return changed != nil ? changed : string;
}

static NSDictionary *unboundedAttributes(NSDictionary *attributes) {
    NSParagraphStyle *style = [attributes objectForKey: NSParagraphStyleAttributeName];
    NSParagraphStyle *unbounded = unboundedStyle(style);
    if (unbounded == style)
        return attributes;
    NSMutableDictionary *changed = [[attributes mutableCopy] autorelease];
    [changed setObject: unbounded forKey: NSParagraphStyleAttributeName];
    return changed;
}

// One line has the same size at any alignment. In the middle or at the right of the large container it would lose the
// fraction of its width where CGFloat is a float, so it is measured at the left.
// Test: appkit-centered-text-size.m
static NSAttributedString *stringToMeasure(NSAttributedString *string) {
    NSUInteger length = [string length];
    if (length == 0)
        return string;
    NSRange range;
    NSParagraphStyle *style = [string attribute: NSParagraphStyleAttributeName
                                        atIndex: 0
                          longestEffectiveRange: &range
                                        inRange: NSMakeRange(0, length)];
    if (range.length < length || ([style alignment] != NSCenterTextAlignment && [style alignment] != NSRightTextAlignment) ||
        [[string string] rangeOfCharacterFromSet: [NSCharacterSet newlineCharacterSet]].location != NSNotFound)
        return string;
    NSMutableParagraphStyle *left = [[style mutableCopy] autorelease];
    [left setAlignment: NSLeftTextAlignment];
    NSMutableAttributedString *changed = [[string mutableCopy] autorelease];
    [changed addAttribute: NSParagraphStyleAttributeName value: left range: NSMakeRange(0, length)];
    return changed;
}

@implementation NSStringDrawer

+ (NSStringDrawer *) sharedStringDrawer {
    return AKThreadSharedInstance(@"NSStringDrawer");
}

- (NSStringDrawer *) init {
    self = [super init];
    if (self != nil) {
        _textStorage = [NSTextStorage new];
        _layoutManager = [NSStringDrawerLayoutManager new];
        _textContainer = [[NSTextContainer alloc] init];
        [_textContainer setLineFragmentPadding: 0];

        // A table of a few hundred rows needs a measured size and a layout for each of its distinct strings; with fewer entries than
        // that, scrolling through it measured and laid out the same strings again at every frame.
        _cache = [NSCache new];
        _cache.countLimit = 2000;

        _drawCache = [NSCache new];
        _drawCache.countLimit = 800;

        [_textStorage addLayoutManager: _layoutManager];
        [_layoutManager addTextContainer: _textContainer];
    }
    return self;
}

- (void) dealloc {
    [_textStorage release];
    [_layoutManager release];
    [_textContainer release];
    [_cache release];
    [_drawCache release];
    [super dealloc];
}

// The probe key only has to compare equal, so it retains what it was given.
// The key that stays in the cache copies instead, see initWithCopiedString:.
- (NSStringDrawer_Engine *) _engineForString: (NSString *) string
                                  attributes: (NSDictionary *) attributes
                                     maxSize: (NSSize) maxSize
{
    NSStringDrawer_CacheItem* probe = [[NSStringDrawer_CacheItem alloc]
            initWithString: string
                attributes: attributes
                   maxSize: maxSize];
    NSStringDrawer_Engine* engine = [_drawCache objectForKey: probe];
    [probe release];

    if (engine != nil)
        return engine;

    engine = [[[NSStringDrawer_Engine alloc] initWithString: string
                                                 attributes: attributes
                                                    maxSize: maxSize]
            autorelease];

    NSStringDrawer_CacheItem* key = [[NSStringDrawer_CacheItem alloc]
            initWithCopiedString: string
                      attributes: attributes
                         maxSize: maxSize];
    [_drawCache setObject: engine forKey: key];
    [key release];

    return engine;
}

- (NSStringDrawer_Engine *) _engineForAttributedString:
                                  (NSAttributedString *) string
                                               maxSize: (NSSize) maxSize
{
    NSStringDrawer_CacheItem* probe = [[NSStringDrawer_CacheItem alloc]
            initWithAttributedString: string
                             maxSize: maxSize];
    NSStringDrawer_Engine* engine = [_drawCache objectForKey: probe];
    [probe release];

    if (engine != nil)
        return engine;

    engine = [[[NSStringDrawer_Engine alloc] initWithAttributedString: string
                                                              maxSize: maxSize]
            autorelease];

    NSStringDrawer_CacheItem* key = [[NSStringDrawer_CacheItem alloc]
            initWithCopiedAttributedString: string
                                   maxSize: maxSize];
    [_drawCache setObject: engine forKey: key];
    [key release];

    return engine;
}

- (NSSize) sizeOfString: (NSString *) string
         withAttributes: (NSDictionary *) attributes
                 inSize: (NSSize) maxSize
{
    if (maxSize.width == NSZeroSize.width &&
        maxSize.height == NSZeroSize.height)
        maxSize = NSMakeSize(NSStringDrawerLargeDimension,
                             NSStringDrawerLargeDimension);

    static NSStringDrawer_CacheItem* fastCacheKey;
    if (!fastCacheKey)
        fastCacheKey = [NSStringDrawer_CacheItem alloc];
    fastCacheKey->_string = string;
    fastCacheKey->_attributes = attributes;
    fastCacheKey->_maxSize = maxSize;
    
    NSValue* entry = [_cache objectForKey: fastCacheKey];
    if (entry != nil)
    {
        return [entry sizeValue];
    }

    [_textContainer setContainerSize: maxSize];
    [(NSStringDrawerLayoutManager *) _layoutManager setUnfixedString: string attributes: attributes];
    [_textStorage beginEditing];
    [_textStorage
            replaceCharactersInRange: NSMakeRange(0, [_textStorage length])
                          withString: string];
    [_textStorage setAttributes: attributes
                          range: NSMakeRange(0, [_textStorage length])];
    [_textStorage endEditing];
    NSSize result = [_layoutManager usedRectForTextContainer: _textContainer].size;

    NSStringDrawer_CacheItem* cacheKey = [[NSStringDrawer_CacheItem alloc]
            initWithCopiedString: string
                      attributes: attributes
                         maxSize: maxSize];
    [_cache setObject: [NSValue valueWithSize: result]
              forKey: cacheKey];

    [cacheKey release];
    return result;
}

- (void) drawString: (NSString *) string
        withAttributes: (NSDictionary *) attributes
                inRect: (NSRect) rect
{
    NSStringDrawer_Engine* engine =
            [self _engineForString: string
                        attributes: attributes
                           maxSize: rect.size];
    [engine drawAtPoint: rect.origin];
}

- (void) drawString: (NSString *) string
        withAttributes: (NSDictionary *) attributes
               atPoint: (NSPoint) point
                inSize: (NSSize) maxSize
{
    if (maxSize.width == NSZeroSize.width &&
        maxSize.height == NSZeroSize.height)
    {
        maxSize = NSMakeSize(NSStringDrawerLargeDimension,
                             NSStringDrawerLargeDimension);
        attributes = unboundedAttributes(attributes);
    }
    NSStringDrawer_Engine* engine =
            [self _engineForString: string
                        attributes: attributes
                           maxSize: maxSize];
    [engine drawAtPoint: point];
}

- (NSSize) sizeOfAttributedString: (NSAttributedString *) astring
                           inSize: (NSSize) maxSize
{
    BOOL unlimited = maxSize.width == NSZeroSize.width && maxSize.height == NSZeroSize.height;
    if (unlimited)
    {
        maxSize = NSMakeSize(NSStringDrawerLargeDimension,
                             NSStringDrawerLargeDimension);
        astring = unboundedString(astring);
    }

    static NSStringDrawer_CacheItem* fastCacheKey;
    if (!fastCacheKey)
        fastCacheKey = [NSStringDrawer_CacheItem alloc];
    fastCacheKey->_maxSize = maxSize;
    fastCacheKey->_attributedString = astring;
    
    NSValue* entry = [_cache objectForKey: fastCacheKey];
    if (entry != nil)
    {
        return [entry sizeValue];
    }

    [_textContainer setContainerSize: maxSize];
    NSAttributedString *measured = unlimited ? stringToMeasure(astring) : astring;
    [(NSStringDrawerLayoutManager *) _layoutManager setUnfixedString: measured];
    [_textStorage setAttributedString: measured];
    NSSize result = [_layoutManager usedRectForTextContainer: _textContainer].size;

    NSStringDrawer_CacheItem* realCacheKey = [[NSStringDrawer_CacheItem alloc]
            initWithCopiedAttributedString: astring
                                   maxSize: maxSize];
    [_cache setObject: [NSValue valueWithSize: result]
              forKey: realCacheKey];

    [realCacheKey release];
    return result;
}

// Latin text is all but always drawn with the glyphs of its own font, which stay within its lines: it is not looked at
// further.
- (BOOL) _textMayOverhang: (NSString *) text {
    NSUInteger length = [text length];
    unichar chars[64];
    for (NSUInteger at = 0; at < length; at += 64) {
        NSRange part = NSMakeRange(at, MIN((NSUInteger) 64, length - at));
        [text getCharacters: chars range: part];
        for (NSUInteger i = 0; i < part.length; i++) {
            if (chars[i] >= 0x250)
                return YES;
        }
    }
    return NO;
}

- (BOOL) _overhangOfString: (NSAttributedString *) string above: (CGFloat *) above below: (CGFloat *) below {
    *above = *below = 0;
    if (![self _textMayOverhang: [string string]])
        return NO;

    NSMutableAttributedString *fixed = [[string mutableCopy] autorelease];
    [fixed fixFontAttributeInRange: NSMakeRange(0, [fixed length])];
    // as the text system draws it: without the features on by default, which it does not apply
    [fixed addAttribute: @"KTDefaultFeaturesDisabled" value: [NSNumber numberWithBool: YES]
                  range: NSMakeRange(0, [fixed length])];
    // The glyphs are those of the shaped text: shaping chooses other forms and moves marks up and down.
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) fixed);
    if (line == NULL)
        return NO;
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex r = 0; r < CFArrayGetCount(runs); r++) {
        CTRunRef run = (CTRunRef) CFArrayGetValueAtIndex(runs, r);
        CTFontRef used = (CTFontRef) CFDictionaryGetValue(CTRunGetAttributes(run), kCTFontAttributeName);
        CFRange covered = CTRunGetStringRange(run);
        if (used == NULL || covered.length == 0)
            continue;
        NSFont *own = [string attribute: NSFontAttributeName atIndex: covered.location effectiveRange: NULL];
        if (own == nil)
            own = [NSFont fontWithName: @"Helvetica" size: 12];
        if ([(NSFont *) used isEqual: own])
            continue;

        CGFloat ascent = [_layoutManager defaultBaselineOffsetForFont: own];
        CGFloat descent = ceil([_layoutManager _lineHeightForFont: own]) - ascent;
        CFIndex glyphCount = CTRunGetGlyphCount(run);
        for (CFIndex start = 0; start < glyphCount; start += 64) {
            CFRange part = CFRangeMake(start, MIN((CFIndex) 64, glyphCount - start));
            CGGlyph glyphs[64];
            CGPoint positions[64];
            CGRect bounds[64];
            CTRunGetGlyphs(run, part, glyphs);
            CTRunGetPositions(run, part, positions);
            CTFontGetBoundingRectsForGlyphs(used, kCTFontOrientationDefault, glyphs, bounds, part.length);
            for (CFIndex i = 0; i < part.length; i++) {
                if (glyphs[i] == 0 || CGRectIsEmpty(bounds[i]))
                    continue;
                *above = MAX(*above, ceil(positions[i].y + CGRectGetMaxY(bounds[i]) - ascent));
                *below = MAX(*below, ceil(-(positions[i].y + CGRectGetMinY(bounds[i])) - descent));
            }
        }
    }
    CFRelease(line);
    return *above > 0 || *below > 0;
}

- (void) drawAttributedString: (NSAttributedString *) astring
                       inRect: (NSRect) rect
{
    NSStringDrawer_Engine* engine =
            [self _engineForAttributedString: astring
                                     maxSize: rect.size];
    [engine drawAtPoint: rect.origin];
}

- (void) drawAttributedString: (NSAttributedString *) astring
                      atPoint: (NSPoint) point
                       inSize: (NSSize) maxSize
{
    if (maxSize.width == NSZeroSize.width &&
        maxSize.height == NSZeroSize.height)
    {
        maxSize = NSMakeSize(NSStringDrawerLargeDimension,
                             NSStringDrawerLargeDimension);
        astring = unboundedString(astring);
    }
    NSStringDrawer_Engine* engine =
            [self _engineForAttributedString: astring
                                     maxSize: maxSize];
    [engine drawAtPoint: point];
}

- (NSSize) sizeOfAttributedString: (NSAttributedString *) astring
                    fittingInSize: (NSSize) maxSize
                    lastLineRange: (NSRange *) lastLine
                    hasHiddenText: (BOOL *) hasHiddenText
{
    return [self sizeOfAttributedString: astring
                          fittingInSize: maxSize
                   maximumNumberOfLines: 0
                          lastLineRange: lastLine
                          hasHiddenText: hasHiddenText];
}

- (NSSize) sizeOfAttributedString: (NSAttributedString *) astring
                    fittingInSize: (NSSize) maxSize
             maximumNumberOfLines: (NSUInteger) maximumNumberOfLines
                    lastLineRange: (NSRange *) lastLine
                    hasHiddenText: (BOOL *) hasHiddenText
{
    return [self sizeOfAttributedString: astring
                          fittingInSize: maxSize
                   maximumNumberOfLines: maximumNumberOfLines
                          lastLineRange: lastLine
                          hasHiddenText: hasHiddenText
                          numberOfLines: NULL
                          firstBaseline: NULL
                           lastBaseline: NULL];
}

- (NSSize) sizeOfAttributedString: (NSAttributedString *) astring
                    fittingInSize: (NSSize) maxSize
             maximumNumberOfLines: (NSUInteger) maximumNumberOfLines
                    lastLineRange: (NSRange *) lastLine
                    hasHiddenText: (BOOL *) hasHiddenText
                    numberOfLines: (NSUInteger *) numberOfLines
                    firstBaseline: (CGFloat *) firstBaseline
                     lastBaseline: (CGFloat *) lastBaseline
{
    if (lastLine != NULL)
        *lastLine = NSMakeRange(0, 0);
    if (hasHiddenText != NULL)
        *hasHiddenText = NO;
    if (numberOfLines != NULL)
        *numberOfLines = 0;
    if (firstBaseline != NULL)
        *firstBaseline = 0;
    if (lastBaseline != NULL)
        *lastBaseline = 0;
    if ([astring length] == 0)
        return NSZeroSize;

    // Lay out with an unlimited height: a container that is too short makes the
    // layout manager emit a clipped fragment for the line that does not fit.
    [_textContainer setContainerSize: NSMakeSize(maxSize.width, NSStringDrawerLargeDimension)];
    [(NSStringDrawerLayoutManager *) _layoutManager setUnfixedString: astring];
    [_textStorage setAttributedString: astring];
    NSRange glyphs = [_layoutManager glyphRangeForTextContainer: _textContainer];

    NSMutableArray *lines = [NSMutableArray array];
    CGFloat height = 0;
    NSRect extraLine = [_layoutManager extraLineFragmentRect];
    NSUInteger index = 0;
    BOOL complete = YES;
    while (index < glyphs.length) {
        NSUInteger start = index;
        NSRange part;
        NSRect fragment = [_layoutManager lineFragmentRectForGlyphAtIndex: start effectiveRange: &part];
        NSRect used = [_layoutManager lineFragmentUsedRectForGlyphAtIndex: start effectiveRange: NULL];
        CGFloat left = NSMinX(used), right = NSMaxX(used);
        index = NSMaxRange(part);
        // A line with several runs, around an attachment say, has a fragment
        // for each, side by side.
        while (index < glyphs.length &&
               NSMinY([_layoutManager lineFragmentRectForGlyphAtIndex: index effectiveRange: &part]) == NSMinY(fragment)) {
            NSRect next = [_layoutManager lineFragmentUsedRectForGlyphAtIndex: index effectiveRange: NULL];
            left = MIN(left, NSMinX(next));
            right = MAX(right, NSMaxX(next));
            index = NSMaxRange(part);
        }
        NSRange chars = [_layoutManager characterRangeForGlyphRange: NSMakeRange(start, index - start) actualGlyphRange: NULL];

        // The spacing after the last line that is kept does not count (macOS 26).
        CGFloat bottom = NSMaxY(used);
        if (NSMaxRange(chars) < [astring length] || extraLine.size.height > 0)
            bottom -= [[_textStorage attribute: NSParagraphStyleAttributeName atIndex: chars.location effectiveRange: NULL] lineSpacing];
        // Each line adds three entries to the array.
        if ([lines count] > 0 && (bottom > maxSize.height + 0.01 ||
                                  (maximumNumberOfLines > 0 && [lines count] / 3 >= maximumNumberOfLines))) {
            complete = NO;
            break;
        }
        [lines addObject: [NSValue valueWithRange: chars]];
        [lines addObject: [NSNumber numberWithDouble: right - left]];
        [lines addObject: [NSNumber numberWithDouble: left]];
        height = bottom;
        CGFloat baseline = NSMaxY(fragment) - [[_layoutManager typesetter] baselineOffsetInLayoutManager: _layoutManager
                                                                                              glyphIndex: start];
        if (firstBaseline != NULL && [lines count] == 3)
            *firstBaseline = baseline;
        if (lastBaseline != NULL)
            *lastBaseline = baseline;
    }
    NSUInteger count = [lines count] / 3;
    // The empty line after a newline at the end counts where it fits.
    if (complete && extraLine.size.height > 0 && NSMaxY(extraLine) <= maxSize.height + 0.01 &&
        (maximumNumberOfLines == 0 || count < maximumNumberOfLines)) {
        height = NSMaxY(extraLine);
        count++;
        NSFont *font = [_textStorage attribute: NSFontAttributeName atIndex: [astring length] - 1 effectiveRange: NULL];
        if (font == nil)
            font = [NSFont fontWithName: @"Helvetica" size: 12];
        // The room below the baseline is the font's; any more height of the line is above its text.
        if (lastBaseline != NULL)
            *lastBaseline = height - (ceil([_layoutManager _lineHeightForFont: font]) - [_layoutManager defaultBaselineOffsetForFont: font]);
    }

    NSString *plain = [astring string];
    NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
    // Indents shift lines against each other: the text is as wide as all of them together (macOS 26).
    CGFloat leftmost = CGFLOAT_MAX, rightmost = -CGFLOAT_MAX;
    NSRange last = NSMakeRange(0, 0);
    CGFloat cutWidth = 0;
    for (NSUInteger i = 0; i + 2 < [lines count]; i += 3) {
        NSRange chars = [[lines objectAtIndex: i] rangeValue];
        CGFloat lineWidth = [[lines objectAtIndex: i + 1] doubleValue];
        // The white space that ends a line counts, as far as the width given has room for it (black-box observation on
        // macOS 26.7.3). What is wider without it stays as wide.
        // Test: appkit-string-wrapped-trailing-space.m
        NSUInteger end = NSMaxRange(chars);
        // A used rect ends with the container: what the line would take without it is measured by itself.
        if (maxSize.width > 0 && end > chars.location &&
            (lineWidth >= maxSize.width - 0.01 || [spaces characterIsMember: [plain characterAtIndex: end - 1]])) {
            CGFloat natural = [self sizeOfAttributedString: [astring attributedSubstringFromRange: chars]
                                                    inSize: NSZeroSize].width;
            lineWidth = MAX(lineWidth, natural);
        }
        if (maxSize.width > 0 && lineWidth > maxSize.width && end > chars.location &&
            [spaces characterIsMember: [plain characterAtIndex: end - 1]]) {
            while (end > chars.location && [spaces characterIsMember: [plain characterAtIndex: end - 1]])
                end--;
            // Measured through the cached size path, which reuses the shared layout.
            CGFloat textWidth = [self sizeOfAttributedString:
                                              [astring attributedSubstringFromRange:
                                                      NSMakeRange(chars.location, end - chars.location)]
                                                      inSize: NSZeroSize].width;
            lineWidth = MAX(textWidth, maxSize.width);
            cutWidth = MAX(cutWidth, lineWidth);
        }
        CGFloat left = [[lines objectAtIndex: i + 2] doubleValue];
        leftmost = MIN(leftmost, left);
        rightmost = MAX(rightmost, left + lineWidth);
        last = chars;
    }
    CGFloat width = rightmost > leftmost ? rightmost - leftmost : 0;
    // Aligned lines with more white space than there is room for start at different places.
    if (cutWidth > 0)
        width = MIN(width, cutWidth);

    if (lastLine != NULL)
        *lastLine = last;
    if (hasHiddenText != NULL)
        *hasHiddenText = NSMaxRange(last) < [astring length];
    if (numberOfLines != NULL)
        *numberOfLines = count;
    return NSMakeSize(width, height);
}

@end

@implementation NSString (NSStringDrawer)

- (void) _clipAndDrawInRect: (NSRect) rect
             withAttributes: (NSDictionary *) attributes
             truncatingTail: (BOOL) truncateTail
{
    NSAttributedString *string = [[[NSAttributedString alloc]
            initWithString: self
                attributes: attributes] autorelease];
    [string _clipAndDrawInRect: rect truncatingTail: truncateTail];
}

// Draw self in the rect, clipped - add ellipsis if needed
- (void) _clipAndDrawInRect: (NSRect) rect
             withAttributes: (NSDictionary *) attributes
{
    [self _clipAndDrawInRect: rect
              withAttributes: attributes
              truncatingTail: YES];
}

@end

// Shrink candidate ranges inward rather than cutting a surrogate pair or a
// composed character at the ellipsis boundary. Preserve the original attributes.
static NSAttributedString *titleSubstring(NSAttributedString *string,
                                          NSRange range) {
    NSString *text = [string string];
    NSUInteger start = range.location;
    NSUInteger end = NSMaxRange(range);
    if (start < [text length]) {
        NSRange cluster = [text rangeOfComposedCharacterSequenceAtIndex: start];
        if (cluster.location < start)
            start = NSMaxRange(cluster);
    }
    if (end < [text length]) {
        NSRange cluster = [text rangeOfComposedCharacterSequenceAtIndex: end];
        if (cluster.location < end)
            end = cluster.location;
    }
    return [string attributedSubstringFromRange:
            NSMakeRange(start, end > start ? end - start : 0)];
}

// The string reduced to a single line that fits the width, with an ellipsis in place of the
// removed characters: at the end (tail), at the start (head) or around the middle. The result
// always has an ellipsis, so the caller decides whether the string needs one at all. Other line
// break modes leave the string as it is.
__attribute__((visibility("hidden"))) NSAttributedString *NSStringDrawerEllipsizedString(
        NSAttributedString *string, CGFloat width, NSLineBreakMode lineBreakMode) {
    if ([string length] == 0)
        return string;

    // Get the attributes of the last character
    NSDictionary *attributes = [string attributesAtIndex:[string length] - 1 effectiveRange: NULL];
    NSAttributedString *ellipsis = [[[NSAttributedString alloc] initWithString:DARLING_USTR("…") attributes: attributes] autorelease];

    NSInteger left = 0;
    NSInteger right = [string length] + 1;
    NSInteger mid;

    NSMutableAttributedString *tmpString = nil;

    // Handle each truncation case separately
    // Search for the truncation point using binary search (fast approach)
    switch (lineBreakMode) {
        case NSLineBreakByTruncatingHead: {
            while (left + 1 < right) {
                mid = (left + right) / 2;
                NSAttributedString *clippedTitle = titleSubstring(string, NSMakeRange([string length] - mid, mid));
                tmpString = [[[NSMutableAttributedString alloc]
                    initWithAttributedString:ellipsis] autorelease];
                [tmpString appendAttributedString:clippedTitle];

                CGSize tmpSize = [tmpString size];

                if (tmpSize.width > width) {
                    right = mid;
                } else {
                    left = mid;
                }
            }
            tmpString = [[[NSMutableAttributedString alloc]
                initWithAttributedString:ellipsis] autorelease];
            [tmpString appendAttributedString:titleSubstring(string, NSMakeRange([string length] - left, left))];
            break;
        }

        case NSLineBreakByTruncatingMiddle: {
            while (left + 1 < right) {
                mid = (left + right) / 2;
                NSInteger prefixLength = (mid + 1) / 2;
                NSInteger suffixLength = mid / 2;
                NSAttributedString *clippedTitle = titleSubstring(string, NSMakeRange(0, prefixLength));
                NSAttributedString *clippedTail = titleSubstring(string, NSMakeRange([string length] - suffixLength, suffixLength));

                tmpString = [[[NSMutableAttributedString alloc]
                    initWithAttributedString:clippedTitle] autorelease];
                [tmpString appendAttributedString:ellipsis];
                [tmpString appendAttributedString:clippedTail];

                CGSize tmpSize = [tmpString size];

                if (tmpSize.width > width) {
                    right = mid;
                } else {
                    left = mid;
                }
            }
            NSInteger prefixLength = (left + 1) / 2;
            NSInteger suffixLength = left / 2;
            NSAttributedString *clippedTitle = titleSubstring(string, NSMakeRange(0, prefixLength));
            NSAttributedString *clippedTail = titleSubstring(string, NSMakeRange([string length] - suffixLength, suffixLength));

            tmpString = [[[NSMutableAttributedString alloc]
                initWithAttributedString:clippedTitle] autorelease];
            [tmpString appendAttributedString:ellipsis];
            [tmpString appendAttributedString:clippedTail];
            break;
        }

        case NSLineBreakByTruncatingTail: {
            while (left + 1 < right) {
                mid = (left + right) / 2;
                NSAttributedString *clippedTitle = titleSubstring(string, NSMakeRange(0, mid));
                tmpString = [[[NSMutableAttributedString alloc]
                    initWithAttributedString:clippedTitle] autorelease];
                [tmpString appendAttributedString:ellipsis];

                CGSize tmpSize = [tmpString size];

                if (tmpSize.width > width) {
                    right = mid;
                } else {
                    left = mid;
                }
            }
            NSAttributedString *clippedTitle = titleSubstring(string, NSMakeRange(0, left));
            tmpString = [[[NSMutableAttributedString alloc]
                initWithAttributedString:clippedTitle] autorelease];
            [tmpString appendAttributedString:ellipsis];
            break;
        }
        default:
            break;
    }

    return tmpString != nil ? tmpString : string;
}

@implementation NSAttributedString (NSStringDrawer)

// Draw self in the rect, clipped - add ellipsis if needed

- (void) _clipAndDrawInRect: (NSRect) rect
             truncatingTail: (BOOL) truncateTail {

    if (truncateTail) {
        [self _clipAndDrawInRect: rect
                   lineBreakMode: NSLineBreakByTruncatingTail];
    } else {
        [self _clipAndDrawInRect: rect
                   lineBreakMode: NSLineBreakByClipping];
    }
}

- (void) _clipAndDrawInRect: (NSRect) rect {
   [self _clipAndDrawInRect: rect truncatingTail: YES];
}

- (void) _clipAndDrawInRect: (NSRect) rect
              lineBreakMode: (NSLineBreakMode) lineBreakMode {

    // Get the current graphics context and save its state
    CGContextRef graphicsPort = NSCurrentGraphicsPort();
    CGContextSaveGState(graphicsPort);

    NSAttributedString *string = self;
    NSSize size = [string size];

    // Clip the drawing to the specified rectangle. Glyphs of a font that stands in for the string's own may reach above
    // and below lines that fit in it (macOS 26.7.3).
    NSRect clip = rect;
    CGFloat above, below;
    if (size.height <= rect.size.height + 0.5 &&
        [[NSStringDrawer sharedStringDrawer] _overhangOfString: self above: &above below: &below]) {
        clip.origin.y -= [[NSGraphicsContext currentContext] isFlipped] ? above : below;
        clip.size.height += above + below;
    }
    CGContextClipToRect(graphicsPort, clip);

    // Check if the string width is larger than the rect and if truncation is necessary
    if (size.width > rect.size.width &&
        [string length] > 0 &&
        (lineBreakMode == NSLineBreakByTruncatingHead ||
         lineBreakMode == NSLineBreakByTruncatingMiddle ||
         lineBreakMode == NSLineBreakByTruncatingTail)) {

        string = NSStringDrawerEllipsizedString(string, rect.size.width, lineBreakMode);
    }

    [[NSStringDrawer sharedStringDrawer] drawAttributedString:string inRect:rect];
    CGContextRestoreGState(graphicsPort);
}

@end

@implementation NSStringDrawer_CacheItem
-(instancetype) initWithString: (NSString *) string
     attributes: (NSDictionary *) attribs
        maxSize: (NSSize) size
{
    _string = [string retain];
    _attributes = [attribs retain];
    _maxSize = size;

    return self;
}

-(instancetype) initWithAttributedString: (NSAttributedString *) string
                                 maxSize: (NSSize) size;
{
    _attributedString = [string retain];
    _maxSize = size;

    return self;
}

// Keys that stay in a cache have to snapshot what they were given. NSCache
// retains its keys, so a caller mutating a string it drew with would move a
// live key out from under its own hash, leaving an entry that can neither be
// found again nor evicted when the cache trims.
-(instancetype) initWithCopiedString: (NSString *) string
                          attributes: (NSDictionary *) attribs
                             maxSize: (NSSize) size
{
    _string = [string copy];
    _attributes = [attribs copy];
    _maxSize = size;

    return self;
}

-(instancetype) initWithCopiedAttributedString: (NSAttributedString *) string
                                       maxSize: (NSSize) size
{
    _attributedString = [string copy];
    _maxSize = size;

    return self;
}

- (NSUInteger) hash {
    NSUInteger h;

    if (_attributedString != nil)
        h = [_attributedString hash];
    else
        h = [_string hash] ^ [_attributes hash];

    return h ^ ((unsigned long)(_maxSize.width * _maxSize.height));
}

- (BOOL) isEqual: (id) object {
    if (self == object) {
        return YES;
    }
    if (![object isKindOfClass: [NSStringDrawer_CacheItem class]]) {
        return NO;
    }
    NSStringDrawer_CacheItem *oo = (NSStringDrawer_CacheItem *) object;

    if (!CGSizeEqualToSize(_maxSize, oo->_maxSize))
        return NO;

    if ((_attributedString == nil) != (oo->_attributedString == nil))
        return NO;

    if (_attributedString != nil) {
        if (![_attributedString isEqual: oo->_attributedString])
            return NO;
    } else {
        if (_string != oo->_string && ![_string isEqual: oo->_string])
            return NO;

        if (_attributes != oo->_attributes &&
            ![_attributes isEqual: oo->_attributes])
            return NO;
    }

    return YES;
}

- (void) dealloc {
    [_string release];
    [_attributes release];
    [_attributedString release];
    [super dealloc];
}
@end

@implementation NSStringDrawer_Engine

- (void) _setUpWithMaxSize: (NSSize) size {
    _textStorage = [NSTextStorage new];
    _layoutManager = [NSStringDrawerLayoutManager new];
    _textContainer = [[NSTextContainer alloc] init];
    [_textContainer setLineFragmentPadding: 0];

    [_textStorage addLayoutManager: _layoutManager];
    [_layoutManager addTextContainer: _textContainer];
    [_textContainer setContainerSize: size];
}

- (instancetype) initWithString: (NSString *) string
                     attributes: (NSDictionary *) attributes
                        maxSize: (NSSize) size {
    self = [super init];
    if (self != nil) {
        [self _setUpWithMaxSize: size];

        [(NSStringDrawerLayoutManager *) _layoutManager setUnfixedString: string attributes: attributes];
        [_textStorage beginEditing];
        [_textStorage
                replaceCharactersInRange: NSMakeRange(0, [_textStorage length])
                              withString: string];
        [_textStorage setAttributes: attributes
                              range: NSMakeRange(0, [_textStorage length])];
        [_textStorage endEditing];
    }
    return self;
}

- (instancetype) initWithAttributedString: (NSAttributedString *) string
                                  maxSize: (NSSize) size {
    self = [super init];
    if (self != nil) {
        [self _setUpWithMaxSize: size];

        [(NSStringDrawerLayoutManager *) _layoutManager setUnfixedString: string];
        [_textStorage setAttributedString: string];
    }
    return self;
}

- (void) drawAtPoint: (NSPoint) point {
    NSRange glyphRange =
            [_layoutManager glyphRangeForTextContainer: _textContainer];
    [_layoutManager drawBackgroundForGlyphRange: glyphRange
                                        atPoint: point];
    [_layoutManager drawGlyphsForGlyphRange: glyphRange atPoint: point];
}

- (void) dealloc {
    [_textStorage release];
    [_layoutManager release];
    [_textContainer release];
    [super dealloc];
}

@end
