#import <AppKit/NSGraphics.h>
#import <CoreText/CTTypesetter.h>
#import <Foundation/Foundation.h>

// The private typesetter that Xcode's source editor lays out its lines with.

@interface NSTextLineFragment : NSObject {
    CTLineRef _line;
    NSAttributedString *_attributedString;
    NSRange _characterRange;
    CGFloat _ascent, _descent, _leading, _width;
}
- (id) initWithAttributedString: (NSAttributedString *) string
                          range: (NSRange) range;
- (NSAttributedString *) attributedString;
- (NSRange) characterRange;
- (CGRect) typographicBounds;
- (CGPoint) glyphOrigin;
- (CGPoint) locationForCharacterAtIndex: (NSInteger) index;
- (NSInteger) characterIndexForPoint: (CGPoint) point;
- (void) drawAtPoint: (CGPoint) point context: (CGContextRef) context;
@end

@implementation NSTextLineFragment

- (id) initWithAttributedString: (NSAttributedString *) string
                          range: (NSRange) range
{
    if ((self = [super init]) == nil)
        return nil;
    _attributedString = [string copy];
    _characterRange = range;
    if (range.length > 0) {
        CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString(
                (CFAttributedStringRef) _attributedString);
        _line = CTTypesetterCreateLineWithOffset(
                typesetter, CFRangeMake(range.location, range.length), 0);
        CFRelease(typesetter);
        _width = CTLineGetTypographicBounds(_line, &_ascent, &_descent,
                                            &_leading);
    }
    return self;
}

- (void) dealloc {
    if (_line != NULL)
        CFRelease(_line);
    [_attributedString release];
    [super dealloc];
}

- (NSAttributedString *) attributedString {
    return _attributedString;
}

- (NSRange) characterRange {
    return _characterRange;
}

- (CGRect) typographicBounds {
    return CGRectMake(0, 0, _width, _ascent + _descent + _leading);
}

// Where the baseline starts, from the top left of the fragment.
- (CGPoint) glyphOrigin {
    return CGPointMake(0, _ascent);
}

- (CGPoint) locationForCharacterAtIndex: (NSInteger) index {
    CGFloat x = _line != NULL
                        ? CTLineGetOffsetForStringIndex(_line, index, NULL)
                        : 0;
    return CGPointMake(x, _ascent);
}

- (NSInteger) characterIndexForPoint: (CGPoint) point
        fractionOfDistanceThroughGlyph: (CGFloat *) fraction
{
    if (fraction != NULL)
        *fraction = 0;
    if (_line == NULL)
        return _characterRange.location;
    return CTLineGetStringIndexForPosition(_line, point);
}

- (NSInteger) characterIndexForPoint: (CGPoint) point {
    return [self characterIndexForPoint: point
            fractionOfDistanceThroughGlyph: NULL];
}

// The point is where the baseline starts, with y going up.
- (void) drawAtPoint: (CGPoint) point context: (CGContextRef) context {
    if (_line == NULL)
        return;
    CGContextSaveGState(context);
    CGContextSetTextMatrix(context, CGAffineTransformIdentity);
    CGContextSetTextPosition(context, point.x, point.y);
    CTLineDraw(_line, context);
    CGContextRestoreGState(context);
}

@end

@interface NSCoreTypesetter : NSObject {
    NSAttributedString *_attributedString;
    NSRange _characterRange;
    CGSize _textContainerSize;
    void (^_laidOutLineFragment)(NSTextLineFragment *fragment, BOOL last);
}
@property(copy) NSAttributedString *attributedString;
@property NSRange characterRange;
@property CGSize textContainerSize; // 0 is no limit
@property(copy) void (^laidOutLineFragment)(NSTextLineFragment *, BOOL);
- (void) layout;
@end

@implementation NSCoreTypesetter

@synthesize attributedString = _attributedString;
@synthesize characterRange = _characterRange;
@synthesize textContainerSize = _textContainerSize;
@synthesize laidOutLineFragment = _laidOutLineFragment;

- (void) setAttributedString: (NSAttributedString *) string {
    string = [string copy];
    [_attributedString release];
    _attributedString = string;
    _characterRange = NSMakeRange(0, [string length]);
}

- (void) dealloc {
    [_attributedString release];
    [_laidOutLineFragment release];
    [super dealloc];
}

- (void) _laidOutRange: (NSRange) range last: (BOOL) last {
    NSTextLineFragment *fragment = [[NSTextLineFragment alloc]
            initWithAttributedString: _attributedString
                               range: range];
    if (_laidOutLineFragment != nil)
        _laidOutLineFragment(fragment, last);
    [fragment release];
}

- (void) layout {
    NSUInteger length = [_attributedString length];
    NSRange range = NSIntersectionRange(_characterRange,
                                        NSMakeRange(0, length));
    NSUInteger location = range.location, end = NSMaxRange(range);

    if (range.length == 0) {
        [self _laidOutRange: NSMakeRange(MIN(_characterRange.location, length),
                                         0)
                       last: YES];
        return;
    }
    CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString(
            (CFAttributedStringRef) _attributedString);
    while (location < end) {
        NSUInteger count = end - location;
        if (_textContainerSize.width > 0) {
            CFIndex fits = CTTypesetterSuggestLineBreakWithOffset(
                    typesetter, location, _textContainerSize.width, 0);
            count = MIN(count, (NSUInteger) MAX(fits, 1));
        }
        [self _laidOutRange: NSMakeRange(location, count)
                       last: location + count >= end];
        location += count;
    }
    CFRelease(typesetter);
}

@end
