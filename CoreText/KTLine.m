#import "KTLine.h"

@interface NSObject (KTFontOwner)
- (CTFontRef) _platformCTFont;
- (CGColorRef) CGColor;
- (CGFloat) defaultTabInterval;
- (NSArray *) tabStops;
- (CGFloat) location;
- (const CTRunDelegateCallbacks *) _runDelegateCallbacks;
- (void *) _runDelegateRefCon;
@end

KTFont *KTFontFromFont(id font) {
    if (font == nil || [font isKindOfClass: [KTFont class]])
        return font;
    if ([font respondsToSelector: @selector(_platformCTFont)])
        return (KTFont *) [font _platformCTFont];
    return font;
}

@implementation KTFont (Drawing)

- (CGFontRef) _graphicsFont {
    return _font;
}

@end

// AppKit's attribute names differ from those of CoreText.
static id attribute(NSDictionary *attributes, NSString *name, NSString *other) {
    id value = [attributes objectForKey: name];
    return value != nil ? value : [attributes objectForKey: other];
}

static CGFloat nextTabStop(NSDictionary *attributes, CGFloat position) {
    id style = attribute(attributes, @"NSParagraphStyle",
                         @"NSParagraphStyleAttributeName");
    CGFloat interval = 28;

    if ([style respondsToSelector: @selector(tabStops)])
        for (id stop in [style tabStops])
            if ([stop respondsToSelector: @selector(location)] &&
                [stop location] > position + 0.01)
                return [stop location];
    if ([style respondsToSelector: @selector(defaultTabInterval)] &&
        [style defaultTabInterval] > 0)
        interval = [style defaultTabInterval];
    return (floor((position + 0.01) / interval) + 1) * interval;
}

@implementation KTRun

- (void) dealloc {
    [_attributes release];
    [_font release];
    free(_glyphs);
    free(_advances);
    free(_positions);
    free(_indices);
    [super dealloc];
}

- (void) drawRange: (CFRange) range inContext: (CGContextRef) context {
    CGPoint origin = CGContextGetTextPosition(context);
    id color = attribute(_attributes, @"CTForegroundColor", @"NSColor");
    CFIndex i, end;

    if (range.length == 0)
        range.length = _range.length - range.location;
    end = MIN(range.location + range.length, _range.length);
    if (_font == nil)
        return;
    if (color == nil)
        color = [_attributes objectForKey: @"NSForegroundColorAttributeName"];

    CGContextSaveGState(context);
    if ([color respondsToSelector: @selector(CGColor)])
        CGContextSetFillColorWithColor(context, [color CGColor]);
    else if (color != nil)
        CGContextSetFillColorWithColor(context, (CGColorRef) color);
    CGContextSetFont(context, [_font _graphicsFont]);
    CGContextSetFontSize(context, [_font pointSize]);

    // Glyph 0 stands for what has no glyph, like a tab or a line end.
    for (i = range.location; i < end;) {
        CFIndex first = i;
        while (i < end && _glyphs[i] != 0)
            i++;
        if (i > first) {
            CGContextSetTextPosition(context, origin.x + _positions[first].x,
                                     origin.y + _positions[first].y);
            CGContextShowGlyphsWithAdvances(context, _glyphs + first,
                                            _advances + first, i - first);
        }
        while (i < end && _glyphs[i] == 0)
            i++;
    }
    CGContextRestoreGState(context);
    CGContextSetTextPosition(context, origin.x, origin.y);
}

@end

@implementation KTLine

- (KTRun *) _makeRunWithRange: (NSRange) range
                   attributes: (NSDictionary *) attributes
                       offset: (CGFloat) offset
{
    KTRun *run = [[[KTRun alloc] init] autorelease];
    NSUInteger i, length = range.length;
    unichar *characters = malloc(length * sizeof(unichar));
    id delegate = [attributes objectForKey: @"CTRunDelegate"];
    const CTRunDelegateCallbacks *callbacks = NULL;
    id kern = attribute(attributes, @"CTKernAttributeName", @"NSKern");

    run->_attributes = [attributes copy];
    run->_font = [KTFontFromFont(attribute(attributes, @"NSFont",
                                           @"NSFontAttributeName")) retain];
    if (run->_font == nil) {
        static KTFont *standard = nil;
        if (standard == nil)
            standard = (KTFont *) CTFontCreateUIFontForLanguage(
                    kCTFontUserFontType, 12, NULL);
        run->_font = [standard retain];
    }
    run->_range = CFRangeMake(range.location, length);
    run->_glyphs = calloc(length, sizeof(CGGlyph));
    run->_advances = calloc(length, sizeof(CGSize));
    run->_positions = calloc(length, sizeof(CGPoint));
    run->_indices = calloc(length, sizeof(CFIndex));
    run->_ascent = [run->_font ascender];
    run->_descent = [run->_font descender];
    run->_leading = [run->_font leading];
    if ([delegate respondsToSelector: @selector(_runDelegateCallbacks)])
        callbacks = [delegate _runDelegateCallbacks];

    [[_string string] getCharacters: characters range: range];
    [run->_font getGlyphs: run->_glyphs
            forCharacters: characters
                   length: length];
    [run->_font getAdvancements: run->_advances
                      forGlyphs: run->_glyphs
                          count: length];

    for (i = 0; i < length; i++) {
        unichar c = characters[i];

        if (c < ' ' || (c >= 0x7F && c < 0xA0) || c == 0x200B || c == 0x2028 ||
            c == 0x2029 || c == 0xFFFC || (c >= 0xDC00 && c < 0xE000)) {
            run->_glyphs[i] = 0;
            run->_advances[i] = CGSizeZero;
        }
        if (c == '\t')
            run->_advances[i].width =
                    nextTabStop(attributes, offset + run->_width) -
                    (offset + run->_width);
        else if (callbacks != NULL) {
            void *refCon = [delegate _runDelegateRefCon];
            run->_glyphs[i] = 0;
            run->_advances[i] = CGSizeZero;
            if (i == 0 && callbacks->getWidth != NULL)
                run->_advances[i].width = callbacks->getWidth(refCon);
            if (callbacks->getAscent != NULL)
                run->_ascent = callbacks->getAscent(refCon);
            if (callbacks->getDescent != NULL)
                run->_descent = callbacks->getDescent(refCon);
        } else if (kern != nil && run->_glyphs[i] != 0)
            run->_advances[i].width += [kern doubleValue];
        run->_advances[i].height = 0;
        run->_positions[i] = CGPointMake(offset + run->_width, 0);
        run->_indices[i] = range.location + i;
        run->_width += run->_advances[i].width;
    }
    free(characters);
    return run;
}

