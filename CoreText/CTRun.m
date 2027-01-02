#import <CoreText/CTRun.h>
#import <Foundation/NSException.h>
#import "KTCoreTextInternal.h"
#include "KTDefaultIgnorables.h"
#import "CTFontSPI.h"
#include <string.h>
#include <math.h>
#include <stdlib.h>

static CFRange normalizedRange(CTRunRef run, CFRange range)
{
    CFIndex count = CTRunGetGlyphCount(run);
    if (range.location < 0 || range.location > count || range.length < 0)
        return CFRangeMake(0, 0);
    if (range.length == 0 || range.length > count - range.location)
        range.length = count - range.location;
    return range;
}

CFTypeID CTRunGetTypeID(void)
{
    return KTCoreTextRunGetTypeID();
}

CFIndex CTRunGetGlyphCount(CTRunRef run)
{
    if (run == NULL)
        return 0;
    return KTCoreTextDictionaryGetIndex(KTCoreTextObjectDictionary(run),
                                         KTRunGlyphCountKey);
}

CFDictionaryRef CTRunGetAttributes(CTRunRef run)
{
    if (run == NULL)
        return NULL;
    return CFDictionaryGetValue(KTCoreTextObjectDictionary(run), KTRunAttributesKey);
}

CTRunStatus CTRunGetStatus(CTRunRef run)
{
    if (run == NULL)
        return kCTRunStatusNoStatus;
    return (CTRunStatus) KTCoreTextDictionaryGetIndex(KTCoreTextObjectDictionary(run), KTRunStatusKey);
}

const CGGlyph *CTRunGetGlyphsPtr(CTRunRef run)
{
    if (run == NULL)
        return NULL;
    CFDataRef data = CFDictionaryGetValue(KTCoreTextObjectDictionary(run),
                                          KTRunGlyphsKey);
    return (const CGGlyph *)CFDataGetBytePtr(data);
}

void CTRunGetGlyphs(CTRunRef run, CFRange range, CGGlyph *buffer)
{
    if (buffer == NULL)
        return;
    range = normalizedRange(run, range);
    if (range.length == 0)
        return;
    memcpy(buffer, CTRunGetGlyphsPtr(run) + range.location,
           (size_t)range.length * sizeof(*buffer));
}

const CGPoint *CTRunGetPositionsPtr(CTRunRef run)
{
    if (run == NULL)
        return NULL;
    CFDataRef data = CFDictionaryGetValue(KTCoreTextObjectDictionary(run),
                                          KTRunPositionsKey);
    return (const CGPoint *)CFDataGetBytePtr(data);
}

void CTRunGetPositions(CTRunRef run, CFRange range, CGPoint *buffer)
{
    if (buffer == NULL)
        return;
    range = normalizedRange(run, range);
    if (range.length == 0)
        return;
    memcpy(buffer, CTRunGetPositionsPtr(run) + range.location,
           (size_t)range.length * sizeof(*buffer));
}

const CGSize *CTRunGetAdvancesPtr(CTRunRef run)
{
    if (run == NULL)
        return NULL;
    CFDataRef data = CFDictionaryGetValue(KTCoreTextObjectDictionary(run),
                                          KTRunAdvancesKey);
    return (const CGSize *)CFDataGetBytePtr(data);
}

void CTRunGetAdvances(CTRunRef run, CFRange range, CGSize *buffer)
{
    if (buffer == NULL)
        return;
    range = normalizedRange(run, range);
    if (range.length == 0)
        return;
    memcpy(buffer, CTRunGetAdvancesPtr(run) + range.location,
           (size_t)range.length * sizeof(*buffer));
}

const CFIndex *CTRunGetStringIndicesPtr(CTRunRef run)
{
    if (run == NULL)
        return NULL;
    CFDataRef data = CFDictionaryGetValue(KTCoreTextObjectDictionary(run),
                                          KTRunIndicesKey);
    return (const CFIndex *)CFDataGetBytePtr(data);
}

void CTRunGetStringIndices(CTRunRef run, CFRange range, CFIndex *buffer)
{
    if (buffer == NULL)
        return;
    range = normalizedRange(run, range);
    if (range.length == 0)
        return;
    memcpy(buffer, CTRunGetStringIndicesPtr(run) + range.location,
           (size_t)range.length * sizeof(*buffer));
}

CFRange CTRunGetStringRange(CTRunRef run)
{
    if (run == NULL)
        return CFRangeMake(kCFNotFound, 0);
    CFDictionaryRef dictionary = KTCoreTextObjectDictionary(run);
    return CFRangeMake(KTCoreTextDictionaryGetIndex(
                               dictionary, KTRunRangeLocationKey),
                       KTCoreTextDictionaryGetIndex(
                               dictionary, KTRunRangeLengthKey));
}

