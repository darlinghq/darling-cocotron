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

#import "CARetire.h"
#import <QuartzCore/CAGradientLayer.h>
#import <math.h>
#import <objc/runtime.h>

// Declared in CoreGraphics/CoreGraphicsPrivate.h, which also pulls in IOKit headers.
extern void CGContextDrawConicGradient(CGContextRef context, CGGradientRef gradient,
                                       CGPoint center, CGFloat angle);

// Stored as associated objects rather than ivars to keep CAGradientLayer's
// instance layout unchanged across ABIs (including i386 fragile ABI).
static char gradientColorSpaceKey;
static char gradientInterpolationsKey;

NSString *const kCAGradientLayerAxial = @"axial";
NSString *const kCAGradientLayerRadial = @"radial";
NSString *const kCAGradientLayerConic = @"conic";

// SPI defined below, read when a layer is copied
@interface CAGradientLayer ()
- (CGColorSpaceRef) colorSpace;
- (NSArray *) interpolations;
@end

@implementation CAGradientLayer

- (void) _setGradientDefaults {
    NS_EXTRA(CAGradientLayer, self)->_startPoint = CGPointMake(0.5, 0);
    NS_EXTRA(CAGradientLayer, self)->_endPoint = CGPointMake(0.5, 1);
    NS_EXTRA(CAGradientLayer, self)->_type = [kCAGradientLayerAxial copy];
}

- init {
    self = [super init];
    if (self != nil)
        [self _setGradientDefaults];
    return self;
}

- initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    if (self != nil) {
        [self _setGradientDefaults];
        if ([layer isKindOfClass: [CAGradientLayer class]]) {
            CAGradientLayer *other = layer;

            NS_EXTRA(CAGradientLayer, self)->_colors = [NS_EXTRA(CAGradientLayer, other)->_colors copy];
            NS_EXTRA(CAGradientLayer, self)->_locations = [NS_EXTRA(CAGradientLayer, other)->_locations copy];
            NS_EXTRA(CAGradientLayer, self)->_startPoint = NS_EXTRA(CAGradientLayer, other)->_startPoint;
            NS_EXTRA(CAGradientLayer, self)->_endPoint = NS_EXTRA(CAGradientLayer, other)->_endPoint;
            [NS_EXTRA(CAGradientLayer, self)->_type release];
            NS_EXTRA(CAGradientLayer, self)->_type = [NS_EXTRA(CAGradientLayer, other)->_type copy];
            NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
            CGColorSpaceRef otherSpace = [other colorSpace];
            if (otherSpace != NULL)
                objc_setAssociatedObject(self, &gradientColorSpaceKey, (id) otherSpace, OBJC_ASSOCIATION_RETAIN);
            NSArray *otherInterpolations = [other interpolations];
            if (otherInterpolations != nil)
                objc_setAssociatedObject(self, &gradientInterpolationsKey, otherInterpolations, OBJC_ASSOCIATION_COPY);
            [pool drain];
        }
    }
    return self;
}

- (void) dealloc {
    [NS_EXTRA(CAGradientLayer, self)->_colors release];
    [NS_EXTRA(CAGradientLayer, self)->_locations release];
    [NS_EXTRA(CAGradientLayer, self)->_type release];
    [super dealloc];
}

- (NSArray *) colors {
    return NS_EXTRA(CAGradientLayer, self)->_colors;
}

- (void) setColors: (NSArray *) colors {
    colors = [colors copy];
    CAReplaceObject((id *) &NS_EXTRA(CAGradientLayer, self)->_colors, colors);
    [self setNeedsDisplay];
}

- (NSArray *) locations {
    return NS_EXTRA(CAGradientLayer, self)->_locations;
}

- (void) setLocations: (NSArray *) locations {
    locations = [locations copy];
    CAReplaceObject((id *) &NS_EXTRA(CAGradientLayer, self)->_locations, locations);
    [self setNeedsDisplay];
}

- (CGPoint) startPoint {
    return NS_EXTRA(CAGradientLayer, self)->_startPoint;
}

- (void) setStartPoint: (CGPoint) point {
    NS_EXTRA(CAGradientLayer, self)->_startPoint = point;
    [self setNeedsDisplay];
}

- (CGPoint) endPoint {
    return NS_EXTRA(CAGradientLayer, self)->_endPoint;
}

- (void) setEndPoint: (CGPoint) point {
    NS_EXTRA(CAGradientLayer, self)->_endPoint = point;
    [self setNeedsDisplay];
}

- (CAGradientLayerType) type {
    return NS_EXTRA(CAGradientLayer, self)->_type;
}

- (void) setType: (CAGradientLayerType) type {
    type = [type copy];
    CAReplaceObject((id *) &NS_EXTRA(CAGradientLayer, self)->_type, type);
    [self setNeedsDisplay];
}

- (BOOL) _drawsOwnContent {
    return YES;
}

