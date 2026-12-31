/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import "CABackdropLayer.h"
#import "CAFilter.h"
#import "CALayerInternal.h"
#include <math.h>

@implementation CABackdropLayer

NS_EXTRA_SYNTHESIZE_ASSIGN(CABackdropLayer, windowServerAware, _windowServerAware, BOOL, windowServerAware, setWindowServerAware:)
NS_EXTRA_SYNTHESIZE_ASSIGN(CABackdropLayer, scale, _scale, CGFloat, scale, setScale:)
NS_EXTRA_SYNTHESIZE_ASSIGN(CABackdropLayer, allowsInPlaceFiltering, _allowsInPlaceFiltering, BOOL, allowsInPlaceFiltering, setAllowsInPlaceFiltering:)
NS_EXTRA_SYNTHESIZE_COPY(CABackdropLayer, groupName, _groupName, NSString *, groupName, setGroupName:)

// windowServerAware starts as NO, and initWithLayer: does not take it from
// the layer copied: observed on macOS 26.7.3 and 10.14.4 (black-box, through
// the property and KVC). Set here because the i386 extra storage is not
// zeroed. Test: tests/quartzcore-backdrop-layer-presentation-modifier.m
- init {
    self = [super init];
    if (self != nil) {
        NS_EXTRA(CABackdropLayer, self)->_windowServerAware = NO;
        NS_EXTRA(CABackdropLayer, self)->_scale = 1.0;
        NS_EXTRA(CABackdropLayer, self)->_allowsInPlaceFiltering = NO;
        NS_EXTRA(CABackdropLayer, self)->_groupName = nil;
        NS_EXTRA(CABackdropLayer, self)->_darlingFallbackColor = NULL;
        NS_EXTRA(CABackdropLayer, self)->_darlingFillsSuperlayerBounds = NO;
    }
    return self;
}

- initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    if (self != nil) {
        // Like -[CALayer initWithLayer:], the copy starts in the default state.
        NS_EXTRA(CABackdropLayer, self)->_windowServerAware = NO;
        NS_EXTRA(CABackdropLayer, self)->_scale = 1.0;
        NS_EXTRA(CABackdropLayer, self)->_allowsInPlaceFiltering = NO;
        NS_EXTRA(CABackdropLayer, self)->_groupName = nil;
        NS_EXTRA(CABackdropLayer, self)->_darlingFallbackColor = NULL;
        NS_EXTRA(CABackdropLayer, self)->_darlingFillsSuperlayerBounds = NO;
        if ([layer isKindOfClass: [CABackdropLayer class]]) {
            NS_EXTRA(CABackdropLayer, self)->_darlingFallbackColor =
                    CGColorRetain([layer darlingFallbackColor]);
            NS_EXTRA(CABackdropLayer, self)->_darlingFillsSuperlayerBounds = [layer darlingFillsSuperlayerBounds];
        }
    }
    return self;
}

- (CGColorRef) darlingFallbackColor {
    return NS_EXTRA(CABackdropLayer, self)->_darlingFallbackColor;
}

- (void) setDarlingFallbackColor: (CGColorRef) color {
    CGColorRef *stored = &NS_EXTRA(CABackdropLayer, self)->_darlingFallbackColor;
    if (*stored == color)
        return;
    CGColorRetain(color);
    CGColorRelease(*stored);
    *stored = color;
    [self _startContextTimer];
}

- (BOOL) darlingFillsSuperlayerBounds {
    return NS_EXTRA(CABackdropLayer, self)->_darlingFillsSuperlayerBounds;
}

- (void) setDarlingFillsSuperlayerBounds: (BOOL) value {
    if (NS_EXTRA(CABackdropLayer, self)->_darlingFillsSuperlayerBounds != value) {
        NS_EXTRA(CABackdropLayer, self)->_darlingFillsSuperlayerBounds = value;
        [self _startContextTimer];
    }
}

- (CGFloat) _darlingBlurRadius {
    for (id object in self.backgroundFilters) {
        if (![object isKindOfClass: [CAFilter class]])
            continue;
        CAFilter *filter = object;
        if (![filter isEnabled] || ![filter.type isEqualToString: kCAFilterGaussianBlur])
            continue;
        id input = [filter valueForKey: kCAFilterInputRadius];
        if ([input isKindOfClass: [NSNumber class]]) {
            CGFloat radius = [input doubleValue];
            return radius > 0 && isfinite(radius) ? radius : 0;
        }
    }
    return 0;
}

- (CGFloat) _darlingSaturation {
    for (id object in self.backgroundFilters) {
        if (![object isKindOfClass: [CAFilter class]])
            continue;
        CAFilter *filter = object;
        if (![filter isEnabled] || ![filter.type isEqualToString: kCAFilterColorSaturate])
            continue;
        id input = [filter valueForKey: kCAFilterInputAmount];
        if ([input isKindOfClass: [NSNumber class]]) {
            CGFloat amount = [input doubleValue];
            return amount >= 0 && isfinite(amount) ? amount : 1;
        }
    }
    return 1;
}

- (BOOL) _darlingReplacesSuperlayerBackground {
    CGColorRef parent = self.superlayer.backgroundColor;
    CGColorRef fallback = self.darlingFallbackColor;
    return self.darlingFillsSuperlayerBounds && parent != NULL && fallback != NULL &&
           CGColorEqualToColor(parent, fallback);
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(CABackdropLayer, self)) {
        [NS_EXTRA(CABackdropLayer, self)->_groupName release];
        CGColorRelease(NS_EXTRA(CABackdropLayer, self)->_darlingFallbackColor);
    }
    NS_EXTRA_FREE(CABackdropLayer, self);
    [super dealloc];
}

@end