double CTRunGetTypographicBounds(CTRunRef run, CFRange range, CGFloat *ascent,
                                 CGFloat *descent, CGFloat *leading)
{
    if (run == NULL)
        return 0;
    CFDictionaryRef dictionary = KTCoreTextObjectDictionary(run);
    if (ascent != NULL)
        *ascent = KTCoreTextDictionaryGetFloat(dictionary, KTRunAscentKey);
    if (descent != NULL)
        *descent = KTCoreTextDictionaryGetFloat(dictionary, KTRunDescentKey);
    if (leading != NULL)
        *leading = KTCoreTextDictionaryGetFloat(dictionary, KTRunLeadingKey);

    range = normalizedRange(run, range);
    const CGSize *advances = CTRunGetAdvancesPtr(run);
    CGFloat width = 0;
    for (CFIndex index = 0; index < range.length; ++index)
        width += advances[range.location + index].width;
    return width;
}

CGRect KTCoreTextRunImageBounds(CTRunRef run, const CGAffineTransform *textMatrix,
                                CFRange range, bool *outValid)
{
    if (outValid != NULL)
        *outValid = false;
    if (run == NULL)
        return CGRectNull;
    CFIndex glyphCount = CTRunGetGlyphCount(run);
    if (range.location < 0 || range.length < 0 || range.location > glyphCount ||
        (range.location == glyphCount && range.length > 0))
        return CGRectNull;
    if (textMatrix != NULL && !KTCoreTextIsFiniteTransform(*textMatrix))
        return CGRectNull;

    range = normalizedRange(run, range);
    if (range.length == 0) {
        if (outValid != NULL)
            *outValid = true;
        return CGRectNull;
    }

    CFDictionaryRef attributes = CTRunGetAttributes(run);
    if (attributes == NULL)
        return CGRectNull;
    CTFontRef font = (CTFontRef)CFDictionaryGetValue(attributes, kCTFontAttributeName);
    if (font == NULL)
        return CGRectNull;
    const CGGlyph *glyphs = CTRunGetGlyphsPtr(run);
    const CGPoint *positions = CTRunGetPositionsPtr(run);
    if (glyphs == NULL || positions == NULL)
        return CGRectNull;
    glyphs += range.location;
    positions += range.location;

    if (outValid != NULL)
        *outValid = true;

    bool hasMatrix = textMatrix != NULL && !CGAffineTransformIsIdentity(*textMatrix);
    bool transformPerGlyph = hasMatrix && (textMatrix->b != 0 || textMatrix->c != 0);

    enum { KT_BOUNDS_STACK_CAP = 128 };
    CGRect rects[KT_BOUNDS_STACK_CAP];
    CGRect total = CGRectNull;
    CFIndex offset = 0;
    while (offset < range.length) {
        CFIndex chunk = range.length - offset;
        if (chunk > KT_BOUNDS_STACK_CAP)
            chunk = KT_BOUNDS_STACK_CAP;
        const CGGlyph *chunkGlyphs = glyphs + offset;
        const CGPoint *chunkPositions = positions + offset;
        // Skip the chunk if the font has no graphics font (leaving rects unset)
        // or if every glyph in the chunk has an empty bounding box.
        CGRect chunkBounds = CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationDefault,
                                                             chunkGlyphs, rects, chunk);
        if (!CGRectIsNull(chunkBounds) && !CGRectIsEmpty(chunkBounds)) {
            for (CFIndex i = 0; i < chunk; ++i) {
                if (chunkGlyphs[i] == KT_DELETED_GLYPH)
                    continue;
                CGRect rect = rects[i];
                CGPoint pos = chunkPositions[i];
                if (CGRectIsNull(rect) || CGRectIsEmpty(rect) ||
                    !KTCoreTextIsFiniteRect(rect) || !isfinite(pos.x) || !isfinite(pos.y))
                    continue;
                rect = CGRectStandardize(rect);
                rect.origin.x += pos.x;
                rect.origin.y += pos.y;
                if (!isfinite(rect.origin.x) || !isfinite(rect.origin.y) ||
                    !isfinite(rect.origin.x + rect.size.width) ||
                    !isfinite(rect.origin.y + rect.size.height))
                    continue;
                if (transformPerGlyph) {
                    rect = CGRectApplyAffineTransform(rect, *textMatrix);
                    if (CGRectIsNull(rect) || !KTCoreTextIsFiniteRect(rect))
                        continue;
                    rect = CGRectStandardize(rect);
                }
                CGRect merged = CGRectUnion(total, rect);
                if (!KTCoreTextIsFiniteRect(merged))
                    continue;
                total = merged;
            }
        }
        offset += chunk;
    }

    if (!CGRectIsNull(total) && hasMatrix && !transformPerGlyph) {
        CGRect transformed = CGRectApplyAffineTransform(total, *textMatrix);
        if (CGRectIsNull(transformed) || !KTCoreTextIsFiniteRect(transformed)) {
            if (outValid != NULL)
                *outValid = false;
            return CGRectNull;
        }
        total = CGRectStandardize(transformed);
    }
    return total;
}

