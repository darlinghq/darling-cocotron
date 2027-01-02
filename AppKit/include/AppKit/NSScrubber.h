/*
 * This file is part of Darling.
 *
 * Copyright (C) 2023 Darling Developers
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

#import <AppKit/NSView.h>
#import <AppKit/AppKitIvarLayout.h>

typedef NS_ENUM(NSInteger, NSScrubberMode) {
    NSScrubberModeFixed = 0,
    NSScrubberModeFree,
};

typedef NS_ENUM(NSInteger, NSScrubberAlignment) {
    NSScrubberAlignmentNone = 0,
    NSScrubberAlignmentLeading,
    NSScrubberAlignmentTrailing,
    NSScrubberAlignmentCenter,
};

#import <AppKit/NSScrubberLayout.h>

@class NSColor, NSScrubber, NSScrubberItemView, NSScrubberSelectionStyle, NSScrubberArrangedView, NSNib;
@class NSScrubberState;

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.12.2))
@protocol NSScrubberDataSource <NSObject>
- (NSInteger) numberOfItemsForScrubber: (NSScrubber *) scrubber;
- (__kindof NSScrubberItemView *) scrubber: (NSScrubber *) scrubber viewForItemAtIndex: (NSInteger) index;
@end

API_AVAILABLE(macos(10.12.2))
@protocol NSScrubberDelegate <NSObject>
@optional
- (void) scrubber: (NSScrubber *) scrubber didSelectItemAtIndex: (NSInteger) selectedIndex;
- (void) scrubber: (NSScrubber *) scrubber didHighlightItemAtIndex: (NSInteger) highlightedIndex;
- (void) scrubber: (NSScrubber *) scrubber didChangeVisibleRange: (NSRange) visibleRange;
- (void) didBeginInteractingWithScrubber: (NSScrubber *) scrubber;
- (void) didFinishInteractingWithScrubber: (NSScrubber *) scrubber;
- (void) didCancelInteractingWithScrubber: (NSScrubber *) scrubber;
@end

API_AVAILABLE(macos(10.12.2))
@interface NSScrubber : NSView {
    @private
    NSScrubberState *_scrubberState;
    NS_LEGACY_IVAR_PAD(_NSScrubberReserved, 88)
}

@property(weak, nullable) id<NSScrubberDataSource> dataSource;
@property(weak, nullable) id<NSScrubberDelegate> delegate;
@property(retain) NSScrubberLayout *scrubberLayout;
@property(readonly) NSInteger numberOfItems;
@property(nullable, copy) NSColor *backgroundColor;
@property(nullable, retain) NSView *backgroundView;
@property(nullable, retain) NSScrubberSelectionStyle *selectionBackgroundStyle;
@property(nullable, retain) NSScrubberSelectionStyle *selectionOverlayStyle;
@property BOOL floatsSelectionViews;
@property BOOL showsArrowButtons;
@property BOOL showsAdditionalContentIndicators;
@property NSScrubberMode mode;
@property(getter=isContinuous) BOOL continuous;
@property NSScrubberAlignment itemAlignment;
@property NSInteger selectedIndex;
@property(readonly) NSInteger highlightedIndex;

- (void) registerClass: (nullable Class) itemViewClass forItemIdentifier: (NSUserInterfaceItemIdentifier) identifier;
- (void) registerNib: (nullable NSNib *) nib forItemIdentifier: (NSUserInterfaceItemIdentifier) identifier;
- (nullable __kindof NSScrubberItemView *) makeItemWithIdentifier: (NSUserInterfaceItemIdentifier) identifier owner: (nullable id) owner;
- (nullable __kindof NSScrubberItemView *) itemViewForItemAtIndex: (NSInteger) index;
- (void) reloadData;
- (void) insertItemsAtIndexes: (NSIndexSet *) indexes;
- (void) removeItemsAtIndexes: (NSIndexSet *) indexes;
- (void) reloadItemsAtIndexes: (NSIndexSet *) indexes;
- (void) moveItemAtIndex: (NSInteger) oldIndex toIndex: (NSInteger) newIndex;
#if __BLOCKS__
- (void) performSequentialBatchUpdates: (void (^)(void)) updateBlock;
#endif
- (void) scrollItemAtIndex: (NSInteger) index toAlignment: (NSScrubberAlignment) alignment;
@end

API_AVAILABLE(macos(10.12.2))
@interface NSScrubberSelectionStyle : NSObject <NSCoding>
+ (NSScrubberSelectionStyle *) outlineOverlayStyle;
+ (NSScrubberSelectionStyle *) roundedBackgroundStyle;
- (NSScrubberArrangedView *) makeSelectionView;
@end

NS_ASSUME_NONNULL_END
