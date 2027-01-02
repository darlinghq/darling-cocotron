/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <AppKit/NSBezierPath.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSRaise.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/NSAffineTransform.h>
#import "NSGraphics-Private.h"

@implementation NSBezierPath

+ (BOOL) supportsSecureCoding {
    return YES;
}

static CGFloat _defaultLineWidth = 1.0;
static CGFloat _defaultMiterLimit = 10.0;
static CGFloat _defaultFlatness = 0.6;
static NSWindingRule _defaultWindingRule = NSNonZeroWindingRule;
static NSLineCapStyle _defaultLineCapStyle = NSButtLineCapStyle;
static NSLineJoinStyle _defaultLineJoinStyle = NSMiterLineJoinStyle;

// How often a curve is cut in half at most, or a huge one is cut almost without end, and one with a point that is not
// finite for ever. macOS 26.7.3 stops at the same number of pieces (black box, -bezierPathByFlatteningPath).
// Test: tests/appkit-path-huge-curves.m
#define MAX_CURVE_CUTS 17

static BOOL curveIsFlat(CGFloat desiredFlatness, CGPoint start, CGPoint cp1,
                        CGPoint cp2, CGPoint end)
{
    // Roughly compute the furthest distance of the curved path from the line
    // connecting start to end
    double ux = 3.0 * cp1.x - 2.0 * start.x - end.x;
    ux *= ux;
    double uy = 3.0 * cp1.y - 2.0 * start.y - end.y;
    uy *= uy;
    double vx = 3.0 * cp2.x - 2.0 * end.x - start.x;
    vx *= vx;
    double vy = 3.0 * cp2.y - 2.0 * end.y - start.y;
    vy *= vy;
    if (ux < vx)
        ux = vx;
    if (uy < vy)
        uy = vy;
    return (ux + uy <= desiredFlatness);
}

static void appendClose(NSBezierPath *self);
static int numberOfPointsForOperator(int op);

// The two control points that give the same curve as the one of a quadratic curve
static void cubicControls(CGPoint start, CGPoint control, CGPoint end, CGPoint cubic[2]) {
    cubic[0] = CGPointMake((start.x + 2 * control.x) / 3, (start.y + 2 * control.y) / 3);
    cubic[1] = CGPointMake((end.x + 2 * control.x) / 3, (end.y + 2 * control.y) / 3);
}

static void CGPathConverter(void *info, const CGPathElement *element) {
    NSBezierPath *bezier = (NSBezierPath *) info;

    switch (element->type) {
    case kCGPathElementMoveToPoint:
        [bezier moveToPoint: element->points[0]];
        break;

    case kCGPathElementAddLineToPoint:
        [bezier lineToPoint: element->points[0]];
        break;

    case kCGPathElementAddQuadCurveToPoint:
        [bezier curveToPoint: element->points[1] controlPoint: element->points[0]];
        break;

    case kCGPathElementAddCurveToPoint:
        [bezier curveToPoint: element->points[2]
                controlPoint1: element->points[0]
                controlPoint2: element->points[1]];
        break;

    case kCGPathElementCloseSubpath:
        // a CGPath's close brings no move with it
        appendClose(bezier);
        break;

    default:
        break;
    }
}

- init {
    _capacityOfElements = 16;
    _numberOfElements = 0;
    _elements = NSZoneMalloc(NULL, _capacityOfElements * sizeof(uint8_t));

    _capacityOfPoints = 16;
    _numberOfPoints = 0;
    _points = NSZoneMalloc(NULL, _capacityOfPoints * sizeof(CGPoint));

    _lineWidth = _defaultLineWidth;
    _miterLimit = _defaultMiterLimit;
    _flatness = _defaultFlatness;
    _windingRule = _defaultWindingRule;
    _lineCapStyle = _defaultLineCapStyle;
    _lineJoinStyle = _defaultLineJoinStyle;
    _dashCount = 0;
    _dashes = NULL;
    _dashPhase = 0;
    _cachesPath = NO;
    _lineWidthIsDefault = YES;
    _miterLimitIsDefault = YES;
    _flatnessIsDefault = YES;
    _windingRuleIsDefault = YES;
    _lineCapStyleIsDefault = YES;
    _lineJoinStyleIsDefault = YES;
    return self;
}

// QUIRK: the keyed archive of a bezier path. "NSSegments" is data holding one 9-byte group per point: the element
// type and the point as two big-endian floats. A curve is three groups, a quadratic curve two, and a close path
// carries the point it returns to. The attributes that differ from the defaults are "NSWindingRule", "NSCapStyle", "NSJoinStyle",
// "NSLineWidth", "NSMiterLimit", "NSFlatness", "NSDashPatterns" (big-endian floats) and "NSDashPhase".
// Not documented. Evidence: archives written by NSKeyedArchiver on macOS 26.7.3 (tier 2).
// Test: tests/appkit-bezier-path-keyed-coding.m
#define SEGMENT_SIZE 9

static void appendFloat(NSMutableData *data, float value) {
    uint32_t bits = NSSwapHostFloatToBig(value).v;
    [data appendBytes: &bits length: sizeof(bits)];
}

static float floatAt(const uint8_t *bytes) {
    NSSwappedFloat bits;
    memcpy(&bits.v, bytes, sizeof(bits.v));
    return NSSwapBigFloatToHost(bits);
}

static void appendSegment(NSMutableData *data, uint8_t type, NSPoint point) {
    [data appendBytes: &type length: 1];
    appendFloat(data, point.x);
    appendFloat(data, point.y);
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"NSBezierPath: only keyed archives are supported"];

    NSMutableData *segments = [NSMutableData data];
    NSPoint points[3], start = NSZeroPoint;
    NSInteger count = [self elementCount];
    for (NSInteger i = 0; i < count; i++) {
        NSBezierPathElement type = [self elementAtIndex: i associatedPoints: points];
        switch (type) {
        case NSMoveToBezierPathElement:
            start = points[0];
            appendSegment(segments, type, points[0]);
            break;
        case NSLineToBezierPathElement:
            appendSegment(segments, type, points[0]);
            break;
        case NSCurveToBezierPathElement:
        case NSBezierPathElementQuadraticCurveTo:
            for (int p = 0; p < numberOfPointsForOperator(type); p++)
                appendSegment(segments, type, points[p]);
            break;
        case NSClosePathBezierPathElement:
            appendSegment(segments, type, start);
            break;
        default:
            break;
        }
    }
    if ([segments length] > 0)
        [coder encodeBytes: [segments bytes] length: [segments length] forKey: @"NSSegments"];

    if ([self windingRule] != NSNonZeroWindingRule)
        [coder encodeInteger: [self windingRule] forKey: @"NSWindingRule"];
    if ([self lineCapStyle] != NSButtLineCapStyle)
        [coder encodeInteger: [self lineCapStyle] forKey: @"NSCapStyle"];
    if ([self lineJoinStyle] != NSMiterLineJoinStyle)
        [coder encodeInteger: [self lineJoinStyle] forKey: @"NSJoinStyle"];
    if ([self lineWidth] != 1.0)
        [coder encodeDouble: [self lineWidth] forKey: @"NSLineWidth"];
    if ([self miterLimit] != 10.0)
        [coder encodeDouble: [self miterLimit] forKey: @"NSMiterLimit"];
    if ([self flatness] != (CGFloat) 0.6)
        [coder encodeDouble: [self flatness] forKey: @"NSFlatness"];
    if (_dashCount > 0) {
        NSMutableData *dashes = [NSMutableData data];
        for (int i = 0; i < _dashCount; i++)
            appendFloat(dashes, _dashes[i]);
        [coder encodeBytes: [dashes bytes] length: [dashes length] forKey: @"NSDashPatterns"];
        [coder encodeDouble: _dashPhase forKey: @"NSDashPhase"];
    }
}

