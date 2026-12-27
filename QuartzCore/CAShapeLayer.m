/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <QuartzCore/CAShapeLayer.h>
#import "CAKeyedCoding.h"
#import "CALayerInternal.h"
#import "CAPathSegments.h"

NSString *const kCAFillRuleNonZero = @"non-zero";
NSString *const kCAFillRuleEvenOdd = @"even-odd";
NSString *const kCALineJoinMiter = @"miter";
NSString *const kCALineJoinRound = @"round";
NSString *const kCALineJoinBevel = @"bevel";
NSString *const kCALineCapButt = @"butt";
NSString *const kCALineCapRound = @"round";
NSString *const kCALineCapSquare = @"square";

static void replaceColor(CGColorRef *slot, CGColorRef value) {
    if (*slot == value)
        return;
    if (value)
        CGColorRetain(value);
    if (*slot)
        CGColorRelease(*slot);
    *slot = value;
}

@implementation CAShapeLayer

- (void) _setShapeDefaults {
    NS_EXTRA(CAShapeLayer, self)->_fillColor = CGColorCreateGenericRGB(0, 0, 0, 1);
    NS_EXTRA(CAShapeLayer, self)->_fillRule = [kCAFillRuleNonZero copy];
    NS_EXTRA(CAShapeLayer, self)->_strokeEnd = 1;
    NS_EXTRA(CAShapeLayer, self)->_lineWidth = 1;
    NS_EXTRA(CAShapeLayer, self)->_miterLimit = 10;
    NS_EXTRA(CAShapeLayer, self)->_lineCap = [kCALineCapButt copy];
    NS_EXTRA(CAShapeLayer, self)->_lineJoin = [kCALineJoinMiter copy];
    NS_EXTRA(CALayer, self)->_needsDisplay = YES;
}

- init {
    self = [super init];
    if (self != nil)
        [self _setShapeDefaults];
    return self;
}

// Keys are written only when they differ from the defaults.
- (void) _encodeAttributes: (CAArchiveWriter *) w {
    [super _encodeAttributes: w];
    if (NS_EXTRA(CAShapeLayer, self)->_path != NULL)
        [w encodePath: NS_EXTRA(CAShapeLayer, self)->_path forKey: @"path"];
    if (NS_EXTRA(CAShapeLayer, self)->_fillColor != NULL && !(CGColorGetNumberOfComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor) == 4 &&
                                CGColorGetComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor)[0] == 0 &&
                                CGColorGetComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor)[1] == 0 &&
                                CGColorGetComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor)[2] == 0 &&
                                CGColorGetComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor)[3] == 1))
        [w encodeColor: NS_EXTRA(CAShapeLayer, self)->_fillColor forKey: @"fillColor"];
    if (![NS_EXTRA(CAShapeLayer, self)->_fillRule isEqualToString: kCAFillRuleNonZero])
        [w encodeObject: NS_EXTRA(CAShapeLayer, self)->_fillRule forKey: @"fillRule"];
    if (NS_EXTRA(CAShapeLayer, self)->_strokeColor != NULL)
        [w encodeColor: NS_EXTRA(CAShapeLayer, self)->_strokeColor forKey: @"strokeColor"];
    if (NS_EXTRA(CAShapeLayer, self)->_strokeStart != 0)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_strokeStart forKey: @"strokeStart"];
    if (NS_EXTRA(CAShapeLayer, self)->_strokeEnd != 1)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_strokeEnd forKey: @"strokeEnd"];
    if (NS_EXTRA(CAShapeLayer, self)->_lineWidth != 1)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_lineWidth forKey: @"lineWidth"];
    if (NS_EXTRA(CAShapeLayer, self)->_miterLimit != 10)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_miterLimit forKey: @"miterLimit"];
    if (![NS_EXTRA(CAShapeLayer, self)->_lineCap isEqualToString: kCALineCapButt])
        [w encodeObject: NS_EXTRA(CAShapeLayer, self)->_lineCap forKey: @"lineCap"];
    if (![NS_EXTRA(CAShapeLayer, self)->_lineJoin isEqualToString: kCALineJoinMiter])
        [w encodeObject: NS_EXTRA(CAShapeLayer, self)->_lineJoin forKey: @"lineJoin"];
    if (NS_EXTRA(CAShapeLayer, self)->_lineDashPhase != 0)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_lineDashPhase forKey: @"lineDashPhase"];
    if (NS_EXTRA(CAShapeLayer, self)->_lineDashPattern != nil)
        [w encodeArray: NS_EXTRA(CAShapeLayer, self)->_lineDashPattern forKey: @"lineDashPattern"];
}