- (BOOL) _roundsOwnContent {
    return YES;
}

// Draws axial, radial and conic gradients into the layer's bounds.
- (void) drawInContext: (CGContextRef) context {
    [super drawInContext: context];

    // Read once: another thread may set these while we draw.
    NSArray *colors = NS_EXTRA(CAGradientLayer, self)->_colors;
    NSArray *layerLocations = NS_EXTRA(CAGradientLayer, self)->_locations;
    NSString *type = NS_EXTRA(CAGradientLayer, self)->_type;
    CGPoint startPoint = NS_EXTRA(CAGradientLayer, self)->_startPoint;
    CGPoint endPoint = NS_EXTRA(CAGradientLayer, self)->_endPoint;

    NSUInteger count = [colors count];
    BOOL isAxial = [type isEqualToString: kCAGradientLayerAxial];
    BOOL isRadial = !isAxial && [type isEqualToString: kCAGradientLayerRadial];
    BOOL isConic = !isAxial && !isRadial && [type isEqualToString: kCAGradientLayerConic];

    if (count == 0 || (!isAxial && !isRadial && !isConic))
        return;

    CGRect bounds = [self bounds];
    CGPoint start = CGPointMake(bounds.origin.x + startPoint.x * bounds.size.width,
                                bounds.origin.y + startPoint.y * bounds.size.height);
    CGPoint end = CGPointMake(bounds.origin.x + endPoint.x * bounds.size.width,
                              bounds.origin.y + endPoint.y * bounds.size.height);

    CGFloat rx = 0;
    CGFloat ry = 0;
    CGFloat angle = 0;
    if (isRadial) {
        rx = fabs(end.x - start.x);
        ry = fabs(end.y - start.y);
        if (!isfinite(start.x) || !isfinite(start.y) || !isfinite(rx) || !isfinite(ry) || rx <= 0 || ry <= 0)
            return;
    } else if (isConic) {
        CGFloat dx = end.x - start.x;
        CGFloat dy = end.y - start.y;
        if (!isfinite(start.x) || !isfinite(start.y) || !isfinite(dx) || !isfinite(dy) || (dx == 0 && dy == 0))
            return;
        angle = atan2(dy, dx);
    }

    CGFloat locations[count];
    BOOL explicitLocations = [layerLocations count] == count;

    for (NSUInteger i = 0; i < count; i++) {
        if (explicitLocations)
            locations[i] = [[layerLocations objectAtIndex: i] doubleValue];
        else
            locations[i] = count == 1 ? 0 : (CGFloat) i / (count - 1);
    }

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColors(space, (CFArrayRef) colors, locations);

    CGColorSpaceRelease(space);
    if (gradient == NULL)
        return;

    // The area before the start point and after the end point takes the first and last color.
    CGContextSaveGState(context);
    CGContextClipToRect(context, bounds);
    if (isAxial) {
        CGContextDrawLinearGradient(context, gradient, start, end,
                                    kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    } else if (isRadial) {
        CGContextTranslateCTM(context, start.x, start.y);
        CGContextScaleCTM(context, rx, ry);
        CGContextDrawRadialGradient(context, gradient, CGPointZero, 0, CGPointZero, 1,
                                    kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    } else {
        // O2Paint_conicGradient sweeps +X toward +Y in user space, matching layer bounds coordinates.
        CGContextDrawConicGradient(context, gradient, start, angle);
    }
    CGContextRestoreGState(context);
    CGGradientRelease(gradient);
}

// Stored-only SPI properties; drawInContext: does not yet apply colorSpace
// or interpolations when rendering.
- (CGColorSpaceRef) colorSpace {
    return (CGColorSpaceRef) objc_getAssociatedObject(self, &gradientColorSpaceKey);
}

- (void) setColorSpace: (CGColorSpaceRef) space {
    objc_setAssociatedObject(self, &gradientColorSpaceKey, (id) space, OBJC_ASSOCIATION_RETAIN);
    [self setNeedsDisplay];
}

- (NSArray *) interpolations {
    return objc_getAssociatedObject(self, &gradientInterpolationsKey);
}

- (void) setInterpolations: (NSArray *) interpolations {
    objc_setAssociatedObject(self, &gradientInterpolationsKey, interpolations, OBJC_ASSOCIATION_COPY);
    [self setNeedsDisplay];
}

// Forward colorSpace KVC directly because CGColorSpaceRef is a pointer type
// that Foundation KVC method accessors do not box automatically.
- (id) valueForKey: (NSString *) key {
    if ([key isEqualToString: @"colorSpace"])
        return (id) [self colorSpace];
    return [super valueForKey: key];
}

- (void) setValue: (id) value forKey: (NSString *) key {
    if ([key isEqualToString: @"colorSpace"]) {
        [self setColorSpace: (CGColorSpaceRef) value];
        return;
    }
    [super setValue: value forKey: key];
}

@end
