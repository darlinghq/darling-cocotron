#import <CoreText/CTRun.h>
#import <Foundation/NSException.h>
#import "KTCoreTextInternal.h"
#include <string.h>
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
    return kCTRunStatusNoStatus;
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

CGRect CTRunGetImageBounds(CTRunRef run, CGContextRef context, CFRange range)
{
    CGFloat ascent = 0;
    CGFloat descent = 0;
    CGFloat leading = 0;
    CGFloat width = CTRunGetTypographicBounds(run, range, &ascent, &descent,
                                               &leading);
    return CGRectMake(0, -descent, width, ascent + descent + leading);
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
    CGColorRef color = runForegroundColor(attributes);
    CFTypeRef fromContext = CFDictionaryGetValue(attributes, kCTForegroundColorFromContextAttributeName);
    BOOL useRunColor = color != NULL &&
                       !(fromContext != NULL && CFGetTypeID(fromContext) == CFBooleanGetTypeID() &&
                         CFBooleanGetValue((CFBooleanRef)fromContext));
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
