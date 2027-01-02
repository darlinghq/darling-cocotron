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
#import <AppKit/NSFont.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSObject.h>

@class NSAffineTransform;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, NSBezierPathElement) {
    NSBezierPathElementMoveTo,
    NSBezierPathElementLineTo,
    NSBezierPathElementCurveTo,
    NSBezierPathElementClosePath,
    NSBezierPathElementCubicCurveTo = NSBezierPathElementCurveTo,
    NSBezierPathElementQuadraticCurveTo = 4,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSMoveToBezierPathElement = NSBezierPathElementMoveTo,
    NSLineToBezierPathElement = NSBezierPathElementLineTo,
    NSCurveToBezierPathElement = NSBezierPathElementCurveTo,
    NSClosePathBezierPathElement = NSBezierPathElementClosePath,
};

typedef NS_ENUM(NSUInteger, NSLineJoinStyle) {
    NSLineJoinStyleMiter,
    NSLineJoinStyleRound,
    NSLineJoinStyleBevel,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSMiterLineJoinStyle = NSLineJoinStyleMiter,
    NSRoundLineJoinStyle = NSLineJoinStyleRound,
    NSBevelLineJoinStyle = NSLineJoinStyleBevel,
};

typedef NS_ENUM(NSUInteger, NSLineCapStyle) {
    NSLineCapStyleButt,
    NSLineCapStyleRound,
    NSLineCapStyleSquare,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSButtLineCapStyle = NSLineCapStyleButt,
    NSRoundLineCapStyle = NSLineCapStyleRound,
    NSSquareLineCapStyle = NSLineCapStyleSquare,
};

typedef NS_ENUM(NSUInteger, NSWindingRule) {
    NSWindingRuleNonZero,
    NSWindingRuleEvenOdd,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSNonZeroWindingRule = NSWindingRuleNonZero,
    NSEvenOddWindingRule = NSWindingRuleEvenOdd,
};

@interface NSBezierPath : NSObject <NSCopying, NSSecureCoding> {
    NSUInteger _capacityOfElements;
    NSUInteger _numberOfElements;
    NSUInteger _capacityOfPoints;
    NSUInteger _numberOfPoints;
    uint8_t *_elements;
    CGPoint *_points;

    CGFloat _lineWidth;
    CGFloat _miterLimit;
    CGFloat _flatness;
    NSWindingRule _windingRule;
    NSLineCapStyle _lineCapStyle;
    NSLineJoinStyle _lineJoinStyle;
    int _dashCount;
    CGFloat *_dashes;
    CGFloat _dashPhase;
    unsigned _cachesPath : 1;
    unsigned _lineWidthIsDefault : 1;
    unsigned _miterLimitIsDefault : 1;
    unsigned _flatnessIsDefault : 1;
    unsigned _windingRuleIsDefault : 1;
    unsigned _lineCapStyleIsDefault : 1;
    unsigned _lineJoinStyleIsDefault : 1;
    NS_LEGACY_IVAR_PAD(_NSBezierPathReserved, 20)
}

+ (NSBezierPath *) bezierPath;
+ (NSBezierPath *) bezierPathWithOvalInRect: (NSRect) rect;
+ (NSBezierPath *) bezierPathWithRect: (NSRect) rect;
+ (NSBezierPath *) bezierPathWithRoundedRect: (NSRect) rect
                                     xRadius: (CGFloat) xRadius
                                     yRadius: (CGFloat) yRadius;

@property(class) CGFloat defaultLineWidth;
@property(class) CGFloat defaultMiterLimit;
@property(class) CGFloat defaultFlatness;
@property(class) NSWindingRule defaultWindingRule;
@property(class) NSLineCapStyle defaultLineCapStyle;
@property(class) NSLineJoinStyle defaultLineJoinStyle;


+ (void) fillRect: (NSRect) rect;
+ (void) strokeRect: (NSRect) rect;
+ (void) strokeLineFromPoint: (NSPoint) point toPoint: (NSPoint) point;
+ (void) drawPackedGlyphs: (const char *) packed atPoint: (NSPoint) point;
+ (void) clipRect: (NSRect) rect;

