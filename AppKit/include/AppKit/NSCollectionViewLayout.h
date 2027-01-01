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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSCollectionView.h>
#import <Foundation/NSString.h>

typedef NSString *NSCollectionViewDecorationElementKind NS_SWIFT_BRIDGED_TYPEDEF;

APPKIT_EXPORT NSCollectionViewSupplementaryElementKind const
        NSCollectionElementKindInterItemGapIndicator;

typedef NS_ENUM(NSInteger, NSCollectionElementCategory) {
    NSCollectionElementCategoryItem,
    NSCollectionElementCategorySupplementaryView,
    NSCollectionElementCategoryDecorationView,
    NSCollectionElementCategoryInterItemGap,
};

typedef NS_ENUM(NSInteger, NSCollectionUpdateAction) {
    NSCollectionUpdateActionInsert,
    NSCollectionUpdateActionDelete,
    NSCollectionUpdateActionReload,
    NSCollectionUpdateActionMove,
    NSCollectionUpdateActionNone,
};

@class NSCollectionViewLayoutAttributes, NSCollectionViewLayoutInvalidationContext, NSCollectionViewUpdateItem, NSNib;

// The instance variables fill 8 of the 124 bytes Apple's legacy (i386) layout has
@interface NSCollectionViewLayout : NSObject <NSCoding> {
    NSCollectionView *_collectionView; // not retained: the collection view owns its layout
    NSMutableDictionary *_decorationViews;
    NS_LEGACY_IVAR_PAD(_NSCollectionViewLayoutReserved, 116)
}

@property(readonly, weak) NSCollectionView *collectionView;

- (void) invalidateLayout;
- (void) invalidateLayoutWithContext: (NSCollectionViewLayoutInvalidationContext *) context;

- (void) registerClass: (Class) viewClass forDecorationViewOfKind: (NSCollectionViewDecorationElementKind) elementKind;
- (void) registerNib: (NSNib *) nib forDecorationViewOfKind: (NSCollectionViewDecorationElementKind) elementKind;

@end

@interface NSCollectionViewLayout (NSSubclassingHooks)

@property(class, readonly) Class layoutAttributesClass;
@property(class, readonly) Class invalidationContextClass;

- (void) prepareLayout;
- (NSArray<__kindof NSCollectionViewLayoutAttributes *> *) layoutAttributesForElementsInRect: (NSRect) rect;
- (NSCollectionViewLayoutAttributes *) layoutAttributesForItemAtIndexPath: (NSIndexPath *) indexPath;
- (NSCollectionViewLayoutAttributes *) layoutAttributesForSupplementaryViewOfKind: (NSCollectionViewSupplementaryElementKind) elementKind
                                                                      atIndexPath: (NSIndexPath *) indexPath;
- (NSCollectionViewLayoutAttributes *) layoutAttributesForDecorationViewOfKind: (NSCollectionViewDecorationElementKind) elementKind
                                                                   atIndexPath: (NSIndexPath *) indexPath;
- (NSCollectionViewLayoutAttributes *) layoutAttributesForDropTargetAtPoint: (NSPoint) pointInCollectionView;
- (NSCollectionViewLayoutAttributes *) layoutAttributesForInterItemGapBeforeIndexPath: (NSIndexPath *) indexPath;

- (BOOL) shouldInvalidateLayoutForBoundsChange: (NSRect) newBounds;
- (NSCollectionViewLayoutInvalidationContext *) invalidationContextForBoundsChange: (NSRect) newBounds;

- (NSPoint) targetContentOffsetForProposedContentOffset: (NSPoint) proposedContentOffset;

- (BOOL) shouldInvalidateLayoutForPreferredLayoutAttributes: (NSCollectionViewLayoutAttributes *) preferredAttributes
                                    withOriginalAttributes: (NSCollectionViewLayoutAttributes *) originalAttributes;
- (NSCollectionViewLayoutInvalidationContext *) invalidationContextForPreferredLayoutAttributes: (NSCollectionViewLayoutAttributes *) preferredAttributes
                                                                        withOriginalAttributes: (NSCollectionViewLayoutAttributes *) originalAttributes;
- (NSPoint) targetContentOffsetForProposedContentOffset: (NSPoint) proposedContentOffset
                                  withScrollingVelocity: (NSPoint) velocity;