- (id) _initWithKeyedCoder: (NSCoder *) coder {
    self = [self init];
    if (self == nil)
        return nil;

    NSUInteger length = 0;
    const uint8_t *bytes = [coder decodeBytesForKey: @"NSSegments" returnedLength: &length];
    NSPoint curve[2];
    int curvePoints = 0, curveType = 0;
    BOOL valid = length % SEGMENT_SIZE == 0;

    for (NSUInteger at = 0; valid && at < length; at += SEGMENT_SIZE) {
        uint8_t type = bytes[at];
        NSPoint point = NSMakePoint(floatAt(bytes + at + 1), floatAt(bytes + at + 5));

        if (curvePoints > 0 && type != curveType) {
            valid = NO;
        } else if (type == NSBezierPathElementQuadraticCurveTo) {
            curveType = type;
            if (curvePoints < 1)
                curve[curvePoints++] = point;
            else {
                [self curveToPoint: point controlPoint: curve[0]];
                curvePoints = 0;
            }
        } else if (type == NSMoveToBezierPathElement) {
            [self moveToPoint: point];
        } else if (type == NSLineToBezierPathElement) {
            [self lineToPoint: point];
        } else if (type == NSCurveToBezierPathElement) {
            curveType = type;
            if (curvePoints < 2)
                curve[curvePoints++] = point;
            else {
                [self curveToPoint: point controlPoint1: curve[0] controlPoint2: curve[1]];
                curvePoints = 0;
            }
        } else if (type == NSClosePathBezierPathElement) {
            appendClose(self);
        } else {
            valid = NO;
        }
    }

    NSUInteger dashLength = 0;
    const uint8_t *dashBytes = [coder decodeBytesForKey: @"NSDashPatterns" returnedLength: &dashLength];
    CGFloat dashes[16];
    NSUInteger dashCount = dashLength / sizeof(float);
    if (!valid || curvePoints > 0 || dashLength % sizeof(float) != 0 || dashCount > 16) {
        [self release];
        [NSException raise: NSInvalidArgumentException format: @"NSBezierPath: the archive is damaged"];
    }

    if ([coder containsValueForKey: @"NSWindingRule"])
        [self setWindingRule: [coder decodeIntegerForKey: @"NSWindingRule"]];
    if ([coder containsValueForKey: @"NSCapStyle"])
        [self setLineCapStyle: [coder decodeIntegerForKey: @"NSCapStyle"]];
    if ([coder containsValueForKey: @"NSJoinStyle"])
        [self setLineJoinStyle: [coder decodeIntegerForKey: @"NSJoinStyle"]];
    if ([coder containsValueForKey: @"NSLineWidth"])
        [self setLineWidth: [coder decodeDoubleForKey: @"NSLineWidth"]];
    if ([coder containsValueForKey: @"NSMiterLimit"])
        [self setMiterLimit: [coder decodeDoubleForKey: @"NSMiterLimit"]];
    if ([coder containsValueForKey: @"NSFlatness"])
        [self setFlatness: [coder decodeDoubleForKey: @"NSFlatness"]];
    if (dashCount > 0) {
        for (NSUInteger i = 0; i < dashCount; i++)
            dashes[i] = floatAt(dashBytes + i * sizeof(float));
        [self setLineDash: dashes count: dashCount phase: [coder decodeDoubleForKey: @"NSDashPhase"]];
    }
    return self;
}

// QUIRK: NSArchiver (typedstream) form of a bezier path, class version 524: an
// "i" point count, a "cff" group (element type, x, y) per point, then
// "iiifffi": winding rule, line cap, line join, line width, miter limit,
// flatness and dash count, followed, when the count is not 0, by the dash phase
// and then the dash lengths as single floats. A curve is three groups: control
// point 1, control point 2, end point. Not documented.
// A quadratic curve (type 4) is two groups: control point, end point.
// Evidence for that: archives written by NSArchiver and NSKeyedArchiver on
// macOS 26.7.3 for a move, a quadratic curve, a line and a close path (tier 2);
// test: tests/appkit-bezier-path-quadratic.m.
// Evidence: archive written by NSArchiver on macOS 27 for a path with a curve,
// a close, two subpaths and a dash pattern (tier 2, MC13.7 and its fixture
// bezierpath.typedstream); the phase-before-lengths order is confirmed by
// archives written on macOS 26.7.3 (tier 2, MC26.12; phases 0, 1.5 and -1, the
// negative phase is kept).
// Test: test_quirk_typedstream_bezier_path in tests/appkit-typedstream-text.m
- initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding])
        return [self _initWithKeyedCoder: coder];
    if ([coder versionForClassName: @"NSBezierPath"] != 524) {
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"NSBezierPath: only version 524 NSArchiver archives are supported"];
    }
    self = [self init];

    int count = 0, curvePoints = 0, curveType = 0;
    NSPoint curve[2];
    [coder decodeValueOfObjCType: @encode(int) at: &count];
    for (int i = 0; i < count; i++) {
        char type = -1;
        float x = 0, y = 0;
        [coder decodeValuesOfObjCTypes: "cff", &type, &x, &y];
        if (curvePoints > 0 && type != curveType)
            type = -1;
        switch (type) {
        case NSMoveToBezierPathElement:
            [self moveToPoint: NSMakePoint(x, y)];
            break;
        case NSLineToBezierPathElement:
            [self lineToPoint: NSMakePoint(x, y)];
            break;
        case NSBezierPathElementQuadraticCurveTo:
            curveType = type;
            if (curvePoints < 1)
                curve[curvePoints++] = NSMakePoint(x, y);
            else {
                [self curveToPoint: NSMakePoint(x, y) controlPoint: curve[0]];
                curvePoints = 0;
            }
            break;
        case NSCurveToBezierPathElement:
            curveType = type;
            if (curvePoints < 2)
                curve[curvePoints++] = NSMakePoint(x, y);
            else {
                [self curveToPoint: NSMakePoint(x, y)
                     controlPoint1: curve[0]
                     controlPoint2: curve[1]];
                curvePoints = 0;
            }
            break;
        case NSClosePathBezierPathElement:
            appendClose(self);
            break;
        default:
            [self release];
            [NSException raise: NSInvalidArgumentException
                        format: @"NSBezierPath: unsupported archived element type %d", type];
        }
    }
    if (curvePoints > 0) {
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"NSBezierPath: archived curve is missing points"];
    }

    int windingRule = _windingRule, lineCap = _lineCapStyle,
        lineJoin = _lineJoinStyle, dashCount = 0;
    float lineWidth = _lineWidth, miterLimit = _miterLimit, flatness = _flatness;
    [coder decodeValuesOfObjCTypes: "iiifffi", &windingRule, &lineCap, &lineJoin,
                                    &lineWidth, &miterLimit, &flatness, &dashCount];
    CGFloat dashes[16];
    float dashPhase = 0;
    if (dashCount < 0 || dashCount > 16) {
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"NSBezierPath: unsupported archived dash count %d", dashCount];
    }
    if (dashCount > 0) {
        [coder decodeValueOfObjCType: @encode(float) at: &dashPhase];
        for (int i = 0; i < dashCount; i++) {
            float dash = 0;
            [coder decodeValueOfObjCType: @encode(float) at: &dash];
            dashes[i] = dash;
        }
    }
    [self setWindingRule: windingRule];
    [self setLineCapStyle: lineCap];
    [self setLineJoinStyle: lineJoin];
    [self setLineWidth: lineWidth];
    [self setMiterLimit: miterLimit];
    [self setFlatness: flatness];
    if (dashCount > 0)
        [self setLineDash: dashes count: dashCount phase: dashPhase];
    return self;
}

- (void) dealloc {
    NSZoneFree(NULL, _elements);
    NSZoneFree(NULL, _points);

    if (_dashes != NULL)
        NSZoneFree(NULL, _dashes);
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSBezierPath *copy = NSCopyObject(self, 0, zone);
    NSInteger i;

    copy->_elements = NSZoneMalloc(NULL, _capacityOfElements * sizeof(uint8_t));
    for (i = 0; i < _numberOfElements; i++)
        copy->_elements[i] = _elements[i];

    copy->_points = NSZoneMalloc(NULL, _capacityOfPoints * sizeof(CGPoint));
    for (i = 0; i < _numberOfPoints; i++)
        copy->_points[i] = _points[i];

    if (_dashCount > 0) {
        int i;

        copy->_dashes = NSZoneMalloc(NULL, sizeof(CGFloat) * _dashCount);
        for (i = 0; i < _dashCount; i++)
            copy->_dashes[i] = _dashes[i];
    }

    return copy;
}