- (void) _decodeAttributes: (CAArchiveReader *) r {
    [self _setShapeDefaults];
    [super _decodeAttributes: r];
    CGPathRef path = [r copyPathForKey: @"path"];
    if (path != NULL) {
        [self setPath: path];
        CGPathRelease(path);
    }
    CGColorRef color = [r copyColorForKey: @"fillColor"];
    if (color != NULL) {
        [self setFillColor: color];
        CGColorRelease(color);
    }
    color = [r copyColorForKey: @"strokeColor"];
    if (color != NULL) {
        [self setStrokeColor: color];
        CGColorRelease(color);
    }
    NSString *string = [r decodeStringForKey: @"fillRule"];
    if (string != nil)
        [self setFillRule: string];
    string = [r decodeStringForKey: @"lineCap"];
    if (string != nil)
        [self setLineCap: string];
    string = [r decodeStringForKey: @"lineJoin"];
    if (string != nil)
        [self setLineJoin: string];
    double real;
    if ([r decodeDouble: &real forKey: @"strokeStart"])
        NS_EXTRA(CAShapeLayer, self)->_strokeStart = real;
    if ([r decodeDouble: &real forKey: @"strokeEnd"])
        NS_EXTRA(CAShapeLayer, self)->_strokeEnd = real;
    if ([r decodeDouble: &real forKey: @"lineWidth"])
        NS_EXTRA(CAShapeLayer, self)->_lineWidth = real;
    if ([r decodeDouble: &real forKey: @"miterLimit"])
        NS_EXTRA(CAShapeLayer, self)->_miterLimit = real;
    if ([r decodeDouble: &real forKey: @"lineDashPhase"])
        NS_EXTRA(CAShapeLayer, self)->_lineDashPhase = real;
    NSArray *pattern = [r decodeArrayForKey: @"lineDashPattern"];
    if (pattern != nil)
        [self setLineDashPattern: pattern];
}

- initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    if (self == nil)
        return nil;
    [self _setShapeDefaults];
    if ([self _isPresentationCopyOf: layer]) {
        CAShapeLayer *other = layer;
        [self setPath: [other path]];
        [self setFillColor: [other fillColor]];
        [self setFillRule: [other fillRule]];
        [self setStrokeColor: [other strokeColor]];
        [self setStrokeStart: [other strokeStart]];
        [self setStrokeEnd: [other strokeEnd]];
        [self setLineWidth: [other lineWidth]];
        [self setMiterLimit: [other miterLimit]];
        [self setLineCap: [other lineCap]];
        [self setLineJoin: [other lineJoin]];
        [self setLineDashPhase: [other lineDashPhase]];
        [self setLineDashPattern: [other lineDashPattern]];
        NS_EXTRA(CAShapeLayer, self)->_visibleHint = NS_EXTRA(CAShapeLayer, other)->_visibleHint;
        NS_EXTRA(CAShapeLayer, self)->_hasVisibleHint = NS_EXTRA(CAShapeLayer, other)->_hasVisibleHint;
    }
    return self;
}

+ (BOOL) _redrawsForAnimationOfKey: (NSString *) key {
    static NSString *const keys[] = {@"path", @"fillColor", @"strokeColor", @"strokeStart", @"strokeEnd",
                                     @"lineWidth", @"miterLimit", @"lineDashPhase"};

    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++)
        if ([key isEqualToString: keys[i]])
            return YES;
    return [super _redrawsForAnimationOfKey: key];
}

- (void) _takeAnimatedValuesOf: (CALayer *) layer atTime: (CFTimeInterval) time {
    CAShapeLayer *model = (CAShapeLayer *) layer;

    [self setPath: _CALayerAnimatedPath(model, @"path", [model path], time)];
    [self setFillColor: _CALayerAnimatedColor(model, @"fillColor", [model fillColor], time)];
    [self setStrokeColor: _CALayerAnimatedColor(model, @"strokeColor", [model strokeColor], time)];
    [self setStrokeStart: _CALayerAnimatedNumber(model, @"strokeStart", [model strokeStart], time)];
    [self setStrokeEnd: _CALayerAnimatedNumber(model, @"strokeEnd", [model strokeEnd], time)];
    [self setLineWidth: _CALayerAnimatedNumber(model, @"lineWidth", [model lineWidth], time)];
    [self setMiterLimit: _CALayerAnimatedNumber(model, @"miterLimit", [model miterLimit], time)];
    [self setLineDashPhase: _CALayerAnimatedNumber(model, @"lineDashPhase", [model lineDashPhase], time)];
}