CGRect CTRunGetImageBounds(CTRunRef run, CGContextRef context, CFRange range)
{
    if (run == NULL)
        return CGRectNull;
    CGAffineTransform textMatrix;
    const CGAffineTransform *matrixPtr = NULL;
    if (context != NULL) {
        textMatrix = CGContextGetTextMatrix(context);
        matrixPtr = &textMatrix;
    }
    bool valid = false;
    CGRect bounds = KTCoreTextRunImageBounds(run, matrixPtr, range, &valid);
    if (!valid)
        return CGRectNull;
    return CGRectIsNull(bounds) ? CGRectZero : bounds;
}

CGAffineTransform CTRunGetTextMatrix(CTRunRef run)
{
    return CGAffineTransformIdentity;
}

void CTRunGetBaseAdvancesAndOrigins(CTRunRef run, CFRange range,
                                    CGSize *advancesBuffer,
                                    CGPoint *originsBuffer)
{
    // Each accessor normalizes the original caller range exactly once.
    if (advancesBuffer != NULL)
        CTRunGetAdvances(run, range, advancesBuffer);
    if (originsBuffer != NULL)
        CTRunGetPositions(run, range, originsBuffer);
}

// The colour a run is drawn in. kCTForegroundColorAttributeName holds a CGColor. Attributed strings made for the text system
// hold an NSColor under NSForegroundColorAttributeName ("NSColor"); CoreText draws those too, converting with -CGColor.
// kCTForegroundColorAttributeName wins when it holds a colour (CGColor or NSColor); a value under either key that is no
// colour is ignored, and the other key is tried.
@protocol KTCoreTextColorConvertible
- (CGColorRef)CGColor;
@end

static CGColorRef colorFromValue(CFTypeRef value)
{
    if (value == NULL)
        return NULL;
    if (CFGetTypeID(value) == CGColorGetTypeID())
        return (CGColorRef)value;
    if ([(id)value respondsToSelector:@selector(CGColor)])
        return [(id<KTCoreTextColorConvertible>)value CGColor];
    return NULL;
}

static CGColorRef runForegroundColor(CFDictionaryRef attributes)
{
    CGColorRef color = colorFromValue(CFDictionaryGetValue(attributes, kCTForegroundColorAttributeName));
    return color != NULL ? color : colorFromValue(CFDictionaryGetValue(attributes, CFSTR("NSColor")));
}

// The colour the run's glyphs and lines are drawn in, or NULL for the context's fill colour: the run's colour, unless
// kCTForegroundColorFromContextAttributeName is true.
static CGColorRef runDrawColor(CFDictionaryRef attributes)
{
    CGColorRef color = runForegroundColor(attributes);
    CFTypeRef fromContext = CFDictionaryGetValue(attributes, kCTForegroundColorFromContextAttributeName);
    BOOL contextColor = fromContext != NULL && CFGetTypeID(fromContext) == CFBooleanGetTypeID() &&
                        CFBooleanGetValue((CFBooleanRef)fromContext);
    return contextColor ? NULL : color;
}