+ (NSBezierPath *) bezierPathWithCGPath: (CGPathRef) path {
    // given a CGPath, this converts it to the equivalent NSBezierPath by using
    // a custom apply function

    NSAssert(path != nil, @"CG path was nil in bezierPathWithCGPath");

    NSBezierPath *newPath = [self bezierPath];
    CGPathApply(path, newPath, CGPathConverter);
    return newPath;
}

static CGPathRef createCGPath(NSBezierPath *self) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPoint *points = self->_points;

    for (int i = 0; i < self->_numberOfElements; i++) {
        switch (self->_elements[i]) {
        case NSMoveToBezierPathElement:
            CGPathMoveToPoint(path, NULL, points[0].x, points[0].y);
            points += 1;
            break;
        case NSLineToBezierPathElement:
            CGPathAddLineToPoint(path, NULL, points[0].x, points[0].y);
            points += 1;
            break;
        case NSCurveToBezierPathElement:
            CGPathAddCurveToPoint(path, NULL, points[0].x, points[0].y, points[1].x, points[1].y, points[2].x,
                                  points[2].y);
            points += 3;
            break;
        case NSBezierPathElementQuadraticCurveTo:
            CGPathAddQuadCurveToPoint(path, NULL, points[0].x, points[0].y, points[1].x, points[1].y);
            points += 2;
            break;
        case NSClosePathBezierPathElement:
            CGPathCloseSubpath(path);
            break;
        }
    }
    return path;
}

- (CGPathRef) CGPath {
    return (CGPathRef) [(id) createCGPath(self) autorelease];
}

- (void) setCGPath: (CGPathRef) path {
    [self removeAllPoints];
    if (path != NULL)
        CGPathApply(path, self, CGPathConverter);
}

+ (NSBezierPath *) bezierPath {
    return [[[self alloc] init] autorelease];
}

+ (NSBezierPath *) bezierPathWithOvalInRect: (NSRect) rect {
    NSBezierPath *result = [[[self alloc] init] autorelease];

    [result appendBezierPathWithOvalInRect: rect];

    return result;
}

+ (NSBezierPath *) bezierPathWithRoundedRect: (NSRect) rect
                                     xRadius: (CGFloat) xRadius
                                     yRadius: (CGFloat) yRadius
{
    NSBezierPath *result = [[[self alloc] init] autorelease];

    [result appendBezierPathWithRoundedRect: rect
                                    xRadius: xRadius
                                    yRadius: yRadius];

    return result;
}

+ (NSBezierPath *) bezierPathWithRect: (NSRect) rect {
    NSBezierPath *result = [[[self alloc] init] autorelease];

    [result appendBezierPathWithRect: rect];

    return result;
}

+ (CGFloat) defaultLineWidth {
    return _defaultLineWidth;
}

+ (CGFloat) defaultMiterLimit {
    return _defaultMiterLimit;
}

+ (CGFloat) defaultFlatness {
    return _defaultFlatness;
}

+ (NSWindingRule) defaultWindingRule {
    return _defaultWindingRule;
}

+ (NSLineCapStyle) defaultLineCapStyle {
    return _defaultLineCapStyle;
}

+ (NSLineJoinStyle) defaultLineJoinStyle {
    return _defaultLineJoinStyle;
}

+ (void) setDefaultLineWidth: (CGFloat) width {
    _defaultLineWidth = width;
}

+ (void) setDefaultMiterLimit: (CGFloat) limit {
    _defaultMiterLimit = limit;
}

+ (void) setDefaultFlatness: (CGFloat) flatness {
    _defaultFlatness = flatness;
}

+ (void) setDefaultWindingRule: (NSWindingRule) rule {
    _defaultWindingRule = rule;
}

+ (void) setDefaultLineCapStyle: (NSLineCapStyle) style {
    _defaultLineCapStyle = style;
}

+ (void) setDefaultLineJoinStyle: (NSLineJoinStyle) style {
    _defaultLineJoinStyle = style;
}

+ (void) fillRect: (NSRect) rect {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    CGContextSaveGState(context);
    CGContextFillRect(context, rect);
    CGContextRestoreGState(context);
}

+ (void) strokeRect: (NSRect) rect {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    CGContextSaveGState(context);
    CGContextSetLineWidth(context, [self defaultLineWidth]);
    CGContextSetMiterLimit(context, [self defaultMiterLimit]);
    CGContextSetFlatness(context, [self defaultFlatness]);
    CGContextSetLineCap(context, (CGLineCap)[self defaultLineCapStyle]);
    CGContextSetLineJoin(context, (CGLineJoin)[self defaultLineJoinStyle]);
    CGContextStrokeRect(context, rect);
    CGContextRestoreGState(context);
}

+ (void) strokeLineFromPoint: (NSPoint) point toPoint: (NSPoint) toPoint {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    CGContextBeginPath(context);
    CGContextMoveToPoint(context, point.x, point.y);
    CGContextAddLineToPoint(context, toPoint.x, toPoint.y);
    CGContextStrokePath(context);
}

+ (void) drawPackedGlyphs: (const char *) packed atPoint: (NSPoint) point {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    const CGGlyph *glyphs = (const CGGlyph *) packed;
    unsigned count;

    for (count = 0; glyphs[count] != 0; count++)
        ;

    CGContextShowGlyphsAtPoint(context, point.x, point.y, glyphs, count);
}

+ (void) clipRect: (NSRect) rect {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    CGContextClipToRect(context, rect);
}

- (CGFloat) lineWidth {
    if (_lineWidthIsDefault)
        return _defaultLineWidth;
    else
        return _lineWidth;
}

- (CGFloat) miterLimit {
    if (_miterLimitIsDefault)
        return _defaultMiterLimit;
    else
        return _miterLimit;
}

- (CGFloat) flatness {
    if (_flatnessIsDefault)
        return _defaultFlatness;
    else
        return _flatness;
}

- (NSWindingRule) windingRule {
    if (_windingRuleIsDefault)
        return _defaultWindingRule;
    else
        return _windingRule;
}

- (NSLineCapStyle) lineCapStyle {
    if (_lineCapStyleIsDefault)
        return _defaultLineCapStyle;
    else
        return _lineCapStyle;
}

- (NSLineJoinStyle) lineJoinStyle {
    if (_lineJoinStyleIsDefault)
        return _defaultLineJoinStyle;
    else
        return _lineJoinStyle;
}

- (void) getLineDash: (CGFloat *) dashes
               count: (NSInteger *) count
               phase: (CGFloat *) phase
{
    if (dashes != NULL) {
        int i;

        for (i = 0; i < _dashCount; i++)
            dashes[i] = _dashes[i];
    }
    if (count != NULL)
        *count = _dashCount;
    if (phase != NULL)
        *phase = _dashPhase;
}

- (BOOL) cachesBezierPath {
    return _cachesPath;
}

- (NSInteger) elementCount {
    return _numberOfElements;
}

- (NSBezierPathElement) elementAtIndex: (NSInteger) index {
    if (index >= _numberOfElements)
        [NSException raise: NSRangeException
                    format: @"index (%ld) >= numberOfElements (%lu)", (long) index,
                            (unsigned long) _numberOfElements];

    return _elements[index];
}

static int numberOfPointsForOperator(int op) {
    switch (op) {
    case NSMoveToBezierPathElement:
        return 1;
    case NSLineToBezierPathElement:
        return 1;
    case NSCurveToBezierPathElement:
        return 3;
    case NSBezierPathElementQuadraticCurveTo:
        return 2;
    case NSClosePathBezierPathElement:
        return 0;
    default:
        [NSException raise: NSInvalidArgumentException
                    format: @"op (%d) is not a valid element type", op];
        break;
    }
    return 0;
}

