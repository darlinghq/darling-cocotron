/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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
/*
 * -[CALayer renderInContext:]: the layer tree drawn with Core Graphics, in the
 * receiver's own coordinates.  Animations, filters and 3D transforms are left
 * out.
 */
#import "CARetire.h"
#import <Foundation/NSAutoreleasePool.h>
#import "CALayerInternal.h"
#import "CABackdropLayer.h"
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CATextLayer.h>
#import <math.h>

// A path around rect with the masked corners rounded.
static void addRoundedRect(CGContextRef context, CGRect rect, CGFloat radius,
                           CACornerMask corners) {
    radius = fmin(radius, fmin(rect.size.width, rect.size.height) / 2);
    if (radius <= 0) {
        CGContextAddRect(context, rect);
        return;
    }
    CGFloat minX = CGRectGetMinX(rect), maxX = CGRectGetMaxX(rect);
    CGFloat minY = CGRectGetMinY(rect), maxY = CGRectGetMaxY(rect);
    CGFloat r00 = (corners & kCALayerMinXMinYCorner) ? radius : 0;
    CGFloat r10 = (corners & kCALayerMaxXMinYCorner) ? radius : 0;
    CGFloat r01 = (corners & kCALayerMinXMaxYCorner) ? radius : 0;
    CGFloat r11 = (corners & kCALayerMaxXMaxYCorner) ? radius : 0;
    CGContextMoveToPoint(context, minX + r00, minY);
    CGContextAddArcToPoint(context, maxX, minY, maxX, maxY, r10);
    CGContextAddArcToPoint(context, maxX, maxY, minX, maxY, r11);
    CGContextAddArcToPoint(context, minX, maxY, minX, minY, r01);
    CGContextAddArcToPoint(context, minX, minY, maxX, minY, r00);
    CGContextClosePath(context);
}

// Where contents of size go in bounds, after contentsGravity.  "Top" is the
// smaller y in flipped geometry.
static CGRect contentsRectForGravity(NSString *gravity, CGRect bounds,
                                     CGSize size, BOOL flipped) {
    if (size.width <= 0 || size.height <= 0 ||
        [gravity isEqualToString: kCAGravityResize])
        return bounds;
    if ([gravity isEqualToString: kCAGravityResizeAspect] ||
        [gravity isEqualToString: kCAGravityResizeAspectFill]) {
        CGFloat horizontal = bounds.size.width / size.width;
        CGFloat vertical = bounds.size.height / size.height;
        CGFloat scale = [gravity isEqualToString: kCAGravityResizeAspect]
                                ? fmin(horizontal, vertical)
                                : fmax(horizontal, vertical);
        size.width *= scale;
        size.height *= scale;
    }
    CGRect result = CGRectMake(CGRectGetMidX(bounds) - size.width / 2,
                               CGRectGetMidY(bounds) - size.height / 2,
                               size.width, size.height);
    if ([gravity isEqualToString: kCAGravityLeft] ||
        [gravity isEqualToString: kCAGravityTopLeft] ||
        [gravity isEqualToString: kCAGravityBottomLeft])
        result.origin.x = bounds.origin.x;
    if ([gravity isEqualToString: kCAGravityRight] ||
        [gravity isEqualToString: kCAGravityTopRight] ||
        [gravity isEqualToString: kCAGravityBottomRight])
        result.origin.x = CGRectGetMaxX(bounds) - size.width;
    BOOL top = [gravity isEqualToString: kCAGravityTop] ||
               [gravity isEqualToString: kCAGravityTopLeft] ||
               [gravity isEqualToString: kCAGravityTopRight];
    BOOL bottom = [gravity isEqualToString: kCAGravityBottom] ||
                  [gravity isEqualToString: kCAGravityBottomLeft] ||
                  [gravity isEqualToString: kCAGravityBottomRight];
    if (top || bottom)
        result.origin.y = (top == flipped) ? bounds.origin.y
                                           : CGRectGetMaxY(bounds) - size.height;
    return result;
}

@implementation CALayer (CALayerRender)

// Whether the contents image is drawn mirrored in y. In a tree with a
// geometryFlipped layer this follows the geometry, as on macOS 26.7.3: the image
// is mirrored when the layer's content is flipped, whatever the context's
// transform. In a tree without one, the image is upright on the output whatever
// way the context's y axis points (UIKit renders such trees into flipped
// contexts).
- (BOOL) _mirrorsContentsInContext: (CGContextRef) context {
    for (CALayer *layer = self; layer != nil; layer = [layer superlayer])
        if ([layer isGeometryFlipped])
            return [self contentsAreFlipped];
    CGAffineTransform ctm = CGContextGetCTM(context);
    return ctm.a * ctm.d - ctm.b * ctm.c < 0;
}

