#import "KTLine.h"

static CFRange wholeRange(KTRun *run, CFRange range) {
    if (range.length == 0)
        range.length = run->_range.length - range.location;
    return range;
}

CFTypeID CTRunGetTypeID(void) {
    return 0;
}

CFIndex CTRunGetGlyphCount(CTRunRef run) {
    return ((KTRun *) run)->_range.length;
}

CFDictionaryRef CTRunGetAttributes(CTRunRef run) {
    return (CFDictionaryRef) ((KTRun *) run)->_attributes;
}

CTRunStatus CTRunGetStatus(CTRunRef run) {
    return kCTRunStatusNoStatus;
}

const CGGlyph *CTRunGetGlyphsPtr(CTRunRef run) {
    return ((KTRun *) run)->_glyphs;
}

void CTRunGetGlyphs(CTRunRef run, CFRange range, CGGlyph *buffer) {
    range = wholeRange((KTRun *) run, range);
    memcpy(buffer, ((KTRun *) run)->_glyphs + range.location,
           range.length * sizeof(*buffer));
}

const CGPoint *CTRunGetPositionsPtr(CTRunRef run) {
    return ((KTRun *) run)->_positions;
}

void CTRunGetPositions(CTRunRef run, CFRange range, CGPoint *buffer) {
    range = wholeRange((KTRun *) run, range);
    memcpy(buffer, ((KTRun *) run)->_positions + range.location,
           range.length * sizeof(*buffer));
}

const CGSize *CTRunGetAdvancesPtr(CTRunRef run) {
    return ((KTRun *) run)->_advances;
}

void CTRunGetAdvances(CTRunRef run, CFRange range, CGSize *buffer) {
    range = wholeRange((KTRun *) run, range);
    memcpy(buffer, ((KTRun *) run)->_advances + range.location,
           range.length * sizeof(*buffer));
}

const CFIndex *CTRunGetStringIndicesPtr(CTRunRef run) {
    return ((KTRun *) run)->_indices;
}

void CTRunGetStringIndices(CTRunRef run, CFRange range, CFIndex *buffer) {
    range = wholeRange((KTRun *) run, range);
    memcpy(buffer, ((KTRun *) run)->_indices + range.location,
           range.length * sizeof(*buffer));
}

CFRange CTRunGetStringRange(CTRunRef run) {
    return ((KTRun *) run)->_range;
}

double CTRunGetTypographicBounds(CTRunRef run, CFRange range, CGFloat *ascent,
                                 CGFloat *descent, CGFloat *leading)
{
    KTRun *self = (KTRun *) run;
    double width = 0;

    range = wholeRange(self, range);
    for (CFIndex i = 0; i < range.length; i++)
        width += self->_advances[range.location + i].width;
    if (ascent != NULL)
        *ascent = self->_ascent;
    if (descent != NULL)
        *descent = self->_descent;
    if (leading != NULL)
        *leading = self->_leading;
    return width;
}

CGRect CTRunGetImageBounds(CTRunRef run, CGContextRef context, CFRange range) {
    KTRun *self = (KTRun *) run;
    CGPoint origin = context != NULL ? CGContextGetTextPosition(context)
                                     : CGPointZero;
    double width = CTRunGetTypographicBounds(run, range, NULL, NULL, NULL);
    CGFloat x = range.location < self->_range.length
                        ? self->_positions[range.location].x
                        : 0;
    return CGRectMake(origin.x + x, origin.y - self->_descent, width,
                      self->_ascent + self->_descent);
}

CGAffineTransform CTRunGetTextMatrix(CTRunRef run) {
    return CGAffineTransformIdentity;
}

void CTRunGetBaseAdvancesAndOrigins(CTRunRef run, CFRange range,
                                    CGSize *advancesBuffer,
                                    CGPoint *originsBuffer)
{
    if (advancesBuffer != NULL)
        CTRunGetAdvances(run, range, advancesBuffer);
    if (originsBuffer != NULL)
        memset(originsBuffer, 0,
               wholeRange((KTRun *) run, range).length *
                       sizeof(*originsBuffer));
}

void CTRunDraw(CTRunRef run, CGContextRef context, CFRange range) {
    [(KTRun *) run drawRange: range inContext: context];
}