- (NSBezierPathElement) elementAtIndex: (NSInteger) index
                      associatedPoints: (NSPoint *) associated
{
    int i, pi = 0, pcount;

    if (index >= _numberOfElements)
        [NSException raise: NSRangeException
                    format: @"index (%ld) >= numberOfElements (%lu)", (long) index,
                            (unsigned long) _numberOfElements];

    for (i = 0; i < index; i++)
        pi += numberOfPointsForOperator(_elements[i]);

    pcount = numberOfPointsForOperator(_elements[i]);
    for (i = 0; i < pcount; i++, pi++)
        associated[i] = _points[pi];

    // the point of a close element is the start of its subpath (observed on macOS 26.7.3)
    if (_elements[index] == NSClosePathBezierPathElement && associated != NULL) {
        for (i = index; i > 0;) {
            i--;
            if (_elements[i] != NSClosePathBezierPathElement)
                pi -= numberOfPointsForOperator(_elements[i]);
            if (_elements[i] == NSMoveToBezierPathElement) {
                associated[0] = _points[pi];
                break;
            }
        }
    }

    return _elements[index];
}

- (void) setLineWidth: (CGFloat) width {
    _lineWidth = width;
    _lineWidthIsDefault = NO;
}

- (void) setMiterLimit: (CGFloat) limit {
    _miterLimit = limit;
    _miterLimitIsDefault = NO;
}

- (void) setFlatness: (CGFloat) flatness {
    _flatness = flatness;
    _flatnessIsDefault = NO;
}

- (void) setWindingRule: (NSWindingRule) rule {
    _windingRule = rule;
    _windingRuleIsDefault = NO;
}

- (void) setLineCapStyle: (NSLineCapStyle) style {
    _lineCapStyle = style;
    _lineCapStyleIsDefault = NO;
}

- (void) setLineJoinStyle: (NSLineJoinStyle) style {
    _lineJoinStyle = style;
    _lineJoinStyleIsDefault = NO;
}

- (void) setLineDash: (const CGFloat *) dashes
               count: (NSInteger) count
               phase: (CGFloat) phase
{
    if (_dashes != NULL)
        NSZoneFree(NULL, _dashes);

    _dashCount = count;
    if (_dashCount == 0)
        _dashes = NULL;
    else {
        int i;

        _dashes = NSZoneMalloc(NULL, sizeof(CGFloat) * _dashCount);
        for (i = 0; i < _dashCount; i++)
            _dashes[i] = dashes[i];
    }

    _dashPhase = phase;
}

- (void) setCachesBezierPath: (BOOL) flag {
    _cachesPath = flag;
}

- (BOOL) isEmpty {
    return (_numberOfElements == 0) ? YES : NO;
}

// The box of the drawn path, without the control points. Observed on macOS 26.7.3 (black box).
// Test: tests/appkit-path-exact-box.m
- (NSRect) bounds {
    if (_numberOfPoints == 0)
        return CGRectZero;

    CGPathRef path = createCGPath(self);
    NSRect bounds = CGPathGetPathBoundingBox(path);
    CGPathRelease(path);
    return bounds;
}

- (NSRect) controlPointBounds {
    CGRect result;
    int i;

    if (_numberOfPoints == 0)
        return CGRectZero;

    result.origin = _points[0];
    result.size = CGSizeMake(0, 0);
    for (i = 1; i < _numberOfPoints; i++) {
        CGPoint point = _points[i];

        if (point.x > CGRectGetMaxX(result))
            result.size.width = point.x - CGRectGetMinX(result);
        else if (point.x < result.origin.x) {
            result.size.width = CGRectGetMaxX(result) - point.x;
            result.origin.x = point.x;
        }

        if (point.y > CGRectGetMaxY(result))
            result.size.height = point.y - CGRectGetMinY(result);
        else if (point.y < result.origin.y) {
            result.size.height = CGRectGetMaxY(result) - point.y;
            result.origin.y = point.y;
        }
    }

    return result;
}

// Count the crossings on the Y axis from the point to a bezier curve
- (int) countYCrossingFromPoint: (NSPoint) point
                    toCurveFrom: (CGPoint) fromPoint
                             to: (CGPoint) toPoint
                           tan1: (CGPoint) tan1
                           tan2: (CGPoint) tan2
                           cuts: (int) cuts
{
    int count = 0;

    // No need to test if there no chance of any crossing
    CGFloat minY = MIN(MIN(fromPoint.y, toPoint.y), MIN(tan1.y, tan2.y));
    CGFloat maxY = MAX(MAX(fromPoint.y, toPoint.y), MAX(tan1.y, tan2.y));
    if (minY > point.y || maxY < point.y) {
        return 0;
    }

    if (cuts == MAX_CURVE_CUTS || curveIsFlat([self flatness], fromPoint, tan1, tan2, toPoint)) {
        // Flat enough curve : handle it like a segment
        if (((fromPoint.y <= point.y) &&
             (toPoint.y > point.y)) // an upward crossing
            || ((fromPoint.y > point.y) &&
                (toPoint.y <= point.y))) { // a downward crossing
            // compute the actual edge-ray intersect x-coordinate
            CGFloat vt = (CGFloat)(point.y - fromPoint.y) /
                         (toPoint.y - fromPoint.y);
            if (point.x <
                fromPoint.x +
                        vt * (toPoint.x - fromPoint.x)) // point.x < intersect
                ++count; // a valid crossing of y=point.y right of point.x
        }
    } else {
        // Subdivide the bezier path and test both subpaths - adapted from the
        // flatten path code
        CGPoint sub1_start = fromPoint;
        CGPoint sub1_cp1 = CGPointMake((fromPoint.x + tan1.x) / 2,
                                       (fromPoint.y + tan1.y) / 2);
        CGPoint T = CGPointMake((tan1.x + tan2.x) / 2, (tan1.y + tan2.y) / 2);
        CGPoint sub1_cp2 =
                CGPointMake((sub1_cp1.x + T.x) / 2, (sub1_cp1.y + T.y) / 2);
        CGPoint sub2_end = toPoint;
        CGPoint sub2_cp2 =
                CGPointMake((tan2.x + toPoint.x) / 2, (tan2.y + toPoint.y) / 2);
        CGPoint sub2_cp1 =
                CGPointMake((T.x + sub2_cp2.x) / 2, (T.y + sub2_cp2.y) / 2);
        CGPoint sub2_start = CGPointMake((sub1_cp2.x + sub2_cp1.x) / 2,
                                         (sub1_cp2.y + sub2_cp1.y) / 2);
        CGPoint sub1_end = sub2_start;

        count += [self countYCrossingFromPoint: point
                                   toCurveFrom: sub1_start
                                            to: sub1_end
                                          tan1: sub1_cp1
                                          tan2: sub1_cp2
                                          cuts: cuts + 1];
        count += [self countYCrossingFromPoint: point
                                   toCurveFrom: sub2_start
                                            to: sub2_end
                                          tan1: sub2_cp1
                                          tan2: sub2_cp2
                                          cuts: cuts + 1];
    }
    return count;
}

- (int) countYCrossingFromPoint: (NSPoint) point
                    toCurveFrom: (CGPoint) fromPoint
                             to: (CGPoint) toPoint
                           tan1: (CGPoint) tan1
                           tan2: (CGPoint) tan2
{
    // such a curve encloses nothing (observed on macOS 26.7.3)
    if (!isfinite(tan1.x) || !isfinite(tan1.y) || !isfinite(tan2.x) || !isfinite(tan2.y))
        return 0;
    return [self countYCrossingFromPoint: point toCurveFrom: fromPoint to: toPoint tan1: tan1 tan2: tan2 cuts: 0];
}

// Based on http://softsurfer.com/Archive/algorithm_0103/algorithm_0103.htm