- (id) initWithAttributedString: (NSAttributedString *) string
                          range: (CFRange) range
                         offset: (CGFloat) offset
{
    NSUInteger location, end;

    _string = [string copy];
    _runs = [[NSMutableArray alloc] init];
    end = [_string length];
    if (range.location > (CFIndex) end)
        range.location = end;
    if (range.length == 0 || range.location + range.length > (CFIndex) end)
        range.length = end - range.location;
    _range = range;
    end = range.location + range.length;

    for (location = range.location; location < end;) {
        NSRange effective;
        NSDictionary *attributes =
                [_string attributesAtIndex: location
                     longestEffectiveRange: &effective
                                   inRange: NSMakeRange(location,
                                                        end - location)];
        effective = NSIntersectionRange(effective,
                                        NSMakeRange(location, end - location));
        if (effective.length == 0)
            break;
        KTRun *run = [self _makeRunWithRange: effective
                                  attributes: attributes
                                      offset: offset + _width];
        [_runs addObject: run];
        _width += run->_width;
        _ascent = MAX(_ascent, run->_ascent);
        _descent = MAX(_descent, run->_descent);
        _leading = MAX(_leading, run->_leading);
        location = NSMaxRange(effective);
    }
    // Positions are from the start of this line.
    if (offset != 0)
        for (KTRun *run in _runs)
            for (CFIndex i = 0; i < run->_range.length; i++)
                run->_positions[i].x -= offset;
    return self;
}

- (void) dealloc {
    [_string release];
    [_runs release];
    [super dealloc];
}

- (void) drawInContext: (CGContextRef) context {
    for (KTRun *run in _runs)
        [run drawRange: CFRangeMake(0, 0) inContext: context];
}

- (CGFloat) offsetForStringIndex: (CFIndex) index {
    for (KTRun *run in _runs)
        if (index < run->_range.location + run->_range.length)
            return index < run->_range.location
                           ? 0
                           : run->_positions[index - run->_range.location].x;
    return _width;
}

- (CFIndex) stringIndexForOffset: (CGFloat) offset {
    for (KTRun *run in _runs)
        for (CFIndex i = 0; i < run->_range.length; i++)
            if (offset < run->_positions[i].x + run->_advances[i].width / 2)
                return run->_indices[i];
    return _range.location + _range.length;
}

- (CGFloat) trailingWhitespaceWidth {
    NSCharacterSet *spaces = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSString *string = [_string string];
    CFIndex index = _range.location + _range.length;

    while (index > _range.location &&
           [spaces characterIsMember: [string characterAtIndex: index - 1]])
        index--;
    return _width - [self offsetForStringIndex: index];
}

@end

@implementation KTTypesetter

- (id) initWithAttributedString: (NSAttributedString *) string {
    _line = [[KTLine alloc] initWithAttributedString: string
                                               range: CFRangeMake(0, 0)
                                              offset: 0];
    return self;
}

- (void) dealloc {
    [_line release];
    [super dealloc];
}

// How many characters fit in the width: at least one, and whole words unless
// the first word is too long by itself.
- (CFIndex) lineBreakFromIndex: (CFIndex) start
                         width: (double) width
                  breakingWord: (BOOL) breakWord
{
    NSString *string = [_line->_string string];
    CFIndex index, length = [string length], afterSpace = start;
    CGFloat origin = [_line offsetForStringIndex: start];

    for (index = start; index < length; index++) {
        unichar c = [string characterAtIndex: index];
        if (c == '\n' || c == 0x2028 || c == 0x2029)
            return index + 1 - start;
        if (c == '\r') {
            BOOL pair = index + 1 < length &&
                        [string characterAtIndex: index + 1] == '\n';
            return index + (pair ? 2 : 1) - start;
        }
        BOOL space = c == ' ' || c == '\t';
        CGFloat right = [_line offsetForStringIndex: index + 1] - origin;
        // Spaces may hang over the edge.
        if (right > width && !space) {
            if (!breakWord && afterSpace > start)
                return afterSpace - start;
            return MAX(index - start, 1);
        }
        if (space)
            afterSpace = index + 1;
    }
    return length - start;
}

@end
