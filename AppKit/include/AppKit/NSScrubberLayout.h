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

#pragma once

#import <Foundation/Foundation.h>
#import <AppKit/AppKitIvarLayout.h>

NS_ASSUME_NONNULL_BEGIN

// Public API: macOS 10.12.2. Declarations from the public NSScrubberLayout.h header. Defaults
// (alpha 1, zero frame, itemIndex -1 from -init) observed on macOS 26.1.
API_AVAILABLE(macos(10.12.2))
@interface NSScrubberLayoutAttributes : NSObject <NSCopying> {
    NSInteger _itemIndex;
    NSRect _frame;
    CGFloat _alpha;
}

@property NSInteger itemIndex;
@property NSRect frame;
@property CGFloat alpha;

+ (instancetype) layoutAttributesForItemAtIndex: (NSInteger) index;

@end

@class NSScrubber;
@class NSScrubberFlowLayoutState;

API_AVAILABLE(macos(10.12.2))
@interface NSScrubberLayout : NSObject <NSCoding> {
    @private
    NSScrubber *_scrubber;
    NS_LEGACY_IVAR_PAD(_NSScrubberLayoutReserved, 4)
}
@property(readonly, assign, nullable) NSScrubber *scrubber;
@property(readonly) NSRect visibleRect;
@property(readonly) NSSize scrubberContentSize;
@property(readonly) BOOL automaticallyMirrorsInRightToLeftLayout;
+ (Class) layoutAttributesClass;
- (void) prepareLayout;
- (void) invalidateLayout;
- (nullable NSScrubberLayoutAttributes *) layoutAttributesForItemAtIndex: (NSInteger) index;
- (NSSet<NSScrubberLayoutAttributes *> *) layoutAttributesForItemsInRect: (NSRect) rect;
- (BOOL) shouldInvalidateLayoutForChangeFromVisibleRect: (NSRect) fromRect toVisibleRect: (NSRect) toRect;
- (BOOL) shouldInvalidateLayoutForHighlightChange;
- (BOOL) shouldInvalidateLayoutForSelectionChange;
@end

API_AVAILABLE(macos(10.12.2))
@interface NSScrubberFlowLayout : NSScrubberLayout {
    @private
    NSScrubberFlowLayoutState *_flowState;
    NS_LEGACY_IVAR_PAD(_NSScrubberFlowLayoutReserved, 12)
}
@property NSSize itemSize;
@property CGFloat itemSpacing;
- (void) invalidateLayoutForItemsAtIndexes: (NSIndexSet *) indexes;
@end

API_AVAILABLE(macos(10.12.2))
@protocol NSScrubberFlowLayoutDelegate <NSObject>
@optional
- (NSSize) scrubber: (NSScrubber *) scrubber layout: (NSScrubberFlowLayout *) layout sizeForItemAtIndex: (NSInteger) index;
@end

API_AVAILABLE(macos(10.12.2))
@interface NSScrubberProportionalLayout : NSScrubberLayout {
    @private
    NSInteger _numberOfVisibleItems;
}
@property NSInteger numberOfVisibleItems;
- (instancetype) initWithNumberOfVisibleItems: (NSInteger) numberOfVisibleItems;
@end

NS_ASSUME_NONNULL_END