- (BOOL) containsPoint: (NSPoint) point {
    if ([self isEmpty]) {
        return NO;
    }

    // Some quick test first
    if (NSPointInRect(point, [self bounds]) == NO) {
        return NO;
    }

    // This algorithm implements the NSEvenOddWindingRule
    // TODO: port the NSNonZeroWindingRule implementation from O2Path

    int cn = 0; // the crossing number counter

    int count = [self elementCount];
    int i = 0;
    NSPoint startPoint = NSZeroPoint, currentPoint = NSZeroPoint,
            toPoint = NSZeroPoint;
    NSPoint *points = _points;
    uint8_t *element = _elements;
    for (i = 0; i < count; ++i) {
        switch (*element++) {
        case NSMoveToBezierPathElement:
            startPoint = currentPoint = points[0];
            points++;
            break;
        case NSLineToBezierPathElement:
            toPoint = points[0];
            if (((currentPoint.y <= point.y) &&
                 (toPoint.y > point.y)) // an upward crossing
                || ((currentPoint.y > point.y) &&
                    (toPoint.y <= point.y))) { // a downward crossing
                // compute the actual edge-ray intersect x-coordinate
                CGFloat vt = (CGFloat)(point.y - currentPoint.y) /
                             (toPoint.y - currentPoint.y);
                if (point.x <
                    currentPoint.x +
                            vt * (toPoint.x -
                                  currentPoint.x)) // point.x < intersect
                    ++cn; // a valid crossing of y=point.y right of point.x
            }
            currentPoint = toPoint;
            points++;
            break;
        case NSCurveToBezierPathElement:
            toPoint = points[2];
            cn += [self countYCrossingFromPoint: point
                                    toCurveFrom: currentPoint
                                             to: toPoint
                                           tan1: points[0]
                                           tan2: points[1]];
            currentPoint = toPoint;
            points += 3;
            break;
        case NSBezierPathElementQuadraticCurveTo: {
            NSPoint cubic[2];
            toPoint = points[1];
            cubicControls(currentPoint, points[0], toPoint, cubic);
            cn += [self countYCrossingFromPoint: point
                                    toCurveFrom: currentPoint
                                             to: toPoint
                                           tan1: cubic[0]
                                           tan2: cubic[1]];
            currentPoint = toPoint;
            points += 2;
            break;
        }
        case NSClosePathBezierPathElement:
            toPoint = startPoint;
            if (((currentPoint.y <= point.y) &&
                 (toPoint.y > point.y)) // an upward crossing
                || ((currentPoint.y > point.y) &&
                    (toPoint.y <= point.y))) { // a downward crossing
                // compute the actual edge-ray intersect x-coordinate
                CGFloat vt = (CGFloat)(point.y - currentPoint.y) /
                             (toPoint.y - currentPoint.y);
                if (point.x <
                    currentPoint.x +
                            vt * (toPoint.x -
                                  currentPoint.x)) // point.x < intersect
                    ++cn; // a valid crossing of y=point.y right of point.x
            }
            currentPoint = startPoint;
            break;
        }
    }
    return (cn & 1); // 0 if even (out), and 1 if odd (in)
}

- (NSPoint) currentPoint {
    if (_numberOfElements < 1) {
        // Empty path
        return NSZeroPoint;
    }
    int j = _numberOfElements - 1;
    if (_elements[j] == NSClosePathBezierPathElement) {
        // last element is a closePath - Find the start of the closed path
        j--;
        while (j >= 0 && _elements[j] != NSMoveToBezierPathElement) {
            j--;
        }
        if (j >= 0 && _elements[j] == NSMoveToBezierPathElement) {
            NSPoint pts[3];
            [self elementAtIndex: j associatedPoints: pts];
            return pts[0];
        }
    }
    // Else the last point of the _points array is the current point
    return (_numberOfPoints == 0) ? NSZeroPoint : _points[_numberOfPoints - 1];
}

static inline void expandOperatorCapacity(NSBezierPath *self, unsigned delta) {
    if (self->_numberOfElements + delta > self->_capacityOfElements) {
        self->_capacityOfElements = self->_numberOfElements + delta;
        self->_capacityOfElements = (self->_capacityOfElements / 32 + 1) * 32;
        self->_elements =
                NSZoneRealloc(NULL, self->_elements, self->_capacityOfElements);
    }
}

static inline void expandPointCapacity(NSBezierPath *self, unsigned delta) {
    if (self->_numberOfPoints + delta > self->_capacityOfPoints) {
        self->_capacityOfPoints = self->_numberOfPoints + delta;
        self->_capacityOfPoints = (self->_capacityOfPoints / 64 + 1) * 64;
        self->_points = NSZoneRealloc(
                NULL, self->_points, self->_capacityOfPoints * sizeof(CGPoint));
    }
}

// A move that follows a move takes its place (observed on macOS 26.7.3)
- (void) moveToPoint: (NSPoint) point {
    if (_numberOfElements > 0 && _elements[_numberOfElements - 1] == NSMoveToBezierPathElement) {
        _points[_numberOfPoints - 1] = point;
        return;
    }
    expandOperatorCapacity(self, 1);
    expandPointCapacity(self, 1);
    _elements[_numberOfElements++] = NSMoveToBezierPathElement;
    _points[_numberOfPoints++] = point;
}

- (void) lineToPoint: (NSPoint) point {
    expandOperatorCapacity(self, 1);
    expandPointCapacity(self, 1);
    _elements[_numberOfElements++] = NSLineToBezierPathElement;
    _points[_numberOfPoints++] = point;
}

- (void) curveToPoint: (NSPoint) point
        controlPoint1: (NSPoint) cp1
        controlPoint2: (NSPoint) cp2
{
    expandOperatorCapacity(self, 1);
    expandPointCapacity(self, 3);
    _elements[_numberOfElements++] = NSCurveToBezierPathElement;
    _points[_numberOfPoints++] = cp1;
    _points[_numberOfPoints++] = cp2;
    _points[_numberOfPoints++] = point;
}

- (void) curveToPoint: (NSPoint) point controlPoint: (NSPoint) controlPoint {
    expandOperatorCapacity(self, 1);
    expandPointCapacity(self, 2);
    _elements[_numberOfElements++] = NSBezierPathElementQuadraticCurveTo;
    _points[_numberOfPoints++] = controlPoint;
    _points[_numberOfPoints++] = point;
}

// The point the current subpath starts at
static NSPoint subpathStart(NSBezierPath *self) {
    NSUInteger point = self->_numberOfPoints;

    for (NSUInteger i = self->_numberOfElements; i > 0; i--) {
        uint8_t type = self->_elements[i - 1];

        point -= numberOfPointsForOperator(type);
        if (type == NSMoveToBezierPathElement)
            return self->_points[point];
    }
    return NSZeroPoint;
}

// Only the close element: the shapes that are appended whole and decoded archives have no move after it
static void appendClose(NSBezierPath *self) {
    expandOperatorCapacity(self, 1);
    self->_elements[self->_numberOfElements++] = NSClosePathBezierPathElement;
}

// -closePath also moves to the start of the subpath, and on an empty path only moves to the origin (observed on
// macOS 26.7.3: -elementCount counts the move)
- (void) closePath {
    NSPoint start = subpathStart(self);

    if (_numberOfElements > 0)
        appendClose(self);
    [self moveToPoint: start];
}

- (void) relativeMoveToPoint: (NSPoint) point {
    CGPoint current = [self currentPoint];

    point.x += current.x;
    point.y += current.y;

    [self moveToPoint: point];
}

- (void) relativeLineToPoint: (NSPoint) point {
    CGPoint current = [self currentPoint];

    point.x += current.x;
    point.y += current.y;

    [self lineToPoint: point];
}

- (void) relativeCurveToPoint: (NSPoint) point
                controlPoint1: (NSPoint) cp1
                controlPoint2: (NSPoint) cp2
{
    CGPoint current = [self currentPoint];

    cp1.x += current.x;
    cp1.y += current.y;
    cp2.x += current.x;
    cp2.y += current.y;
    point.x += current.x;
    point.y += current.y;

    [self curveToPoint: point controlPoint1: cp1 controlPoint2: cp2];
}

- (void) relativeCurveToPoint: (NSPoint) point controlPoint: (NSPoint) controlPoint {
    CGPoint current = [self currentPoint];

    controlPoint.x += current.x;
    controlPoint.y += current.y;
    point.x += current.x;
    point.y += current.y;

    [self curveToPoint: point controlPoint: controlPoint];
}