- (void) prepareForCollectionViewUpdates: (NSArray<NSCollectionViewUpdateItem *> *) updateItems;
- (void) finalizeCollectionViewUpdates;
- (void) prepareForAnimatedBoundsChange: (NSRect) oldBounds;
- (void) finalizeAnimatedBoundsChange;
- (void) prepareForTransitionFromLayout: (NSCollectionViewLayout *) oldLayout;
- (void) prepareForTransitionToLayout: (NSCollectionViewLayout *) newLayout;
- (void) finalizeLayoutTransition;
- (nullable NSCollectionViewLayoutAttributes *) initialLayoutAttributesForAppearingItemAtIndexPath: (NSIndexPath *) indexPath;
- (nullable NSCollectionViewLayoutAttributes *) finalLayoutAttributesForDisappearingItemAtIndexPath: (NSIndexPath *) indexPath;
- (nullable NSCollectionViewLayoutAttributes *) initialLayoutAttributesForAppearingSupplementaryElementOfKind: (NSCollectionViewSupplementaryElementKind) kind atIndexPath: (NSIndexPath *) indexPath;
- (nullable NSCollectionViewLayoutAttributes *) finalLayoutAttributesForDisappearingSupplementaryElementOfKind: (NSCollectionViewSupplementaryElementKind) kind atIndexPath: (NSIndexPath *) indexPath;
- (nullable NSCollectionViewLayoutAttributes *) initialLayoutAttributesForAppearingDecorationElementOfKind: (NSCollectionViewDecorationElementKind) kind atIndexPath: (NSIndexPath *) indexPath;
- (nullable NSCollectionViewLayoutAttributes *) finalLayoutAttributesForDisappearingDecorationElementOfKind: (NSCollectionViewDecorationElementKind) kind atIndexPath: (NSIndexPath *) indexPath;
- (NSSet<NSIndexPath *> *) indexPathsToInsertForSupplementaryViewOfKind: (NSCollectionViewSupplementaryElementKind) kind;
- (NSSet<NSIndexPath *> *) indexPathsToDeleteForSupplementaryViewOfKind: (NSCollectionViewSupplementaryElementKind) kind;
- (NSSet<NSIndexPath *> *) indexPathsToInsertForDecorationViewOfKind: (NSCollectionViewDecorationElementKind) kind;
- (NSSet<NSIndexPath *> *) indexPathsToDeleteForDecorationViewOfKind: (NSCollectionViewDecorationElementKind) kind;

@property(readonly) NSSize collectionViewContentSize;

@end


API_AVAILABLE(macos(10.11))
@interface NSCollectionViewUpdateItem : NSObject {
    @private
    NSIndexPath *_indexPathBeforeUpdate;
    NSIndexPath *_indexPathAfterUpdate;
    NSCollectionUpdateAction _updateAction;
    NS_LEGACY_IVAR_PAD(_NSCollectionViewUpdateItemReserved, 48)
}

@property(readonly, nullable) NSIndexPath *indexPathBeforeUpdate;
@property(readonly, nullable) NSIndexPath *indexPathAfterUpdate;
@property(readonly) NSCollectionUpdateAction updateAction;
@end

API_AVAILABLE(macos(10.11))
@interface NSCollectionViewTransitionLayout : NSCollectionViewLayout {
    @private
    NSCollectionViewLayout *_currentLayout;
    NSCollectionViewLayout *_nextLayout;
    CGFloat _transitionProgress;
    NSMutableDictionary *_animatedValues;
    NS_LEGACY_IVAR_PAD(_NSCollectionViewTransitionLayoutReserved, 64)
}

@property(readonly, retain) NSCollectionViewLayout *currentLayout;
@property(readonly, retain) NSCollectionViewLayout *nextLayout;
@property(nonatomic) CGFloat transitionProgress;

- (instancetype) initWithCurrentLayout: (NSCollectionViewLayout *) currentLayout
                            nextLayout: (NSCollectionViewLayout *) newLayout;
- (void) updateValue: (CGFloat) value forAnimatedKey: (NSString *) key;
- (CGFloat) valueForAnimatedKey: (NSString *) key;
@end

@class NSCollectionViewGridLayoutState;

API_AVAILABLE(macos(10.11))
@interface NSCollectionViewGridLayout : NSCollectionViewLayout {
    @private
    NSCollectionViewGridLayoutState *_gridState;
    NS_LEGACY_IVAR_PAD(_NSCollectionViewGridLayoutReserved, 136)
}
@property NSSize minimumItemSize;
@property NSSize maximumItemSize;
@property NSUInteger maximumNumberOfRows;
@property NSUInteger maximumNumberOfColumns;
@property CGFloat minimumInteritemSpacing;
@property CGFloat minimumLineSpacing;
@property NSEdgeInsets margins;
@property(copy) NSArray<NSColor *> *backgroundColors;
@end