// QUIRK: a layer that draws its own content shows the values of its properties here, not those of
// its animations. Not documented. Evidence: black-box observation on macOS 26 (tier 2).
// Test: tests/quartzcore-layer-presentation-values.m
- (void) _renderContentsInContext: (CGContextRef) context {
    BOOL animated = NS_EXTRA(CALayer, self)->_showsAnimation &&
                    ([self _drawsOwnContent] || ([self isKindOfClass: [CATextLayer class]] &&
                                                 ![[self delegate] respondsToSelector: @selector(displayLayer:)]));
    if (!animated) {
        [self _renderContents: [self contents] inContext: context];
        return;
    }
    CGFloat scale;
    CGImageRef image = [self _newImageOf: self extent: [self _contentsExtent] scale: &scale];
    // -_renderContents:inContext: sizes the image by these, not by the ones of the contents.
    CGFloat reducedScale = NS_EXTRA(CALayer, self)->_reducedScale;
    NS_EXTRA(CALayer, self)->_reducedScale = scale < NS_EXTRA(CALayer, self)->_contentsScale ? scale : 0;
    [self _renderContents: (id) image inContext: context];
    NS_EXTRA(CALayer, self)->_reducedScale = reducedScale;
    CGImageRelease(image);
}

- (void) _renderContents: (id) contents inContext: (CGContextRef) context {
    if (contents == nil ||
        CFGetTypeID((CFTypeRef) contents) != CGImageGetTypeID())
        return;
    CGImageRef image = (CGImageRef) contents;
    CGRect unit = [self contentsRect];
    if (!CGRectEqualToRect(unit, CGRectMake(0, 0, 1, 1))) {
        CGRect crop = CGRectMake(
                unit.origin.x * CGImageGetWidth(image),
                unit.origin.y * CGImageGetHeight(image),
                unit.size.width * CGImageGetWidth(image),
                unit.size.height * CGImageGetHeight(image));
        image = CGImageCreateWithImageInRect(image, CGRectIntegral(crop));
        if (image == NULL)
            return;
    } else {
        CGImageRetain(image);
    }
    CGFloat scale = [self _pixelsPerPoint];
    CGRect rect = contentsRectForGravity(
            [self contentsGravity], [self bounds],
            CGSizeMake(CGImageGetWidth(image) / scale,
                       CGImageGetHeight(image) / scale),
            [self contentsAreFlipped]);
    // A layer that draws outside or inside its bounds (a shape layer's path) made
    // its contents for that extent, so they go there, as in CARenderer.
    CGRect extent = [self _contentsExtent];
    if (!CGRectIsEmpty(extent) && !CGRectEqualToRect(extent, [self bounds]))
        rect = extent;
    CGContextSaveGState(context);
    if ([self _mirrorsContentsInContext: context]) {
        CGContextTranslateCTM(context, 0, CGRectGetMinY(rect) + CGRectGetMaxY(rect));
        CGContextScaleCTM(context, 1, -1);
    }
    CGContextDrawImage(context, rect, image);
    CGContextRestoreGState(context);
    CGImageRelease(image);
}

// Draws a sublayer or the mask of a layer whose coordinates are current.
static void renderSublayer(CALayer *child, CGPoint anchor, CGAffineTransform sublayers, CGContextRef context) {
    CGRect childBounds = [child bounds];
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, anchor.x, anchor.y);
    CGContextConcatCTM(context, sublayers);
    CGContextTranslateCTM(context, -anchor.x, -anchor.y);
    CGContextTranslateCTM(context, [child position].x, [child position].y);
    CGContextConcatCTM(context, [child affineTransform]);
    CGContextTranslateCTM(context,
                          -childBounds.size.width * [child anchorPoint].x,
                          -childBounds.size.height * [child anchorPoint].y);
    if ([child isGeometryFlipped]) {
        CGContextTranslateCTM(context, 0, childBounds.size.height);
        CGContextScaleCTM(context, 1, -1);
    }
    CGContextTranslateCTM(context, -childBounds.origin.x,
                          -childBounds.origin.y);
    [child renderInContext: context];
    CGContextRestoreGState(context);
}

// Sets the layer's shadow in the context.
// QUIRK: the offset and the radius follow the transforms from the layer up to
// the one that is rendered, but not the transform the context came with, and
// shadowPath is ignored. Not documented. Evidence: black-box observation on
// macOS 26.7.3 (tier 2).
// Test: tests/quartzcore-render-in-context-shadow.m (the scenes of flipped,
// turned and scaled layers and contexts, and "shadowPath").
- (void) _setShadowInContext: (CGContextRef) context
                       color: (CGColorRef) shadowColor
                        base: (CGAffineTransform) base
{
    CGAffineTransform tree = CGAffineTransformConcat(
            CGContextGetCTM(context), CGAffineTransformInvert(base));
    CGSize offset = CGSizeApplyAffineTransform([self shadowOffset], tree);
    CGFloat scale = sqrt(fabs(tree.a * tree.d - tree.b * tree.c));
    CGColorRef color = CGColorCreateCopyWithAlpha(
            shadowColor, CGColorGetAlpha(shadowColor) * [self shadowOpacity]);
    // The radius is the standard deviation of the blur, half of the context's.
    CGContextSetShadowWithColor(context, offset,
                                2 * [self shadowRadius] * scale, color);
    CGColorRelease(color);
}