- (void) _setAnimatedExtent: (CGRect) extent {
    NS_EXTRA(CAShapeLayer, self)->_animatedExtent = extent;
}

- (void) dealloc {
    if (NS_EXTRA(CAShapeLayer, self)->_path)
        CGPathRelease(NS_EXTRA(CAShapeLayer, self)->_path);
    if (NS_EXTRA(CAShapeLayer, self)->_fillColor)
        CGColorRelease(NS_EXTRA(CAShapeLayer, self)->_fillColor);
    if (NS_EXTRA(CAShapeLayer, self)->_strokeColor)
        CGColorRelease(NS_EXTRA(CAShapeLayer, self)->_strokeColor);
    [NS_EXTRA(CAShapeLayer, self)->_fillRule release];
    [NS_EXTRA(CAShapeLayer, self)->_lineCap release];
    [NS_EXTRA(CAShapeLayer, self)->_lineJoin release];
    [NS_EXTRA(CAShapeLayer, self)->_lineDashPattern release];
    [super dealloc];
}

- (CGPathRef) path {
    return NS_EXTRA(CAShapeLayer, self)->_path;
}

- (void) setPath: (CGPathRef) path {
    CGPathRef copy = path ? CGPathCreateCopy(path) : NULL;
    if (NS_EXTRA(CAShapeLayer, self)->_path)
        CGPathRelease(NS_EXTRA(CAShapeLayer, self)->_path);
    NS_EXTRA(CAShapeLayer, self)->_path = copy;
    [self setNeedsDisplay];
}

- (CGColorRef) fillColor {
    return NS_EXTRA(CAShapeLayer, self)->_fillColor;
}

- (void) setFillColor: (CGColorRef) color {
    replaceColor(&NS_EXTRA(CAShapeLayer, self)->_fillColor, color);
    [self setNeedsDisplay];
}

- (NSString *) fillRule {
    return NS_EXTRA(CAShapeLayer, self)->_fillRule;
}

- (void) setFillRule: (NSString *) rule {
    rule = [rule copy];
    [NS_EXTRA(CAShapeLayer, self)->_fillRule release];
    NS_EXTRA(CAShapeLayer, self)->_fillRule = rule;
    [self setNeedsDisplay];
}

- (CGColorRef) strokeColor {
    return NS_EXTRA(CAShapeLayer, self)->_strokeColor;
}

- (void) setStrokeColor: (CGColorRef) color {
    replaceColor(&NS_EXTRA(CAShapeLayer, self)->_strokeColor, color);
    [self setNeedsDisplay];
}

- (CGFloat) strokeStart {
    return NS_EXTRA(CAShapeLayer, self)->_strokeStart;
}

- (void) setStrokeStart: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_strokeStart = value;
    [self setNeedsDisplay];
}

- (CGFloat) strokeEnd {
    return NS_EXTRA(CAShapeLayer, self)->_strokeEnd;
}

- (void) setStrokeEnd: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_strokeEnd = value;
    [self setNeedsDisplay];
}

- (CGFloat) lineWidth {
    return NS_EXTRA(CAShapeLayer, self)->_lineWidth;
}

- (void) setLineWidth: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_lineWidth = value;
    [self setNeedsDisplay];
}

- (CGFloat) miterLimit {
    return NS_EXTRA(CAShapeLayer, self)->_miterLimit;
}

- (void) setMiterLimit: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_miterLimit = value;
    [self setNeedsDisplay];
}

- (NSString *) lineCap {
    return NS_EXTRA(CAShapeLayer, self)->_lineCap;
}

- (void) setLineCap: (NSString *) cap {
    cap = [cap copy];
    [NS_EXTRA(CAShapeLayer, self)->_lineCap release];
    NS_EXTRA(CAShapeLayer, self)->_lineCap = cap;
    [self setNeedsDisplay];
}

- (NSString *) lineJoin {
    return NS_EXTRA(CAShapeLayer, self)->_lineJoin;
}