- (void) appendBezierPathWithPoints: (NSPoint *) points
                              count: (NSInteger) count
{
    if (count == 0)
        return;

    int i = 0;
    if ([self isEmpty])
        [self moveToPoint: points[i++]];

    while (i < count)
        [self lineToPoint: points[i++]];
}

- (void) appendBezierPathWithRect: (NSRect) rect {
    // The line order is correct per documentation, do not change.
    [self moveToPoint: CGPointMake(CGRectGetMinX(rect), CGRectGetMinY(rect))];
    [self lineToPoint: CGPointMake(CGRectGetMaxX(rect), CGRectGetMinY(rect))];
    [self lineToPoint: CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect))];
    [self lineToPoint: CGPointMake(CGRectGetMinX(rect), CGRectGetMaxY(rect))];
    appendClose(self);
}

static void cgArcApply(void *info, const CGPathElement *element) {
    NSBezierPath *self = (NSBezierPath *) info;

    switch (element->type) {

    case kCGPathElementMoveToPoint:
        if ([self isEmpty])
            [self moveToPoint: element->points[0]];
        else
            [self lineToPoint: element->points[0]];
        break;

    case kCGPathElementAddCurveToPoint:
        [self curveToPoint: element->points[2]
                controlPoint1: element->points[0]
                controlPoint2: element->points[1]];
        break;

    default:
        break;
    }
}

static void cgArcFromApply(void *info, const CGPathElement *element) {
    NSBezierPath *self = (NSBezierPath *) info;

    switch (element->type) {

    case kCGPathElementMoveToPoint:
        if ([self isEmpty])
            [self moveToPoint: element->points[0]];
        else
            [self lineToPoint: element->points[0]];
        break;

    case kCGPathElementAddLineToPoint:
        [self lineToPoint: element->points[0]];
        break;

    case kCGPathElementAddCurveToPoint:
        [self curveToPoint: element->points[2]
                controlPoint1: element->points[0]
                controlPoint2: element->points[1]];
        break;

    default:
        break;
    }
}

// Four curves of a quarter turn each, counterclockwise from -45 degrees, and no close element (observed on
// macOS 26.7.3)
- (void) appendBezierPathWithOvalInRect: (NSRect) rect {
    if (CGRectIsNull(rect))
        return;

    CGFloat rx = rect.size.width / 2, ry = rect.size.height / 2;
    NSPoint center = NSMakePoint(rect.origin.x + rx, rect.origin.y + ry);
    // control point distance of a quarter turn: 4 * (sqrt(2) - 1) / 3 rounded down, or rounding would push the bounds
    // out of the rectangle
    CGFloat k = 0.552284749830793;
    CGFloat angle = -M_PI_4;

    [self moveToPoint: NSMakePoint(center.x + rx * cos(angle), center.y + ry * sin(angle))];
    for (int i = 0; i < 4; i++) {
        CGFloat next = angle + M_PI_2;
        [self curveToPoint: NSMakePoint(center.x + rx * cos(next), center.y + ry * sin(next))
                controlPoint1: NSMakePoint(center.x + rx * (cos(angle) - k * sin(angle)),
                                           center.y + ry * (sin(angle) + k * cos(angle)))
                controlPoint2: NSMakePoint(center.x + rx * (cos(next) + k * sin(next)),
                                           center.y + ry * (sin(next) - k * cos(next)))];
        angle = next;
    }
}

- (void) appendBezierPathWithArcFromPoint: (NSPoint) point
                                  toPoint: (NSPoint) toPoint
                                   radius: (CGFloat) radius
{
    if (_numberOfPoints == 0) {
        NSLog(@"-[%@ %s] no current point", [self class], _cmd);
        return;
    }

    CGMutablePathRef path = CGPathCreateMutable();
    CGPoint start = _points[_numberOfPoints - 1];

    CGPathMoveToPoint(path, NULL, start.x, start.y);
    CGPathAddArcToPoint(path, NULL, point.x, point.y, toPoint.x, toPoint.y,
                        radius);
    CGPathApply(path, self, cgArcFromApply);
    CGPathRelease(path);
}

- (void) appendBezierPathWithRoundedRect: (NSRect) rect
                                 xRadius: (CGFloat) radius
                                 yRadius: (CGFloat) yRadius
{
    [self moveToPoint: NSMakePoint(rect.origin.x + radius, NSMaxY(rect))];
    [self appendBezierPathWithArcWithCenter: NSMakePoint(
                                                     rect.origin.x +
                                                             rect.size.width -
                                                             radius,
                                                     rect.origin.y +
                                                             rect.size.height -
                                                             radius)
                                     radius: radius
                                 startAngle: 90
                                   endAngle: 0.0f
                                  clockwise: YES];
    [self appendBezierPathWithArcWithCenter: NSMakePoint(
                                                     rect.origin.x +
                                                             rect.size.width -
                                                             radius,
                                                     rect.origin.y + radius)
                                     radius: radius
                                 startAngle: 360.0f
                                   endAngle: 270
                                  clockwise: YES];
    [self appendBezierPathWithArcWithCenter: NSMakePoint(rect.origin.x + radius,
                                                         rect.origin.y + radius)
                                     radius: radius
                                 startAngle: 270
                                   endAngle: 180
                                  clockwise: YES];
    [self appendBezierPathWithArcWithCenter: NSMakePoint(
                                                     rect.origin.x + radius,
                                                     rect.origin.y +
                                                             rect.size.height -
                                                             radius)
                                     radius: radius
                                 startAngle: 180
                                   endAngle: 90
                                  clockwise: YES];
    appendClose(self);
}

static inline CGFloat degreesToRadians(CGFloat degrees) {
    return degrees * M_PI / 180.0;
}

- (void) appendBezierPathWithArcWithCenter: (NSPoint) center
                                    radius: (CGFloat) radius
                                startAngle: (CGFloat) startAngle
                                  endAngle: (CGFloat) endAngle
{
    [self appendBezierPathWithArcWithCenter: center
                                     radius: radius
                                 startAngle: startAngle
                                   endAngle: endAngle
                                  clockwise: NO];
}

- (void) appendBezierPathWithArcWithCenter: (NSPoint) center
                                    radius: (CGFloat) radius
                                startAngle: (CGFloat) startAngle
                                  endAngle: (CGFloat) endAngle
                                 clockwise: (BOOL) clockwise
{
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddArc(path, NULL, center.x, center.y, radius,
                 degreesToRadians(startAngle), degreesToRadians(endAngle),
                 clockwise);
    CGPathApply(path, self, cgArcApply);
    CGPathRelease(path);
}

- (void) appendBezierPathWithGlyph: (NSGlyph) glyph inFont: (NSFont *) font {
    // Create a CTFont from the NSFont
    NSString *fontName = [font fontName];
    CGFontRef cgFont = CGFontCreateWithFontName((CFStringRef) fontName);
    if (cgFont) {
        CTFontRef fontRef = CTFontCreateWithGraphicsFont(
                cgFont, [font pointSize], NULL, NULL);
        if (fontRef) {
            CGPathRef glyphPath =
                    CTFontCreatePathForGlyph(fontRef, glyph, NULL);
            if (glyphPath) {
                NSBezierPath *path =
                        [NSBezierPath bezierPathWithCGPath: glyphPath];

                // Translate the path to the current point
                CGPoint currentPoint = [self currentPoint];
                NSAffineTransform *transform = [NSAffineTransform transform];
                [transform translateXBy: currentPoint.x yBy: currentPoint.y];
                [path transformUsingAffineTransform: transform];

                [self appendBezierPath: path];
                CGPathRelease(glyphPath);
            }
            CFRelease(fontRef);
        } else {
            NSLog(@"Can't create CTFont %@", fontName);
        }
    } else {
        NSLog(@"Can't create CGFont %@", fontName);
    }

    CGFontRelease(cgFont);
}

- (void) appendBezierPathWithGlyphs: (NSGlyph *) glyphs
                              count: (NSInteger) count
                             inFont: (NSFont *) font
{
    int i;
    for (i = 0; i < count; ++i) {
        [self appendBezierPathWithGlyph: glyphs[i] inFont: font];
    }
}

