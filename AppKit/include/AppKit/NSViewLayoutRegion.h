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

#import <AppKit/NSView.h>

typedef NS_ENUM(NSInteger, NSViewLayoutRegionAdaptivityAxis) {
    NSViewLayoutRegionAdaptivityAxisNone = 0,
    NSViewLayoutRegionAdaptivityAxisHorizontal = 1,
    NSViewLayoutRegionAdaptivityAxisVertical = 2,
} API_AVAILABLE(macos(26.0));

NS_ASSUME_NONNULL_BEGIN

// The part of a view inside its safe area or its margins. Nothing here covers a corner of a window, so a region that makes
// room for the corners along an axis is the same as one that does not.
API_AVAILABLE(macos(26.0))
@interface NSViewLayoutRegion : NSObject {
  @private
    BOOL _isMargins;
}

+ (NSViewLayoutRegion *) safeAreaLayoutRegionWithCornerAdaptation: (NSViewLayoutRegionAdaptivityAxis) adaptivityAxis;
+ (NSViewLayoutRegion *) marginsLayoutRegionWithCornerAdaptation: (NSViewLayoutRegionAdaptivityAxis) adaptivityAxis;

@end

@interface NSView (LayoutRegions)
- (NSLayoutGuide *) layoutGuideForLayoutRegion: (NSViewLayoutRegion *) layoutRegion API_AVAILABLE(macos(26.0));
- (NSEdgeInsets) edgeInsetsForLayoutRegion: (NSViewLayoutRegion *) layoutRegion API_AVAILABLE(macos(26.0));
- (NSRect) rectForLayoutRegion: (NSViewLayoutRegion *) layoutRegion API_AVAILABLE(macos(26.0));
@end

NS_ASSUME_NONNULL_END