@property(nonatomic) CGFloat lineWidth;
@property(nonatomic) CGFloat miterLimit;
@property(nonatomic) CGFloat flatness;
@property(nonatomic) NSWindingRule windingRule;
@property(nonatomic) NSLineCapStyle lineCapStyle;
@property(nonatomic) NSLineJoinStyle lineJoinStyle;

- (void) getLineDash: (nullable CGFloat *) dashes
               count: (null_unspecified NSInteger *) count
               phase: (nullable CGFloat *) phase;

@property(nonatomic) BOOL cachesBezierPath;

- (NSInteger) elementCount;
// The path as a CGPath; setting it replaces the elements
@property CGPathRef CGPath;

- (NSBezierPathElement) elementAtIndex: (NSInteger) index;
- (NSBezierPathElement) elementAtIndex: (NSInteger) index
                      associatedPoints: (null_unspecified NSPoint *) points;

- (void) setLineDash: (nullable const CGFloat *) dashes
               count: (NSInteger) count
               phase: (CGFloat) phase;

- (BOOL) isEmpty;
- (NSRect) bounds;
- (NSRect) controlPointBounds;
- (BOOL) containsPoint: (NSPoint) point;
- (NSPoint) currentPoint;

- (void) moveToPoint: (NSPoint) point;
- (void) lineToPoint: (NSPoint) point;
- (void) curveToPoint: (NSPoint) point
        controlPoint1: (NSPoint) cp1
        controlPoint2: (NSPoint) cp2;
- (void) curveToPoint: (NSPoint) point controlPoint: (NSPoint) controlPoint;
- (void) relativeCurveToPoint: (NSPoint) point controlPoint: (NSPoint) controlPoint;
- (void) closePath;
- (void) relativeMoveToPoint: (NSPoint) point;
- (void) relativeLineToPoint: (NSPoint) point;
- (void) relativeCurveToPoint: (NSPoint) point
                controlPoint1: (NSPoint) cp1
                controlPoint2: (NSPoint) cp2;

- (void) appendBezierPathWithPoints: (null_unspecified NSPoint *) points count: (NSInteger) count;
- (void) appendBezierPathWithRect: (NSRect) rect;
- (void) appendBezierPathWithOvalInRect: (NSRect) rect;
- (void) appendBezierPathWithArcFromPoint: (NSPoint) point
                                  toPoint: (NSPoint) toPoint
                                   radius: (CGFloat) radius;
- (void) appendBezierPathWithRoundedRect: (NSRect) rect
                                 xRadius: (CGFloat) radius
                                 yRadius: (CGFloat) yRadius;
- (void) appendBezierPathWithArcWithCenter: (NSPoint) center
                                    radius: (CGFloat) radius
                                startAngle: (CGFloat) startAngle
                                  endAngle: (CGFloat) endAngle;
- (void) appendBezierPathWithArcWithCenter: (NSPoint) center
                                    radius: (CGFloat) radius
                                startAngle: (CGFloat) startAngle
                                  endAngle: (CGFloat) endAngle
                                 clockwise: (BOOL) clockwise;
- (void) appendBezierPathWithCGGlyph: (CGGlyph) glyph inFont: (NSFont *) font API_AVAILABLE(macos(10.13));
- (void) appendBezierPathWithCGGlyphs: (const CGGlyph * _Nullable) glyphs count: (NSInteger) count
                               inFont: (NSFont *) font API_AVAILABLE(macos(10.13));
- (void) appendBezierPathWithGlyph: (NSGlyph) glyph inFont: (NSFont *) font;
- (void) appendBezierPathWithGlyphs: (NSGlyph *) glyphs
                              count: (NSInteger) count
                             inFont: (NSFont *) font;
- (void) appendBezierPathWithPackedGlyphs: (const char *) packed;
- (void) appendBezierPath: (NSBezierPath *) other;

- (void) transformUsingAffineTransform: (NSAffineTransform *) matrix;
- (void) removeAllPoints;
- (void) setAssociatedPoints: (null_unspecified NSPoint *) points atIndex: (NSInteger) index;

- (NSBezierPath *) bezierPathByFlatteningPath;
- (NSBezierPath *) bezierPathByReversingPath;

- (void) stroke;
- (void) fill;

- (void) addClip;
- (void) setClip;

@end

NS_ASSUME_NONNULL_END