- (void) appendBezierPathWithCGGlyph: (CGGlyph) glyph inFont: (NSFont *) font {
    [self appendBezierPathWithCGGlyphs: &glyph count: 1 inFont: font];
}

- (void) appendBezierPathWithCGGlyphs: (const CGGlyph *) glyphs count: (NSInteger) count inFont: (NSFont *) font {
    if (glyphs == NULL || count <= 0 || font == nil)
        return;
    if ([self isEmpty])
        [NSException raise: NSGenericException format: @"The path has no current point to put the glyphs at"];

    CTFontRef ctFont = CTFontCreateWithName((CFStringRef)[font fontName], [font pointSize], NULL);
    if (ctFont == NULL)
        return;
    CGPoint offset = [self currentPoint];
    CGAffineTransform translation = CGAffineTransformMakeTranslation(offset.x, offset.y);
    for (NSInteger i = 0; i < count; i++) {
        CGPathRef outline = CTFontCreatePathForGlyph(ctFont, glyphs[i], &translation);
        if (outline != NULL) {
            [self appendBezierPath: [NSBezierPath bezierPathWithCGPath: outline]];
            CGPathRelease(outline);
        }
        CGSize advance;
        CTFontGetAdvancesForGlyphs(ctFont, kCTFontOrientationHorizontal, &glyphs[i], &advance, 1);
        translation.tx += advance.width;
        translation.ty += advance.height;
    }
    [self moveToPoint: NSMakePoint(translation.tx, translation.ty)];
    CFRelease(ctFont);
}

- (void) appendBezierPathWithPackedGlyphs: (const char *) packed {
    //   NSGlyph *glyphs;
    //   unsigned count=0;

    // FIX, unpack glyphs
    // does this use the current font?
    //   [self appendBezierPathWithGlyphs:glyphs count:count inFont:font];
    NSUnimplementedMethod();
}

- (void) appendBezierPath: (NSBezierPath *) other {
    unsigned opsCount = other->_numberOfElements;
    const unsigned char *ops = other->_elements;
    unsigned pointCount = other->_numberOfPoints;
    const CGPoint *points = other->_points;
    unsigned i;

    if (opsCount == 0)
        return;
    if (_numberOfElements > 0 && _elements[_numberOfElements - 1] == NSMoveToBezierPathElement &&
        ops[0] == NSMoveToBezierPathElement) {
        _numberOfElements--;
        _numberOfPoints--;
    }

    expandOperatorCapacity(self, opsCount);
    expandPointCapacity(self, pointCount);

    for (i = 0; i < opsCount; i++)
        _elements[_numberOfElements++] = ops[i];

    for (i = 0; i < pointCount; i++)
        _points[_numberOfPoints++] = points[i];

    // a path that is appended is followed by the move of -closePath (observed on macOS 26.7.3)
    if (_elements[_numberOfElements - 1] == NSClosePathBezierPathElement)
        [self moveToPoint: subpathStart(self)];
}

- (void) transformUsingAffineTransform: (NSAffineTransform *) matrix {
    NSAffineTransformStruct atStruct = [matrix transformStruct];
    CGAffineTransform cgMatrix;

    cgMatrix.a = atStruct.m11;
    cgMatrix.b = atStruct.m12;
    cgMatrix.c = atStruct.m21;
    cgMatrix.d = atStruct.m22;
    cgMatrix.tx = atStruct.tX;
    cgMatrix.ty = atStruct.tY;

    NSInteger i;

    for (i = 0; i < _numberOfPoints; i++)
        _points[i] = CGPointApplyAffineTransform(_points[i], cgMatrix);
}

- (void) removeAllPoints {
    _numberOfElements = 0;
    _numberOfPoints = 0;
}

- (void) setAssociatedPoints: (NSPoint *) points atIndex: (NSInteger) index {
    int i, pi = 0, pcount;

    if (index >= _numberOfElements)
        [NSException raise: NSRangeException
                    format: @"index (%ld) >= numberOfElements (%lu)", (long) index,
                            (unsigned long) _numberOfElements];

    for (i = 0; i < index; i++)
        pi += numberOfPointsForOperator(_elements[i]);

    pcount = numberOfPointsForOperator(_elements[i]);

    for (i = 0; i < pcount; i++)
        _points[pi + i] = points[i];
}

static NSUInteger doFlattenBezierCurve(CGFloat desiredFlatness, CGPoint start,
                                       CGPoint cp1, CGPoint cp2, CGPoint end,
                                       NSUInteger *index, CGPoint *points, int cuts)
{
    int count = 0;
    if (cuts < MAX_CURVE_CUTS && curveIsFlat(desiredFlatness, start, cp1, cp2, end) == NO) {
        // Subdivide the curve - Hearn & Baker Computer Graphics pp460-461
        CGPoint sub1_start = start;
        CGPoint sub1_cp1 =
                CGPointMake((start.x + cp1.x) / 2, (start.y + cp1.y) / 2);
        CGPoint T = CGPointMake((cp1.x + cp2.x) / 2, (cp1.y + cp2.y) / 2);
        CGPoint sub1_cp2 =
                CGPointMake((sub1_cp1.x + T.x) / 2, (sub1_cp1.y + T.y) / 2);

        CGPoint sub2_end = end;
        CGPoint sub2_cp2 =
                CGPointMake((cp2.x + end.x) / 2, (cp2.y + end.y) / 2);
        CGPoint sub2_cp1 =
                CGPointMake((T.x + sub2_cp2.x) / 2, (T.y + sub2_cp2.y) / 2);
        CGPoint sub2_start = CGPointMake((sub1_cp2.x + sub2_cp1.x) / 2,
                                         (sub1_cp2.y + sub2_cp1.y) / 2);
        CGPoint sub1_end = sub2_start;

        count += doFlattenBezierCurve(desiredFlatness, sub1_start, sub1_cp1,
                                      sub1_cp2, sub1_end, index, points, cuts + 1);
        count += doFlattenBezierCurve(desiredFlatness, sub2_start, sub2_cp1,
                                      sub2_cp2, sub2_end, index, points, cuts + 1);
        return count;
    } else {
        // We're flat enough
        if (index && points) {
            points[*index] = end;
            *index += 1;
        }
        return 1;
    }
}

// pass nil for points to figure out how large the buffer should be
static NSUInteger flattenBezierCurve(CGFloat desiredFlatness, CGPoint start,
                                     CGPoint cp1, CGPoint cp2, CGPoint end,
                                     CGPoint *points)
{
    NSUInteger index = 0;
    return doFlattenBezierCurve(desiredFlatness, start, cp1, cp2, end, &index,
                                points, 0);
}

- (NSBezierPath *) bezierPathByFlatteningPath {
    // We're just taking the path segments from the end and switching their
    // start and ends MoveTo are converted to ClosePath if the current path is
    // closed, else to MoveTo ClosePath are converted to MoveTo and the current
    // path is marked as closed
    NSBezierPath *path = (NSBezierPath *) [[self class] bezierPath];
    int i = 0;
    for (i = 0; i < [self elementCount]; i++) {
        CGPoint pts[3];
        NSBezierPathElement type = [self elementAtIndex: i
                                       associatedPoints: pts];
        switch (type) {
        case NSMoveToBezierPathElement:
            [path moveToPoint: pts[0]];
            break;
        case NSLineToBezierPathElement:
            [path lineToPoint: pts[0]];
            break;
        case NSBezierPathElementQuadraticCurveTo:
            pts[2] = pts[1];
            cubicControls([path currentPoint], pts[0], pts[2], pts);
            // fall through
        case NSCurveToBezierPathElement: {
            CGPoint currentPoint = [path currentPoint];
            NSUInteger count = flattenBezierCurve([self flatness], currentPoint,
                                                  pts[0], pts[1], pts[2], nil);
            CGPoint *flattenedPoints = malloc(count * sizeof(CGPoint)); // up to 2 MB
            flattenBezierCurve([self flatness], currentPoint, pts[0], pts[1],
                               pts[2], &flattenedPoints[0]);
            int p = 0;
            for (p = 0; p < count; p++) {
                [path lineToPoint: flattenedPoints[p]];
            }
            free(flattenedPoints);
        } break;
        case NSClosePathBezierPathElement:
            [path closePath];
            break;
        }
    }

    return path;
}