- (void) setLineJoin: (NSString *) join {
    join = [join copy];
    [NS_EXTRA(CAShapeLayer, self)->_lineJoin release];
    NS_EXTRA(CAShapeLayer, self)->_lineJoin = join;
    [self setNeedsDisplay];
}

- (CGFloat) lineDashPhase {
    return NS_EXTRA(CAShapeLayer, self)->_lineDashPhase;
}

- (void) setLineDashPhase: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_lineDashPhase = value;
    [self setNeedsDisplay];
}

- (NSArray *) lineDashPattern {
    return NS_EXTRA(CAShapeLayer, self)->_lineDashPattern;
}

- (void) setLineDashPattern: (NSArray *) pattern {
    pattern = [pattern copy];
    [NS_EXTRA(CAShapeLayer, self)->_lineDashPattern release];
    NS_EXTRA(CAShapeLayer, self)->_lineDashPattern = pattern;
    [self setNeedsDisplay];
}

- (BOOL) _drawsOwnContent {
    return YES;
}

// QUIRK: a negative lineWidth strokes like a width of 1 (see the same quirk in
// O2ContextSetLineWidth for the evidence: black-box observation on macOS 26.7.3, tier 2, of
// CAShapeLayer and CGContext rendering), so the stroke still takes room in the layer's extent.
// Test: quartzcore-shape-layer-negative-line-width (a quirk test)
static CGFloat strokeWidthOf(CGFloat lineWidth) {
    return lineWidth < 0 ? 1 : lineWidth;
}

// A shape layer is not clipped to its bounds (only masksToBounds clips it):
// the path is drawn wherever it lies in the layer's coordinates, so a layer
// with empty bounds still shows its path. The extent is the path's bounding
// box, widened for the stroke, on whole pixels.
- (CGRect) _contentsExtent {
    if (NS_EXTRA(CALayer, self)->_showsAnimation)
        return NS_EXTRA(CAShapeLayer, self)->_animatedExtent;
    CGPathRef path = NS_EXTRA(CAShapeLayer, self)->_path;
    if (path == NULL || CGPathIsEmpty(path))
        return CGRectZero;
    CGRect box = CGPathGetBoundingBox(path);
    if (CGRectIsNull(box))
        return CGRectZero;

    CGFloat width = strokeWidthOf(NS_EXTRA(CAShapeLayer, self)->_lineWidth);
    if (NS_EXTRA(CAShapeLayer, self)->_strokeColor != NULL && width > 0) {
        // A miter join reaches up to miterLimit times the half width from the vertex.
        CGFloat reach = width / 2;
        if ([NS_EXTRA(CAShapeLayer, self)->_lineJoin isEqualToString: kCALineJoinMiter])
            reach *= MAX(NS_EXTRA(CAShapeLayer, self)->_miterLimit, 1);
        else if ([NS_EXTRA(CAShapeLayer, self)->_lineCap isEqualToString: kCALineCapSquare])
            reach *= M_SQRT2;
        box = CGRectInset(box, -reach, -reach);
    }

    // Content is made for the part that shows, when the renderer told. Without
    // that, an extent beyond what a bitmap can reasonably be is cut to the
    // part around the path's centre.
    CGFloat limit = 8192;
    CGRect part = box;
    if (NS_EXTRA(CAShapeLayer, self)->_hasVisibleHint)
        part = CGRectIntersection(box, NS_EXTRA(CAShapeLayer, self)->_visibleHint);
    else if (box.size.width > limit || box.size.height > limit)
        part = CGRectIntersection(box, CGRectMake(CGRectGetMidX(box) - limit / 2, CGRectGetMidY(box) - limit / 2, limit, limit));
    if (CGRectIsNull(part) || CGRectIsEmpty(part))
        return CGRectZero;
    if (part.size.width > limit || part.size.height > limit)
        part = CGRectIntersection(part, CGRectMake(CGRectGetMidX(part) - limit / 2, CGRectGetMidY(part) - limit / 2, limit, limit));

    CGFloat minX = floor(CGRectGetMinX(part));
    CGFloat minY = floor(CGRectGetMinY(part));
    return CGRectMake(minX, minY, ceil(CGRectGetMaxX(part)) - minX, ceil(CGRectGetMaxY(part)) - minY);
}

