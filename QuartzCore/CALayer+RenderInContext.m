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
/* -renderInContext: draws the layer and its sublayers with CoreGraphics, in
 * the layer's own coordinates: background, contents, border, then sublayers.
 * Masks, filters, shadows, 3D transforms (only the affine part is used),
 * sublayerTransform and contentsCenter stretching are not drawn. */
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CAMediaTimingFunction.h>

static void addRoundedRect(CGContextRef context, CGRect rect, CGFloat radius) {
    radius = MAX(0, MIN(radius, MIN(rect.size.width, rect.size.height) / 2));
    if (radius == 0) {
        CGContextAddRect(context, rect);
        return;
    }
    CGFloat minX = CGRectGetMinX(rect), maxX = CGRectGetMaxX(rect);
    CGFloat minY = CGRectGetMinY(rect), maxY = CGRectGetMaxY(rect);
    CGContextMoveToPoint(context, minX + radius, minY);
    CGContextAddArcToPoint(context, maxX, minY, maxX, maxY, radius);
    CGContextAddArcToPoint(context, maxX, maxY, minX, maxY, radius);
    CGContextAddArcToPoint(context, minX, maxY, minX, minY, radius);
    CGContextAddArcToPoint(context, minX, minY, maxX, minY, radius);
    CGContextClosePath(context);
}

// Where contents of the given size go in the bounds, in layer coordinates
// (top is the larger y).
static CGRect contentsFrame(NSString *gravity, CGRect bounds, CGSize size) {
    if ([gravity isEqualToString: kCAGravityResize] || size.width <= 0 || size.height <= 0)
        return bounds;
    if ([gravity isEqualToString: kCAGravityResizeAspect] ||
        [gravity isEqualToString: kCAGravityResizeAspectFill]) {
        CGFloat x = bounds.size.width / size.width, y = bounds.size.height / size.height;
        CGFloat scale = [gravity isEqualToString: kCAGravityResizeAspect] ? MIN(x, y) : MAX(x, y);
        size = CGSizeMake(size.width * scale, size.height * scale);
    }
    CGFloat x = CGRectGetMidX(bounds) - size.width / 2;
    CGFloat y = CGRectGetMidY(bounds) - size.height / 2;
    if ([gravity isEqualToString: kCAGravityLeft] || [gravity isEqualToString: kCAGravityTopLeft] ||
        [gravity isEqualToString: kCAGravityBottomLeft])
        x = CGRectGetMinX(bounds);
    if ([gravity isEqualToString: kCAGravityRight] || [gravity isEqualToString: kCAGravityTopRight] ||
        [gravity isEqualToString: kCAGravityBottomRight])
        x = CGRectGetMaxX(bounds) - size.width;
    if ([gravity isEqualToString: kCAGravityTop] || [gravity isEqualToString: kCAGravityTopLeft] ||
        [gravity isEqualToString: kCAGravityTopRight])
        y = CGRectGetMaxY(bounds) - size.height;
    if ([gravity isEqualToString: kCAGravityBottom] || [gravity isEqualToString: kCAGravityBottomLeft] ||
        [gravity isEqualToString: kCAGravityBottomRight])
        y = CGRectGetMinY(bounds);
    return CGRectMake(x, y, size.width, size.height);
}

static void renderContents(CALayer *layer, CGContextRef context) {
    id contents = [layer contents];
    if (contents == nil || CFGetTypeID((CFTypeRef) contents) != CGImageGetTypeID())
        return;

    CGImageRef image = (CGImageRef) contents;
    CGRect unit = [layer contentsRect];
    CGImageRef part = NULL;
    if (!CGRectEqualToRect(unit, CGRectMake(0, 0, 1, 1))) {
        part = CGImageCreateWithImageInRect(image, CGRectMake(
                unit.origin.x * CGImageGetWidth(image), unit.origin.y * CGImageGetHeight(image),
                unit.size.width * CGImageGetWidth(image), unit.size.height * CGImageGetHeight(image)));
        if (part == NULL)
            return;
        image = part;
    }

    CGFloat scale = [layer contentsScale] > 0 ? [layer contentsScale] : 1;
    CGRect frame = contentsFrame([layer contentsGravity], [layer bounds],
            CGSizeMake(CGImageGetWidth(image) / scale, CGImageGetHeight(image) / scale));
    CGContextSaveGState(context);
    // A flipped layer's context has y pointing down; images stay upright.
    if ([layer contentsAreFlipped]) {
        CGContextTranslateCTM(context, 0, CGRectGetMinY(frame) + CGRectGetMaxY(frame));
        CGContextScaleCTM(context, 1, -1);
    }
    CGContextDrawImage(context, frame, image);
    CGContextRestoreGState(context);
    if (part != NULL)
        CGImageRelease(part);
}

static void renderLayer(CALayer *layer, CGContextRef context, CGFloat alpha) {
    [layer displayIfNeeded];

    CGRect bounds = [layer bounds];
    CGFloat radius = [layer cornerRadius];

    CGContextSaveGState(context);
    CGContextSetAlpha(context, alpha);
    if ([layer backgroundColor] != NULL) {
        CGContextSetFillColorWithColor(context, [layer backgroundColor]);
        CGContextBeginPath(context);
        addRoundedRect(context, bounds, radius);
        CGContextFillPath(context);
    }

    CGContextSaveGState(context);
    if ([layer masksToBounds]) {
        CGContextBeginPath(context);
        addRoundedRect(context, bounds, radius);
        CGContextClip(context);
    }
    renderContents(layer, context);

    // Sublayers back to front: by zPosition, else in array order.
    NSArray *sublayers = [[layer sublayers] sortedArrayWithOptions: NSSortStable
            usingComparator: ^NSComparisonResult(CALayer *a, CALayer *b) {
                if ([a zPosition] == [b zPosition])
                    return NSOrderedSame;
                return [a zPosition] < [b zPosition] ? NSOrderedAscending : NSOrderedDescending;
            }];
    for (CALayer *sublayer in sublayers) {
        if ([sublayer isHidden] || [sublayer opacity] <= 0)
            continue;
        CGRect inner = [sublayer bounds];
        CGPoint anchor = [sublayer anchorPoint];
        CGPoint position = [sublayer position];
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, position.x, position.y);
        CGContextConcatCTM(context, [sublayer affineTransform]);
        CGContextTranslateCTM(context, -inner.origin.x - anchor.x * inner.size.width,
                -inner.origin.y - anchor.y * inner.size.height);
        if ([sublayer isGeometryFlipped]) {
            CGContextTranslateCTM(context, 0, CGRectGetMinY(inner) + CGRectGetMaxY(inner));
            CGContextScaleCTM(context, 1, -1);
        }
        renderLayer(sublayer, context, alpha * [sublayer opacity]);
        CGContextRestoreGState(context);
    }
    CGContextRestoreGState(context);

    CGFloat width = [layer borderWidth];
    if (width > 0 && [layer borderColor] != NULL) {
        CGContextSetStrokeColorWithColor(context, [layer borderColor]);
        CGContextSetLineWidth(context, width);
        CGContextBeginPath(context);
        addRoundedRect(context, CGRectInset(bounds, width / 2, width / 2), radius - width / 2);
        CGContextStrokePath(context);
    }
    CGContextRestoreGState(context);
}

@implementation CALayer (RenderInContext)

- (void) renderInContext: (CGContextRef) context {
    if (context == NULL)
        return;
    [self layoutIfNeeded];
    // The receiver's own position, transform and hidden state do not apply.
    renderLayer(self, context, [self opacity]);
}

@end