void CTRunDraw(CTRunRef run, CGContextRef context, CFRange range)
{
    if (run == NULL || context == NULL)
        return;
    range = normalizedRange(run, range);
    if (range.length == 0)
        return;
    CFDictionaryRef attributes = CTRunGetAttributes(run);
    CTFontRef font = (CTFontRef)CFDictionaryGetValue(attributes, kCTFontAttributeName);
    if (font == NULL)
        return;

    // The glyph positions are in text space and CTFontDrawGlyphs places them
    // through the context's text matrix, which already carries the text
    // position the run is drawn at.
    CGPoint *positions = malloc((size_t)range.length * sizeof(CGPoint));
    if (!positions) [NSException raise:NSMallocException format:@"Unable to allocate glyph positions"];
    const CGPoint *stored = CTRunGetPositionsPtr(run) + range.location;
    for (CFIndex index = 0; index < range.length; ++index)
        positions[index] = stored[index];
    // A run colour (see runForegroundColor) colours the run's glyphs, unless
    // kCTForegroundColorFromContextAttributeName asks for the context's fill
    // colour. A run without either keeps drawing in the fill colour, which the
    // existing drawing tests rely on. The graphics state is only saved when the
    // colour changes, so CTFontDrawGlyphs' own font state handling is untouched
    // for uncoloured runs.
    CGColorRef color = runDrawColor(attributes);
    BOOL useRunColor = color != NULL;
    if (useRunColor) {
        CGContextSaveGState(context);
        CGContextSetFillColorWithColor(context, color);
    }
    CTFontDrawGlyphs(font, CTRunGetGlyphsPtr(run) + range.location,
                     positions, (size_t)range.length, context);
    if (useRunColor)
        CGContextRestoreGState(context);
    free(positions);
}

CGSize CTRunGetInitialAdvance(CTRunRef run)
{
    // Darling's layout places the first glyph of a run at the run's start (no
    // glyph is offset from its pen position), so the initial advance is zero.
    return CGSizeZero;
}

// Underline and strikethrough. Public semantics: the style is an NSUnderlineStyle value (CTStringAttributes.h: single 0x01,
// thick 0x02, double 0x09, patterns 0x100 dot, 0x200 dash, 0x300 dash-dot, 0x400 dash-dot-dot); a missing or zero style
// draws nothing. The underline is centred on the baseline plus CTFontGetUnderlinePosition with the font's underline
// thickness T; the strikethrough is centred at half the x-height with the same thickness. The colour is the line's own
// colour, else the run's colour, else the context's fill colour (what CTRunDraw draws the glyphs in).
//
// QUIRK: the shapes below are not documented. They were measured on macOS 26.7.3 by drawing runs of Helvetica at 20, 40
// and 80 points into a bitmap and reading the pixels (black-box observation, evidence tier 2):
//  - thick: height 2T; an underline keeps the top edge of the single line and grows downward, a strikethrough stays
//    centred;
//  - double: an underline is two lines of 0.75T with a gap of 0.75T, the first sharing the top edge of the single line; a
//    strikethrough is two lines of T with a gap of T, centred on the single line's centre;
//  - patterns use a unit U = round(T) (at least 1): dot 3U on, 3U off; dash 10U on, 5U off; dash-dot a dash, 3U off, a dot
//    and 3U off; dash-dot-dot a dash, 3U off, two dots each followed by 3U off. Each period starts with its first "on"
//    part at user-space x = 0 (a multiple of the period), not at the start of the line, so the same pattern shows through
//    wherever a run starts; the line only shows the part of the pattern inside its extent;
//  - by-word underlining (NSUnderlineByWord) draws the whole range.
// Test: tests/coretext-run-draw-decorations.m
enum { KTDecorationStyleMask = 0x0F, KTDecorationPatternMask = 0x700, KTDecorationDouble = 0x09, KTDecorationThick = 0x02 };

// Fills the part of a line [x0, x1) x [bottom, bottom + height) that the pattern shows; the pattern repeats from x = 0 in
// user space, `userOffset` being the user-space x of text x = 0.
static void fillPattern(CGContextRef context, CGFloat x0, CGFloat x1, CGFloat bottom, CGFloat height,
                        const CGFloat *segments, size_t segmentCount, CGFloat userOffset)
{
    if (segmentCount == 0) {
        CGContextFillRect(context, CGRectMake(x0, bottom, x1 - x0, height));
        return;
    }
    CGFloat period = 0;
    for (size_t i = 0; i < segmentCount; i++)
        period += segments[i];
    CGFloat start = floor((x0 + userOffset) / period) * period - userOffset;
    for (CGFloat periodStart = start; periodStart < x1; periodStart += period) {
        CGFloat x = periodStart;
        for (size_t i = 0; i < segmentCount && x < x1; i++) {
            if (i % 2 == 0) {
                CGFloat from = MAX(x, x0), to = MIN(x + segments[i], x1);
                if (to > from)
                    CGContextFillRect(context, CGRectMake(from, bottom, to - from, height));
            }
            x += segments[i];
        }
    }
}