// The point the line or curve segment at index ends at, or start when index is before the subpath's first segment
static NSPoint segmentEnd(NSBezierPath *path, NSInteger index, NSInteger first, NSPoint start) {
    NSPoint points[3];

    if (index < first)
        return start;
    return points[numberOfPointsForOperator([path elementAtIndex: index associatedPoints: points]) - 1];
}

// Appends the subpath that starts at start and has the segments [first, end) of source, reversed
static void appendReversed(NSBezierPath *path, NSBezierPath *source, NSPoint start, NSInteger first, NSInteger end,
                           BOOL closed) {
    NSPoint points[3];

    // A closed subpath keeps its start: its closing edge comes first, and its first line becomes the close
    if (closed && end > first) {
        [path moveToPoint: start];
        [path lineToPoint: segmentEnd(source, end - 1, first, start)];
    } else
        [path moveToPoint: segmentEnd(source, end - 1, first, start)];

    for (NSInteger i = end - 1; i >= first; i--) {
        NSBezierPathElement type = [source elementAtIndex: i associatedPoints: points];
        NSPoint target = segmentEnd(source, i - 1, first, start);

        if (type == NSCurveToBezierPathElement)
            [path curveToPoint: target controlPoint1: points[1] controlPoint2: points[0]];
        else if (type == NSBezierPathElementQuadraticCurveTo)
            [path curveToPoint: target controlPoint: points[0]];
        else if (!closed || i > first)
            [path lineToPoint: target];
    }
    if (closed)
        [path closePath];
}

// The subpaths stay in their order, each one reversed (observed on macOS 26.7.3)
- (NSBezierPath *) bezierPathByReversingPath {
    NSBezierPath *path = (NSBezierPath *) [[self class] bezierPath];
    NSInteger count = [self elementCount];
    NSPoint start = NSZeroPoint, points[3];

    for (NSInteger i = 0; i < count;) {
        // a subpath without a move of its own starts where the closed one before it started
        BOOL moved = [self elementAtIndex: i associatedPoints: points] == NSMoveToBezierPathElement;
        if (moved)
            start = points[0];

        NSInteger first = moved ? i + 1 : i, end = first;
        BOOL closed = NO;
        while (end < count) {
            NSBezierPathElement type = [self elementAtIndex: end associatedPoints: points];

            closed = type == NSClosePathBezierPathElement;
            if (closed || type == NSMoveToBezierPathElement)
                break;
            end++;
        }
        appendReversed(path, self, start, first, end, closed);
        i = closed ? end + 1 : end;
    }
    return path;
}

static void _addPathToContext(NSBezierPath *self, CGContextRef context) {
    int i;
    CGPoint *points = self->_points;

    for (i = 0; i < self->_numberOfElements; i++) {
        switch (self->_elements[i]) {

        case NSMoveToBezierPathElement: {
            CGPoint p = *points++;

            CGContextMoveToPoint(context, p.x, p.y);
        } break;

        case NSLineToBezierPathElement: {
            CGPoint p = *points++;
            CGContextAddLineToPoint(context, p.x, p.y);
        } break;

        case NSCurveToBezierPathElement: {
            CGPoint cp1 = *points++;
            CGPoint cp2 = *points++;
            CGPoint end = *points++;

            CGContextAddCurveToPoint(context, cp1.x, cp1.y, cp2.x, cp2.y, end.x,
                                     end.y);
        } break;
        case NSBezierPathElementQuadraticCurveTo:
            CGContextAddQuadCurveToPoint(context, points[0].x, points[0].y, points[1].x, points[1].y);
            points += 2;
            break;
        case NSClosePathBezierPathElement:
            CGContextClosePath(context);
            break;
        }
    }
}

// The outline of the path for the focus ring style; NULL when no focus ring is asked for.
static CGPathRef focusRingPathForBezierPath(NSBezierPath *self) {
    if ([[NSGraphicsContext currentContext] _focusRingPlacement] == 0)
        return NULL;
    return createCGPath(self);
}

- (void) stroke {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGPathRef ringPath = focusRingPathForBezierPath(self);
    BOOL paint = ringPath == NULL ? YES : _NSFocusRingBeforePaintingPath(context, ringPath);

    if (paint) {
        CGContextSaveGState(context);
        CGContextSetLineWidth(context, [self lineWidth]);
        CGContextSetMiterLimit(context, [self miterLimit]);
        CGContextSetFlatness(context, [self flatness]);
        CGContextSetLineCap(context, (CGLineCap)[self lineCapStyle]);
        CGContextSetLineJoin(context, (CGLineJoin)[self lineJoinStyle]);
        // Without a pattern of its own the path takes the one of the context. Observed on macOS 26.7.3 (black box).
        // Test: tests/appkit-dash-from-context.m
        if (_dashCount > 0)
            CGContextSetLineDash(context, _dashPhase, _dashes, _dashCount);
        CGContextBeginPath(context);
        _addPathToContext(self, context);
        CGContextStrokePath(context);
        CGContextRestoreGState(context);
    }
    if (ringPath != NULL) {
        _NSFocusRingAfterPaintingPath(context, ringPath);
        CGPathRelease(ringPath);
    }
}

- (void) fill {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGPathRef ringPath = focusRingPathForBezierPath(self);
    BOOL paint = ringPath == NULL ? YES : _NSFocusRingBeforePaintingPath(context, ringPath);

    if (paint) {
        CGContextBeginPath(context);
        _addPathToContext(self, context);
        if ([self windingRule] == NSNonZeroWindingRule)
            CGContextFillPath(context);
        else
            CGContextEOFillPath(context);
    }
    if (ringPath != NULL) {
        _NSFocusRingAfterPaintingPath(context, ringPath);
        CGPathRelease(ringPath);
    }
}

// The clip is the area the path encloses by its winding rule, as for -fill.
// Test: tests/appkit-bezierpath-clip-winding-rule.m
static void clipToPath(NSBezierPath *path, CGContextRef context) {
    _addPathToContext(path, context);
    if ([path windingRule] == NSEvenOddWindingRule)
        CGContextEOClip(context);
    else
        CGContextClip(context);
}

- (void) addClip {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    if (CGContextIsPathEmpty(context))
        CGContextBeginPath(context);
    clipToPath(self, context);
}

- (void) setClip {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    CGContextBeginPath(context);
    clipToPath(self, context);
}

- (NSString *) description {
    NSMutableString *desc = [NSMutableString stringWithCapacity: 1024];
    // give to big picture
    [desc appendFormat: @"Path <0x%p>\n", self];
    [desc appendFormat: @"  Bounds: %@\n", NSStringFromRect([self bounds])];
    [desc appendFormat: @"  Control point bounds: %@\n",
                        NSStringFromRect([self controlPointBounds])];

    // Now for the path details

    int i;
    CGPoint *points = self->_points;
    CGPoint p = NSZeroPoint;
    for (i = 0; i < self->_numberOfElements; i++) {
        switch (self->_elements[i]) {

        case NSMoveToBezierPathElement:
            p = *points++;
            [desc appendFormat: @"    %f %f moveto\n", p.x, p.y];
            break;

        case NSLineToBezierPathElement:
            p = *points++;
            [desc appendFormat: @"    %f %f lineto\n", p.x, p.y];
            break;

        case NSCurveToBezierPathElement: {
            CGPoint cp1 = *points++;
            CGPoint cp2 = *points++;
            CGPoint end = *points++;
            [desc appendFormat: @"    %f %f %f %f %f %f curveto\n", cp1.x,
                                cp1.y, cp2.x, cp2.y, end.x, end.y];
        } break;
        case NSBezierPathElementQuadraticCurveTo:
            [desc appendFormat: @"    %f %f %f %f quadcurveto\n", points[0].x, points[0].y, points[1].x, points[1].y];
            points += 2;
            break;
        case NSClosePathBezierPathElement:
            [desc appendFormat: @"    closepath\n"];
            break;
        }
    }
    return desc;
}

@end
