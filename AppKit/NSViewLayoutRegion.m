/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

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

#import <AppKit/NSViewLayoutRegion.h>

// NSView.m
@interface NSView (NSViewLayoutRegionGeometry)
- (NSEdgeInsets) _marginsInsideSafeArea;
- (NSRect) _rectInsideInsets: (NSEdgeInsets) insets;
@end

@implementation NSViewLayoutRegion

+ (NSViewLayoutRegion *) safeAreaLayoutRegionWithCornerAdaptation: (NSViewLayoutRegionAdaptivityAxis) adaptivityAxis {
    return [[[self alloc] init] autorelease];
}

+ (NSViewLayoutRegion *) marginsLayoutRegionWithCornerAdaptation: (NSViewLayoutRegionAdaptivityAxis) adaptivityAxis {
    NSViewLayoutRegion *region = [[[self alloc] init] autorelease];
    region->_isMargins = YES;
    return region;
}

- (BOOL) _isMargins {
    return _isMargins;
}

@end

@implementation NSView (LayoutRegions)

- (NSLayoutGuide *) layoutGuideForLayoutRegion: (NSViewLayoutRegion *) layoutRegion {
    return [layoutRegion _isMargins] ? [self layoutMarginsGuide] : [self safeAreaLayoutGuide];
}

- (NSEdgeInsets) edgeInsetsForLayoutRegion: (NSViewLayoutRegion *) layoutRegion {
    NSEdgeInsets insets = [self safeAreaInsets];
    if ([layoutRegion _isMargins]) {
        NSEdgeInsets margins = [self _marginsInsideSafeArea];
        insets.top += margins.top;
        insets.left += margins.left;
        insets.bottom += margins.bottom;
        insets.right += margins.right;
    }
    return insets;
}

- (NSRect) rectForLayoutRegion: (NSViewLayoutRegion *) layoutRegion {
    return [self _rectInsideInsets: [self edgeInsetsForLayoutRegion: layoutRegion]];
}

@end