// top: the top edge of the single line; centre: the single line's centre. Underlines pass isUnderline.
static void drawDecoration(CGContextRef context, CFDictionaryRef attributes, CFStringRef styleKey, CFStringRef colorKey,
                           CFStringRef fallbackColorKey, CGColorRef defaultColor, CGFloat x0, CGFloat x1, CGFloat centre,
                           CGFloat thickness, BOOL isUnderline, CGFloat userOffset)
{
    CFTypeRef value = CFDictionaryGetValue(attributes, styleKey);
    if (value == NULL || ![(id)value respondsToSelector:@selector(longValue)])
        return;
    long style = [(id)value longValue];
    if ((style & KTDecorationStyleMask) == 0 || thickness <= 0 || x1 <= x0)
        return;
    BOOL isDouble = (style & KTDecorationStyleMask) == KTDecorationDouble;
    BOOL isThick = (style & KTDecorationStyleMask) == KTDecorationThick;
    CGColorRef color = colorFromValue(CFDictionaryGetValue(attributes, colorKey));
    if (color == NULL && fallbackColorKey != NULL)
        color = colorFromValue(CFDictionaryGetValue(attributes, fallbackColorKey));
    if (color == NULL)
        color = defaultColor;
    CGFloat unit = MAX(1.0, floor(thickness + 0.5));
    CGFloat segments[6];
    size_t segmentCount = 0;
    switch (style & KTDecorationPatternMask) {
    case 0x100: segments[0] = 3 * unit; segments[1] = 3 * unit; segmentCount = 2; break;
    case 0x200: segments[0] = 10 * unit; segments[1] = 5 * unit; segmentCount = 2; break;
    case 0x300:
        segments[0] = 10 * unit; segments[1] = 3 * unit; segments[2] = 3 * unit; segments[3] = 3 * unit;
        segmentCount = 4; break;
    case 0x400:
        segments[0] = 10 * unit; segments[1] = 3 * unit; segments[2] = 3 * unit; segments[3] = 3 * unit;
        segments[4] = 3 * unit; segments[5] = 3 * unit; segmentCount = 6; break;
    default: break;
    }
    CGFloat top = centre + thickness / 2;
    CGContextSaveGState(context);
    if (color != NULL)
        CGContextSetFillColorWithColor(context, color);
    // Dashes are filled, so every pattern uses the fill colour as the solid line does.
    if (isDouble) {
        CGFloat lineHeight = isUnderline ? 0.75 * thickness : thickness;
        CGFloat firstTop = isUnderline ? top : centre + lineHeight / 2 + lineHeight;
        fillPattern(context, x0, x1, firstTop - lineHeight, lineHeight, segments, segmentCount, userOffset);
        fillPattern(context, x0, x1, firstTop - 3 * lineHeight, lineHeight, segments, segmentCount, userOffset);
    } else if (isThick) {
        CGFloat bottom = isUnderline ? top - 2 * thickness : centre - thickness;
        fillPattern(context, x0, x1, bottom, 2 * thickness, segments, segmentCount, userOffset);
    } else {
        fillPattern(context, x0, x1, centre - thickness / 2, thickness, segments, segmentCount, userOffset);
    }
    CGContextRestoreGState(context);
}

void CTRunDrawDecorations(CTRunRef run, CGContextRef context, CFRange range)
{
    if (run == NULL || context == NULL)
        return;
    range = normalizedRange(run, range);
    if (range.length == 0)
        return;
    CFDictionaryRef attributes = CTRunGetAttributes(run);
    CTFontRef font = (CTFontRef)CFDictionaryGetValue(attributes, kCTFontAttributeName);
    if (font == NULL)
        return;
    const CGPoint *positions = CTRunGetPositionsPtr(run) + range.location;
    const CGSize *advances = CTRunGetAdvancesPtr(run) + range.location;
    CGFloat x0 = positions[0].x;
    CGFloat x1 = positions[range.length - 1].x + advances[range.length - 1].width;
    CGFloat baseline = positions[0].y;
    CGFloat thickness = CTFontGetUnderlineThickness(font);
    CGColorRef color = runDrawColor(attributes);

    // Glyph positions are text space, as for CTRunDraw: the lines go through the text matrix too.
    CGContextSaveGState(context);
    CGAffineTransform textMatrix = CGContextGetTextMatrix(context);
    CGContextConcatCTM(context, textMatrix);
    drawDecoration(context, attributes, kCTUnderlineStyleAttributeName, kCTUnderlineColorAttributeName, CFSTR("NSUnderlineColor"),
                   color, x0, x1, baseline + CTFontGetUnderlinePosition(font), thickness, YES, textMatrix.tx);
    drawDecoration(context, attributes, CFSTR("NSStrikethrough"), CFSTR("NSStrikethroughColor"), NULL,
                   color, x0, x1, baseline + CTFontGetXHeight(font) / 2, thickness, NO, textMatrix.tx);
    CGContextRestoreGState(context);
}
