#import "KTLine.h"

CFTypeID CTLineGetTypeID(void) {
    return 0;
}

CTLineRef CTLineCreateWithAttributedString(CFAttributedStringRef attrString) {
    return (CTLineRef) [[KTLine alloc]
            initWithAttributedString: (NSAttributedString *) attrString
                               range: CFRangeMake(0, 0)
                              offset: 0];
}

CTLineRef CTLineCreateTruncatedLine(CTLineRef line, double width,
                                    CTLineTruncationType truncationType,
                                    CTLineRef truncationToken)
{
    KTLine *self = (KTLine *) line, *token = (KTLine *) truncationToken;
    double available = width - (token != nil ? token->_width : 0);

    if (self->_width <= width)
        return (CTLineRef) [self retain];
    if (available < 0)
        return NULL;

    NSAttributedString *source = [self->_string
            attributedSubstringFromRange: NSMakeRange(self->_range.location,
                                                      self->_range.length)];
    KTLine *whole = [[[KTLine alloc] initWithAttributedString: source
                                                        range: CFRangeMake(0, 0)
                                                       offset: 0] autorelease];
    CGFloat head = truncationType == kCTLineTruncationEnd
                           ? available
                           : truncationType == kCTLineTruncationMiddle
                                     ? available / 2
                                     : 0;
    CGFloat tail = available - head;
    NSUInteger from = 0, to = [source length];

    while (from < to && [whole offsetForStringIndex: from + 1] <= head)
        from++;
    while (to > from &&
           whole->_width - [whole offsetForStringIndex: to - 1] <= tail)
        to--;

    NSMutableAttributedString *result = [[source mutableCopy] autorelease];
    if (token != nil)
        [result replaceCharactersInRange: NSMakeRange(from, to - from)
                    withAttributedString: token->_string];
    else
        [result deleteCharactersInRange: NSMakeRange(from, to - from)];
    return CTLineCreateWithAttributedString((CFAttributedStringRef) result);
}

CTLineRef CTLineCreateJustifiedLine(CTLineRef line, CGFloat justificationFactor,
                                    double justificationWidth)
{
    return (CTLineRef) [(KTLine *) line retain];
}

CFIndex CTLineGetGlyphCount(CTLineRef line) {
    return ((KTLine *) line)->_range.length;
}

CFArrayRef CTLineGetGlyphRuns(CTLineRef line) {
    return (CFArrayRef) ((KTLine *) line)->_runs;
}

CFRange CTLineGetStringRange(CTLineRef line) {
    return ((KTLine *) line)->_range;
}

double CTLineGetPenOffsetForFlush(CTLineRef line, CGFloat flushFactor,
                                  double flushWidth)
{
    KTLine *self = (KTLine *) line;
    double space = flushWidth - (self->_width - [self trailingWhitespaceWidth]);
    return MAX(space, 0) * MIN(MAX(flushFactor, 0), 1);
}

void CTLineDraw(CTLineRef line, CGContextRef context) {
    [(KTLine *) line drawInContext: context];
}

double CTLineGetTypographicBounds(CTLineRef line, CGFloat *ascent,
                                  CGFloat *descent, CGFloat *leading)
{
    KTLine *self = (KTLine *) line;

    if (ascent != NULL)
        *ascent = self != nil ? self->_ascent : 0;
    if (descent != NULL)
        *descent = self != nil ? self->_descent : 0;
    if (leading != NULL)
        *leading = self != nil ? self->_leading : 0;
    return self != nil ? self->_width : 0;
}

CGRect CTLineGetBoundsWithOptions(CTLineRef line, CTLineBoundsOptions options) {
    KTLine *self = (KTLine *) line;
    CGFloat leading = (options & kCTLineBoundsExcludeTypographicLeading)
                              ? 0
                              : self->_leading;
    return CGRectMake(0, -(self->_descent + leading), self->_width,
                      self->_ascent + self->_descent + leading);
}

double CTLineGetTrailingWhitespaceWidth(CTLineRef line) {
    return [(KTLine *) line trailingWhitespaceWidth];
}

CGRect CTLineGetImageBounds(CTLineRef line, CGContextRef context) {
    KTLine *self = (KTLine *) line;
    CGPoint origin = context != NULL ? CGContextGetTextPosition(context)
                                     : CGPointZero;
    return CGRectMake(origin.x, origin.y - self->_descent, self->_width,
                      self->_ascent + self->_descent);
}

CFIndex CTLineGetStringIndexForPosition(CTLineRef line, CGPoint position) {
    return [(KTLine *) line stringIndexForOffset: position.x];
}

CGFloat CTLineGetOffsetForStringIndex(CTLineRef line, CFIndex charIndex,
                                      CGFloat *secondaryOffset)
{
    CGFloat offset = [(KTLine *) line offsetForStringIndex: charIndex];
    if (secondaryOffset != NULL)
        *secondaryOffset = offset;
    return offset;
}

CTTypesetterRef CTTypesetterCreateWithAttributedString(
        CFAttributedStringRef string)
{
    return (CTTypesetterRef) [[KTTypesetter alloc]
            initWithAttributedString: (NSAttributedString *) string];
}

CTLineRef CTTypesetterCreateLineWithOffset(CTTypesetterRef typesetter,
                                           CFRange stringRange, double offset)
{
    return (CTLineRef) [[KTLine alloc]
            initWithAttributedString: ((KTTypesetter *) typesetter)->_line
                                              ->_string
                               range: stringRange
                              offset: offset];
}

CTLineRef CTTypesetterCreateLine(CTTypesetterRef typesetter,
                                 CFRange stringRange)
{
    return CTTypesetterCreateLineWithOffset(typesetter, stringRange, 0);
}

CFIndex CTTypesetterSuggestLineBreakWithOffset(CTTypesetterRef typesetter,
                                               CFIndex startIndex, double width,
                                               double offset)
{
    return [(KTTypesetter *) typesetter lineBreakFromIndex: startIndex
                                                     width: width
                                              breakingWord: NO];
}

CFIndex CTTypesetterSuggestLineBreak(CTTypesetterRef typesetter,
                                     CFIndex startIndex, double width)
{
    return CTTypesetterSuggestLineBreakWithOffset(typesetter, startIndex, width,
                                                  0);
}

CFIndex CTTypesetterSuggestClusterBreakWithOffset(CTTypesetterRef typesetter,
                                                  CFIndex startIndex,
                                                  double width, double offset)
{
    return [(KTTypesetter *) typesetter lineBreakFromIndex: startIndex
                                                     width: width
                                              breakingWord: YES];
}

CFIndex CTTypesetterSuggestClusterBreak(CTTypesetterRef typesetter,
                                        CFIndex startIndex, double width)
{
    return CTTypesetterSuggestClusterBreakWithOffset(typesetter, startIndex,
                                                     width, 0);
}
