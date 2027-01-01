#import <CoreText/CTFrameSetter.h>
#import <CoreText/CTFrame.h>
#import "KTFrameInternal.h"
#import "CTLineSPI.h"
#import <Foundation/NSObjCRuntime.h>
#include <CoreFoundation/CFRuntime.h>
#include <pthread.h>
#include <math.h>
#include <limits.h>

static const CFStringRef typesetterKey = CFSTR("KTFramesetterTypesetter");
static const CFStringRef lengthKey = CFSTR("KTFramesetterLength");
static CFTypeID framesetterType;
static pthread_once_t registerOnce = PTHREAD_ONCE_INIT;
static const CFRuntimeClass framesetterClass = {
    0, "CTFramesetter", NULL, NULL, KTCoreTextFinalizeObject, NULL, NULL, NULL, NULL,
};
static void registerFramesetter(void) { framesetterType = _CFRuntimeRegisterClass(&framesetterClass); }
CFTypeID CTFramesetterGetTypeID(void) {
    pthread_once(&registerOnce, registerFramesetter);
    return framesetterType;
}

CTFramesetterRef CTFramesetterCreateWithTypesetter(CTTypesetterRef typesetter) {
    if (!typesetter) return NULL;
    CFAttributedStringRef string = KTTypesetterString(typesetter);
    if (!string) return NULL;
    CFIndex length = CFAttributedStringGetLength(string);
    CFMutableDictionaryRef storage = CFDictionaryCreateMutable(NULL, 0,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (!storage) return NULL;
    CFDictionarySetValue(storage, typesetterKey, typesetter);
    KTCoreTextDictionarySetIndex(storage, lengthKey, length);
    CTFramesetterRef result = (CTFramesetterRef)KTCoreTextCreateObject(CTFramesetterGetTypeID(), storage);
    CFRelease(storage);
    return result;
}

CTFramesetterRef CTFramesetterCreateWithAttributedString(CFAttributedStringRef string) {
    if (!string) return NULL;
    CFAttributedStringRef copy = CFAttributedStringCreateCopy(NULL, string);
    if (!copy) return NULL;
    CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString(copy);
    CFRelease(copy);
    if (!typesetter) return NULL;
    CTFramesetterRef result = CTFramesetterCreateWithTypesetter(typesetter);
    CFRelease(typesetter);
    return result;
}

CTTypesetterRef CTFramesetterGetTypesetter(CTFramesetterRef framesetter) {
    return framesetter ? (CTTypesetterRef)CFDictionaryGetValue(KTCoreTextObjectDictionary(framesetter), typesetterKey) : NULL;
}

static bool normalizeRange(CTFramesetterRef framesetter, CFRange *range) {
    if (!framesetter || range->location < 0 || range->length < 0) return false;
    CFIndex length = KTCoreTextDictionaryGetIndex(KTCoreTextObjectDictionary(framesetter), lengthKey);
    if (range->location > length || range->length > length - range->location) return false;
    if (!range->length) range->length = length - range->location;
    return true;
}

// The frame attributes the layout supports: kCTFrameMaximumNumberOfLinesAttributeName, a
// non-negative CFNumber (0 for no limit). False for any other attribute, which the layout does
// not implement, and for a value of the wrong kind.
static bool frameAttributes(CFDictionaryRef attributes, CFIndex *maximumLines) {
    *maximumLines = 0;
    if (!attributes) return true;
    CFIndex count = CFDictionaryGetCount(attributes);
    CFTypeRef value = CFDictionaryGetValue(attributes, kCTFrameMaximumNumberOfLinesAttributeName);
    if (count == 0) return true;
    if (count != 1 || !value || CFGetTypeID(value) != CFNumberGetTypeID()) return false;
    double lines;
    if (!CFNumberGetValue((CFNumberRef)value, kCFNumberDoubleType, &lines) || !(lines >= 0)) return false;
    *maximumLines = lines >= (double)LONG_MAX ? LONG_MAX : (CFIndex)lines;
    return true;
}

// How far across the free width of its frame a line goes.
static CGFloat flushFactor(const KTParagraphLayout *style, CTLineRef line)
{
    switch (style->alignment) {
    case kCTTextAlignmentLeft: return 0;
    case kCTTextAlignmentRight: return 1;
    case kCTTextAlignmentCenter: return 0.5;
    default: return KTLineIsRightToLeft(line) ? 1 : 0;
    }
}

// The room between the top of a line and the bottom of its descent. The leading is not a part of it.
static CGFloat lineBox(const KTParagraphLayout *style, CGFloat *ascent, CGFloat *descent, CGFloat *baseline)
{
    // QUIRK: the multiple does not scale the leading. It moves the baseline by the full height change and keeps the
    // line metrics. Black-box, macOS 27.3 (tier 2). Test: tests/coretext-line-heights.m
    CGFloat natural = *ascent + *descent;
    CGFloat height = natural;
    if (style->heightMultiple > 0) height *= style->heightMultiple;
    if (!isfinite(height)) return height;
    *baseline = *ascent + (height - natural);
    CGFloat bounded = height;
    if (style->maxHeight > 0) bounded = MIN(bounded, style->maxHeight);
    bounded = MAX(bounded, style->minHeight);
    if (bounded != height) {
        // QUIRK: a height limit moves the baseline by half of its change, rounded down, and splits the height into
        // ascent and descent there. The minimum wins over the maximum.
        // Black-box, macOS 27.3 (tier 2). Test: tests/coretext-line-heights.m
        *baseline += floor((bounded - height) / 2);
        *ascent = *baseline;
        *descent = bounded - *baseline;
    }
    return bounded;
}

// The room between a line and the one below it.
static CGFloat lineGap(const KTParagraphLayout *style, CGFloat leading)
{
    CGFloat gap = leading + style->spacingAdjustment;
    // QUIRK: a minimum of 0 is no minimum: a negative adjustment then brings the lines closer together, whether the
    // minimum was set to 0 or left out. Any other minimum, also a negative one, holds. The maximum wins over it.
    // Not documented. Evidence: black-box observation on macOS 27.3 (tier 2). Test: tests/coretext-line-heights.m
    if (style->minSpacing != 0) gap = MAX(gap, style->minSpacing);
    return MIN(gap, style->maxSpacing);
}

// Where the line that starts at index has to end: after the next separator, whatever the break mode.
static CFIndex hardLineEnd(CFStringRef text, CFIndex index, CFIndex end)
{
    CFStringInlineBuffer buffer;
    CFStringInitInlineBuffer(text, &buffer, CFRangeMake(index, end - index));
    for (CFIndex i = 0; i < end - index; ++i) {
        UniChar c = CFStringGetCharacterFromInlineBuffer(&buffer, i);
        // the other separators end the paragraph
        if (c == 0x000B || c == 0x000C || c == 0x0085 || c == 0x2028)
            return index + i + 1;
    }
    return end;
}

static CGSize layout(CTFramesetterRef framesetter, CFRange range, CGSize constraints, CFIndex maximumLines,
                      CFMutableArrayRef lines, CFMutableDataRef origins, CFRange *fit, bool *valid) {
    *valid = true;
    CFIndex cursor = range.location, end = range.location + range.length;
    CGFloat usedHeight = 0, usedWidth = 0, lastLeading = 0;
    CFIndex lineCount = 0;
    CTTypesetterRef typesetter = CTFramesetterGetTypesetter(framesetter);
    CFAttributedStringRef string = KTTypesetterString(typesetter);
    CFStringRef text = CFAttributedStringGetString(string);
    CFIndex paragraphStart = 0, paragraphEnd = cursor, hardEnd = cursor, styleEnd = cursor;
    KTParagraphLayout style;
    CGFloat spacing = 0, after = 0;
    bool anySized = false;
    while (cursor < end && constraints.width > 0 && constraints.height > 0 &&
           (maximumLines == 0 || lineCount < maximumLines)) {
        if (cursor >= paragraphEnd) {
            CFStringGetParagraphBounds(text, CFRangeMake(cursor, 1), &paragraphStart, &paragraphEnd, NULL);
            paragraphEnd = MIN(paragraphEnd, end);
            if (paragraphEnd <= cursor) break;
        }
        if (cursor >= hardEnd) hardEnd = hardLineEnd(text, cursor, paragraphEnd);
        // QUIRK: the first character of each line supplies its indents, alignment, break mode, height settings and the
        // spacing below it. Not documented. Evidence: black-box observation on macOS 27.3 (tier 2).
        // Tests: tests/coretext-paragraph-indents.m, tests/coretext-line-break-modes.m, tests/coretext-line-heights.m
        if (cursor >= styleEnd) {
            CFRange effective;
            CFTypeRef attribute = CFAttributedStringGetAttribute(string, cursor, kCTParagraphStyleAttributeName,
                                                                 &effective);
            styleEnd = effective.location + effective.length;
            KTGetParagraphLayout(attribute, &style);
        }
        bool sized = style.heightMultiple > 0 || style.minHeight > 0 || style.maxHeight > 0;
        CGFloat gap = spacing;
        // QUIRK: between paragraphs, the last line above supplies the spacing after and the first line below the
        // spacing before; the top of the frame has none.
        // Not documented. Evidence: black-box observation on macOS 27.3 (tier 2). Test: tests/coretext-line-heights.m
        if (lineCount && cursor == paragraphStart)
            gap += after + style.paragraphSpacingBefore;
        // Both are measured from the leading edge.
        CGFloat head = cursor == paragraphStart ? style.firstIndent : style.headIndent;
        CGFloat tail = style.tailIndent > 0 ? style.tailIndent : constraints.width + style.tailIndent;
        CGFloat freeWidth = tail - head;
        if (!isfinite(gap) || !isfinite(freeWidth)) break;

        // The last line a line limit allows holds the rest of the text, cut at its end to fit:
        // observed on macOS 26.7.3 (black-box; the frame's visible range and the fit range then
        // cover all the text). Test: tests/coretext-spi-lines.c
        bool lastAllowed = maximumLines != 0 && lineCount == maximumLines - 1;
        CFIndex count = (lastAllowed ? end : hardEnd) - cursor;
        CTLineRef line;
        if (!lastAllowed && style.breakMode <= kCTLineBreakByCharWrapping)
            line = KTTypesetterCreateFrameLine(typesetter, cursor, hardEnd, freeWidth, head, &style, &count);
        else
            line = KTTypesetterCreateLine(typesetter, CFRangeMake(cursor, count), head, &style);
        if (!line) { *valid = false; return CGSizeZero; }
        CTLineRef adjusted = NULL;
        if (lastAllowed) {
            adjusted = CTLineCreateTruncatedLine(line, MAX(0, freeWidth), kCTLineTruncationEnd, NULL);
        } else if (style.breakMode >= kCTLineBreakByTruncatingHead) {
            CTLineTruncationType type = kCTLineTruncationMiddle;
            if (style.breakMode == kCTLineBreakByTruncatingHead) type = kCTLineTruncationStart;
            if (style.breakMode == kCTLineBreakByTruncatingTail) type = kCTLineTruncationEnd;
            adjusted = KTLineCreateTruncatedWithEllipsis(line, MAX(0, freeWidth), type);
            // QUIRK: the frame ends at a line that has to be cut and has no room for the ellipsis. Truncation in the
            // middle first tries what fits in half of the width, without an ellipsis.
            // Not documented. Evidence: black-box observation on macOS 27.3 (tier 2).
            // Test: tests/coretext-line-break-modes.m
            if (!adjusted && type == kCTLineTruncationMiddle)
                adjusted = CTLineCreateTruncatedLine(line, MAX(0, freeWidth) / 2, kCTLineTruncationEnd, NULL);
            if (!adjusted || CTLineGetGlyphCount(adjusted) == 0) {
                if (adjusted) CFRelease(adjusted);
                CFRelease(line);
                break;
            }
        } else if (style.alignment == kCTTextAlignmentJustified && cursor + count < hardEnd &&
                   freeWidth > 0 && constraints.width != CGFLOAT_MAX) {
            // A forced cluster can be wider than the measure. Justification only stretches wrapped lines.
            if (CTLineGetTypographicBounds(line, NULL, NULL, NULL) - CTLineGetTrailingWhitespaceWidth(line) < freeWidth)
                adjusted = CTLineCreateJustifiedLine(line, 1, freeWidth);
        }
        if (adjusted) { CFRelease(line); line = adjusted; }

        CGFloat ascent, descent, leading;
        CGFloat width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
        CGFloat baseline = ascent, height = ascent + descent;
        CGFloat originalAscent = ascent, originalDescent = descent;
        if (sized) height = lineBox(&style, &ascent, &descent, &baseline);
        if (!isfinite(width) || !isfinite(height) || !isfinite(baseline) || !isfinite(leading) || height < 0) {
            CFRelease(line); *valid = false; return CGSizeZero;
        }
        CGFloat top = usedHeight + gap;
        CGFloat bottom = top + height;
        // GUESS: a line without height settings needs room for its leading as well. macOS 27.3 leaves the leading of
        // the last line out and rounds the metrics to whole points, which would move every line of plain text.
        if (!isfinite(bottom) || bottom + (sized ? 0 : leading) > constraints.height) {
            CFRelease(line);
            break;
        }
        CGFloat content = width - CTLineGetTrailingWhitespaceWidth(line);
        if (lines && (ascent != originalAscent || descent != originalDescent)) {
            adjusted = KTLineCopyWithMetrics(line, ascent, descent, leading);
            CFRelease(line);
            if (!adjusted) { *valid = false; return CGSizeZero; }
            line = adjusted;
        }
        if (origins) {
            // The leading edge of a right-to-left line is the right one.
            CGFloat left = KTLineIsRightToLeft(line) ? constraints.width - tail : head;
            CGPoint origin = CGPointMake(left + flushFactor(&style, line) * (freeWidth - content),
                                         constraints.height - top - baseline);
            CFDataAppendBytes(origins, (const UInt8 *)&origin, sizeof(origin));
        }
        if (lines) CFArrayAppendValue(lines, line);
        CFRelease(line);
        // QUIRK: the suggested width includes the insets. Whitespace at the end of a line counts only with character
        // wrapping, where it has to fit. Black-box, macOS 27.3 (tier 2).
        // Tests: tests/coretext-paragraph-indents.m, tests/coretext-line-break-modes.m
        CGFloat needed = style.breakMode == kCTLineBreakByCharWrapping ? width : content;
        usedWidth = MAX(usedWidth, head + needed - MIN(0, style.tailIndent));
        usedHeight = bottom;
        lastLeading = leading;
        spacing = lineGap(&style, leading);
        anySized |= sized;
        cursor += count;
        lineCount++;
        if (cursor == paragraphEnd) after = style.paragraphSpacing;
    }
    if (fit) *fit = CFRangeMake(range.location, cursor - range.location);
    // QUIRK: the suggested height ends at the descent of the last line and is rounded up to a whole point, even past the
    // constraint. Black-box, macOS 27.3 (tier 2). Test: tests/coretext-line-heights.m
    // GUESS: only with height settings; see above for text without them.
    usedHeight = anySized ? ceil(usedHeight) : usedHeight + lastLeading;
    return CGSizeMake(usedWidth, usedHeight);
}

CTFrameRef CTFramesetterCreateFrame(CTFramesetterRef framesetter, CFRange range,
                                     CGPathRef path, CFDictionaryRef attributes) {
    CGRect bounds;
    CFIndex maximumLines;
    if (!normalizeRange(framesetter, &range) || !path || !CGPathIsRect(path, &bounds) ||
        !frameAttributes(attributes, &maximumLines)) return NULL;
    if (!isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
        !isfinite(bounds.size.width) || !isfinite(bounds.size.height) ||
        bounds.size.width < 0 || bounds.size.height < 0) return NULL;
    CFMutableArrayRef lines = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    CFMutableDataRef origins = CFDataCreateMutable(NULL, 0);
    CFMutableDictionaryRef storage = CFDictionaryCreateMutable(NULL, 0,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CGPathRef pathCopy = CGPathCreateCopy(path);
    CFDictionaryRef attributesCopy = attributes ? CFDictionaryCreateCopy(NULL, attributes) : NULL;
    CFDataRef requestedData = CFDataCreate(NULL, (const UInt8 *)&range, sizeof(range));
    CFDataRef visibleData = NULL;
    CTFrameRef frame = NULL;
    if (!lines || !origins || !storage || !pathCopy || !requestedData ||
        (attributes && !attributesCopy)) goto cleanup;
    CFRange visible;
    bool valid;
    layout(framesetter, range, bounds.size, maximumLines, lines, origins, &visible, &valid);
    if (!valid) goto cleanup;
    visibleData = CFDataCreate(NULL, (const UInt8 *)&visible, sizeof(visible));
    if (!visibleData) goto cleanup;
    CFDictionarySetValue(storage, KTFrameLinesKey, lines);
    CFDictionarySetValue(storage, KTFrameOriginsKey, origins);
    CFDictionarySetValue(storage, KTFramePathKey, pathCopy);
    if (attributesCopy) CFDictionarySetValue(storage, KTFrameAttributesKey, attributesCopy);
    CFDictionarySetValue(storage, KTFrameStringRangeKey, requestedData);
    CFDictionarySetValue(storage, KTFrameVisibleRangeKey, visibleData);
    frame = (CTFrameRef)KTCoreTextCreateObject(CTFrameGetTypeID(), storage);
cleanup:
    if (visibleData) CFRelease(visibleData);
    if (requestedData) CFRelease(requestedData);
    if (attributesCopy) CFRelease(attributesCopy);
    if (pathCopy) CGPathRelease(pathCopy);
    if (storage) CFRelease(storage);
    if (lines) CFRelease(lines);
    if (origins) CFRelease(origins);
    return frame;
}

CGSize CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterRef framesetter,
        CFRange range, CFDictionaryRef attributes, CGSize constraints, CFRange *fit) {
    CFIndex maximumLines;
    if (!normalizeRange(framesetter, &range) || !frameAttributes(attributes, &maximumLines) ||
        !isfinite(constraints.width) || !isfinite(constraints.height) ||
        constraints.width < 0 || constraints.height < 0) {
        if (fit) *fit = CFRangeMake(0, 0);
        return CGSizeZero;
    }
    bool valid;
    CGSize size = layout(framesetter, range, constraints, maximumLines, NULL, NULL, fit, &valid);
    if (!valid && fit) *fit = CFRangeMake(0, 0);
    return size;
}
