/*
 * Public NSGridView interface.
 *
 * Copyright (c) 2026 Darling Developers
 *
 * This file is part of Darling.
 */
#import <AppKit/NSView.h>
#import <Foundation/NSRange.h>

@class NSLayoutConstraint;
@class NSGridView, NSGridRow, NSGridColumn, NSGridCell;

typedef NS_ENUM(NSInteger, NSGridCellPlacement) {
	NSGridCellPlacementInherited = 0,
	NSGridCellPlacementNone,
	NSGridCellPlacementLeading,
	NSGridCellPlacementTop = NSGridCellPlacementLeading,
	NSGridCellPlacementTrailing,
	NSGridCellPlacementBottom = NSGridCellPlacementTrailing,
	NSGridCellPlacementCenter,
	NSGridCellPlacementFill
};

typedef NS_ENUM(NSInteger, NSGridRowAlignment) {
	NSGridRowAlignmentInherited = 0,
	NSGridRowAlignmentNone,
	NSGridRowAlignmentFirstBaseline,
	NSGridRowAlignmentLastBaseline
};

APPKIT_EXPORT const CGFloat NSGridViewSizeForContent;

@interface NSGridCell : NSObject <NSCoding>
@property (retain) NSView *contentView;
+ (NSView *)emptyContentView;
@property (readonly, assign) NSGridRow *row;
@property (readonly, assign) NSGridColumn *column;
@property NSGridCellPlacement xPlacement;
@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property (copy) NSArray *customPlacementConstraints;
@end

@interface NSGridRow : NSObject <NSCoding>
@property (readonly, assign) NSGridView *gridView;
@property (readonly) NSInteger numberOfCells;
- (NSGridCell *)cellAtIndex:(NSInteger)index;
@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property CGFloat height;
@property CGFloat topPadding;
@property CGFloat bottomPadding;
@property (getter=isHidden) BOOL hidden;
- (void)mergeCellsInRange:(NSRange)range;
@end

@interface NSGridColumn : NSObject <NSCoding>
@property (readonly, assign) NSGridView *gridView;
@property (readonly) NSInteger numberOfCells;
- (NSGridCell *)cellAtIndex:(NSInteger)index;
@property NSGridCellPlacement xPlacement;
@property CGFloat width;
@property CGFloat leadingPadding;
@property CGFloat trailingPadding;
@property (getter=isHidden) BOOL hidden;
- (void)mergeCellsInRange:(NSRange)range;
@end

@interface NSGridView : NSView <NSCoding>
+ (instancetype)gridViewWithNumberOfColumns:(NSInteger)columnCount rows:(NSInteger)rowCount;
+ (instancetype)gridViewWithViews:(NSArray *)rows;
@property (readonly) NSInteger numberOfRows;
@property (readonly) NSInteger numberOfColumns;
- (NSGridRow *)rowAtIndex:(NSInteger)index;
- (NSInteger)indexOfRow:(NSGridRow *)row;
- (NSGridColumn *)columnAtIndex:(NSInteger)index;
- (NSInteger)indexOfColumn:(NSGridColumn *)column;
- (NSGridCell *)cellAtColumnIndex:(NSInteger)columnIndex rowIndex:(NSInteger)rowIndex;
- (NSGridCell *)cellForView:(NSView *)view;
- (NSGridRow *)addRowWithViews:(NSArray *)views;
- (NSGridRow *)insertRowAtIndex:(NSInteger)index withViews:(NSArray *)views;
- (void)moveRowAtIndex:(NSInteger)fromIndex toIndex:(NSInteger)toIndex;
- (void)removeRowAtIndex:(NSInteger)index;
- (NSGridColumn *)addColumnWithViews:(NSArray *)views;
- (NSGridColumn *)insertColumnAtIndex:(NSInteger)index withViews:(NSArray *)views;
- (void)moveColumnAtIndex:(NSInteger)fromIndex toIndex:(NSInteger)toIndex;
- (void)removeColumnAtIndex:(NSInteger)index;
@property NSGridCellPlacement xPlacement;
@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property CGFloat rowSpacing;
@property CGFloat columnSpacing;
- (void)mergeCellsInHorizontalRange:(NSRange)hRange verticalRange:(NSRange)vRange;
@end