// The renderer says which part of the layer shows. Content is made for that
// part, grown by half its size on each side so that a small pan or zoom does
// not redraw it, and again when the visible part leaves what was made.
- (void) _setVisibleRectHint: (CGRect) rect {
    if (CGRectIsNull(rect) || CGRectIsInfinite(rect) || CGRectIsEmpty(rect)) {
        if (NS_EXTRA(CAShapeLayer, self)->_hasVisibleHint) {
            NS_EXTRA(CAShapeLayer, self)->_hasVisibleHint = NO;
            [self setNeedsDisplay];
        }
        return;
    }
    if (NS_EXTRA(CAShapeLayer, self)->_hasVisibleHint &&
        CGRectContainsRect(NS_EXTRA(CAShapeLayer, self)->_visibleHint, rect))
        return;
    NS_EXTRA(CAShapeLayer, self)->_visibleHint =
            CGRectInset(rect, -MAX(rect.size.width, 64) / 2, -MAX(rect.size.height, 64) / 2);
    NS_EXTRA(CAShapeLayer, self)->_hasVisibleHint = YES;
    [self setNeedsDisplay];
}

// The path is in layer coordinates. Fill first, then stroke on top.
- (void) drawInContext: (CGContextRef) context {
    [super drawInContext: context];

    if (NS_EXTRA(CAShapeLayer, self)->_path == NULL)
        return;

    CGContextSaveGState(context);

    if (NS_EXTRA(CAShapeLayer, self)->_fillColor != NULL) {
        CGContextAddPath(context, NS_EXTRA(CAShapeLayer, self)->_path);
        CGContextSetFillColorWithColor(context, NS_EXTRA(CAShapeLayer, self)->_fillColor);
        if ([NS_EXTRA(CAShapeLayer, self)->_fillRule isEqualToString: kCAFillRuleEvenOdd])
            CGContextEOFillPath(context);
        else
            CGContextFillPath(context);
    }

    CGFloat start = MAX(NS_EXTRA(CAShapeLayer, self)->_strokeStart, 0);
    CGFloat end = MIN(NS_EXTRA(CAShapeLayer, self)->_strokeEnd, 1);
    if (NS_EXTRA(CAShapeLayer, self)->_strokeColor != NULL && strokeWidthOf(NS_EXTRA(CAShapeLayer, self)->_lineWidth) > 0 &&
        end > start) {
        CGLineCap cap = kCGLineCapButt;
        if ([NS_EXTRA(CAShapeLayer, self)->_lineCap isEqualToString: kCALineCapRound])
            cap = kCGLineCapRound;
        else if ([NS_EXTRA(CAShapeLayer, self)->_lineCap isEqualToString: kCALineCapSquare])
            cap = kCGLineCapSquare;

        CGLineJoin join = kCGLineJoinMiter;
        if ([NS_EXTRA(CAShapeLayer, self)->_lineJoin isEqualToString: kCALineJoinRound])
            join = kCGLineJoinRound;
        else if ([NS_EXTRA(CAShapeLayer, self)->_lineJoin isEqualToString: kCALineJoinBevel])
            join = kCGLineJoinBevel;

        if (start > 0 || end < 1) {
            CGPathRef range = CAPathCreateRange(NS_EXTRA(CAShapeLayer, self)->_path, start, end);
            if (range != NULL)
                CGContextAddPath(context, range);
            CGPathRelease(range);
        } else {
            CGContextAddPath(context, NS_EXTRA(CAShapeLayer, self)->_path);
        }
        CGContextSetStrokeColorWithColor(context, NS_EXTRA(CAShapeLayer, self)->_strokeColor);
        CGContextSetLineWidth(context, strokeWidthOf(NS_EXTRA(CAShapeLayer, self)->_lineWidth));
        CGContextSetMiterLimit(context, NS_EXTRA(CAShapeLayer, self)->_miterLimit);
        CGContextSetLineCap(context, cap);
        CGContextSetLineJoin(context, join);

        NSUInteger count = [NS_EXTRA(CAShapeLayer, self)->_lineDashPattern count];
        if (count > 0) {
            CGFloat lengths[count];
            for (NSUInteger i = 0; i < count; i++)
                lengths[i] = [[NS_EXTRA(CAShapeLayer, self)->_lineDashPattern objectAtIndex: i] doubleValue];
            CGContextSetLineDash(context, NS_EXTRA(CAShapeLayer, self)->_lineDashPhase, lengths, count);
        }

        CGContextStrokePath(context);
    }

    CGContextRestoreGState(context);
}

@end
