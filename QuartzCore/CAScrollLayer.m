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

#import <QuartzCore/CAScrollLayer.h>
#import <objc/runtime.h>

NSString *const kCAScrollNone = @"none";
NSString *const kCAScrollVertically = @"vertically";
NSString *const kCAScrollHorizontally = @"horizontally";
NSString *const kCAScrollBoth = @"both";

// The origin that shows [low, low + length] in a range of size visible that starts at origin, moved as little as
// possible; the start of something longer than the range wins
static CGFloat originToShow(CGFloat origin, CGFloat visible, CGFloat low, CGFloat length) {
    if (low < origin)
        return low;
    if (low + length > origin + visible)
        return MIN(low + length - visible, low);
    return origin;
}

// The mode is kept outside the instance: a CAScrollLayer is no larger than a CALayer for the subclasses compiled
// against the 32-bit layout
static char CAScrollLayerModeKey;

@implementation CAScrollLayer

- (NSString *) scrollMode {
    return objc_getAssociatedObject(self, &CAScrollLayerModeKey) ?: kCAScrollBoth;
}

- (void) setScrollMode: (NSString *) mode {
    objc_setAssociatedObject(self, &CAScrollLayerModeKey, mode, OBJC_ASSOCIATION_COPY);
}

- (instancetype) initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    if (self != nil && [layer isKindOfClass: [CAScrollLayer class]])
        [self setScrollMode: [layer scrollMode]];
    return self;
}

// Scrolling moves the origin of the bounds, in the axes the mode allows, and is not limited by the sublayers
// (observed on macOS 26.7.3)
- (void) scrollToPoint: (CGPoint) point {
    CGRect bounds = [self bounds];
    NSString *mode = [self scrollMode];

    if ([mode isEqualToString: kCAScrollBoth] || [mode isEqualToString: kCAScrollHorizontally])
        bounds.origin.x = point.x;
    if ([mode isEqualToString: kCAScrollBoth] || [mode isEqualToString: kCAScrollVertically])
        bounds.origin.y = point.y;
    [self setBounds: bounds];
}

- (void) scrollToRect: (CGRect) rect {
    CGRect bounds = [self bounds];

    [self scrollToPoint: CGPointMake(originToShow(bounds.origin.x, bounds.size.width, rect.origin.x, rect.size.width),
                                     originToShow(bounds.origin.y, bounds.size.height, rect.origin.y,
                                                  rect.size.height))];
}

@end

@implementation CALayer (CALayerScrolling)

// The receiver or its closest ancestor that scrolls
- (CAScrollLayer *) _enclosingScrollLayer {
    CALayer *layer = self;

    while (layer != nil && ![layer isKindOfClass: [CAScrollLayer class]])
        layer = [layer superlayer];
    return (CAScrollLayer *) layer;
}

- (void) scrollPoint: (CGPoint) point {
    CAScrollLayer *scroller = [self _enclosingScrollLayer];

    [scroller scrollToPoint: [self convertPoint: point toLayer: scroller]];
}

- (void) scrollRectToVisible: (CGRect) rect {
    CAScrollLayer *scroller = [self _enclosingScrollLayer];

    [scroller scrollToRect: [self convertRect: rect toLayer: scroller]];
}

@end