// The context that the thread renders layers into, and its transform for the
// layer that was asked to render.
static __thread struct {
    CGContextRef context;
    CGAffineTransform base;
} rendering;

- (void) renderInContext: (CGContextRef) context {
    if (context == NULL || [self isHidden] || [self opacity] <= 0)
        return;
    if (rendering.context == context) {
        [self _renderLayerInContext: context];
        return;
    }

    __typeof__(rendering) outer = rendering;
    rendering.context = context;
    rendering.base = CGContextGetCTM(context);
    // Drawing can raise, and a later context can have the same address.
    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [self _renderLayerInContext: context];
        [pool drain];
    } @finally {
        CAFrameEnd(frame);
        rendering = outer;
    }
}

- (void) _renderLayerInContext: (CGContextRef) context {
    [self layoutIfNeeded];
    [self displayIfNeeded];

    CGRect bounds = [self bounds];
    CGFloat radius = [self _renderedCornerRadius];
    CACornerMask corners = [self maskedCorners];

    CGContextSaveGState(context);
    CALayer *mask = [self mask];
    // Read once: another thread may set it while we draw.
    CGColorRef shadowColor = [self shadowColor];
    BOOL shadowed = [self shadowOpacity] > 0 && shadowColor != NULL;
    BOOL grouped = [self opacity] < 1 || mask != nil || shadowed;
    if (grouped) {
        CGContextSetAlpha(context, [self opacity]);
        if (shadowed) {
            // masksToBounds also clips the layer's own shadow.
            if ([self masksToBounds]) {
                CGContextBeginPath(context);
                addRoundedRect(context, bounds, radius, corners);
                CGContextClip(context);
            }
            [self _setShadowInContext: context color: shadowColor base: rendering.base];
        }
        CGContextBeginTransparencyLayer(context, NULL);
    }

    CGColorRef background = [self backgroundColor];
    if ([self isKindOfClass: [CABackdropLayer class]]) {
        // A CGContext capture has only the material's fallback color. A
        // full-surface decoration may already have that color on its parent.
        CABackdropLayer *backdrop = (CABackdropLayer *) self;
        if ([backdrop _darlingReplacesSuperlayerBackground])
            background = NULL;
        else if ([backdrop _darlingBlurRadius] > 0 && backdrop.darlingFallbackColor != NULL)
            background = backdrop.darlingFallbackColor;
    }
    if (background != NULL) {
        CGContextSaveGState(context);
        CGContextSetFillColorWithColor(context, background);
        CGContextBeginPath(context);
        addRoundedRect(context, bounds, radius, corners);
        CGContextFillPath(context);
        CGContextRestoreGState(context);
    }

    CGContextSaveGState(context);
    if ([self _clipsContents]) {
        CGContextBeginPath(context);
        addRoundedRect(context, bounds, radius, corners);
        CGContextClip(context);
    }
    if ([self _roundsOwnContent]) {
        CGContextSaveGState(context);
        CGContextBeginPath(context);
        addRoundedRect(context, bounds, radius, corners);
        CGContextClip(context);
        [self _renderContentsInContext: context];
        CGContextRestoreGState(context);
    } else {
        [self _renderContentsInContext: context];
    }

    // The sublayerTransform applies about the anchor point.
    CGPoint anchor = CGPointMake(
            bounds.origin.x + bounds.size.width * [self anchorPoint].x,
            bounds.origin.y + bounds.size.height * [self anchorPoint].y);
    CGAffineTransform sublayers =
            CATransform3DGetAffineTransform([self sublayerTransform]);
    for (CALayer *child in [self sublayers])
        renderSublayer(child, anchor, sublayers, context);
    CGContextRestoreGState(context);

    // The border is drawn above the sublayers.
    CGFloat border = [self borderWidth];
    if (border > 0 && [self borderColor] != NULL) {
        CGContextSetStrokeColorWithColor(context, [self borderColor]);
        CGContextSetLineWidth(context, border);
        CGContextBeginPath(context);
        addRoundedRect(context, CGRectInset(bounds, border / 2, border / 2),
                       radius - border / 2, corners);
        CGContextStrokePath(context);
    }

    if (mask != nil) {
        // QUIRK: the sublayer transform moves the mask, see -[CARenderer _renderLayerNow:...].
        CGContextSetBlendMode(context, kCGBlendModeDestinationIn);
        CGContextBeginTransparencyLayer(context, NULL);
        renderSublayer(mask, anchor, sublayers, context);
        CGContextEndTransparencyLayer(context);
    }

    if (grouped)
        CGContextEndTransparencyLayer(context);
    CGContextRestoreGState(context);
}

@end
