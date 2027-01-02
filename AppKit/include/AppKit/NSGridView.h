/* Copyright (c) 2026 Darling Developers

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
 the Software, and to permit persons to whom the Software is furnished to do so,
 subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
 FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
 COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
 IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
 CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSView.h>

NS_ASSUME_NONNULL_BEGIN

@class NSGridView, NSGridRow, NSGridColumn, NSGridCell, NSLayoutGuide;

typedef NS_ENUM(NSInteger, NSGridCellPlacement) {
    NSGridCellPlacementInherited = 0,
    NSGridCellPlacementNone = 1,
    NSGridCellPlacementLeading = 2,
    NSGridCellPlacementTop = NSGridCellPlacementLeading,
    NSGridCellPlacementTrailing = 3,
    NSGridCellPlacementBottom = NSGridCellPlacementTrailing,
    NSGridCellPlacementCenter = 4,
    NSGridCellPlacementFill = 5,
};

typedef NS_ENUM(NSInteger, NSGridRowAlignment) {
    NSGridRowAlignmentInherited = 0,
    NSGridRowAlignmentNone = 1,
    NSGridRowAlignmentFirstBaseline = 2,
    NSGridRowAlignmentLastBaseline = 3,
};

// A row's height or a column's width that is this value fits the content views.
APPKIT_EXPORT const CGFloat NSGridViewSizeForContent;

// A grid view arranges the content views of its cells in rows and columns.
@interface NSGridView : NSView <NSCoding> {
    NSMutableArray *_gridRows;
    NSMutableArray *_gridColumns;
    NSGridCellPlacement _xPlacement, _yPlacement;
    NSGridRowAlignment _rowAlignment;
    CGFloat _rowSpacing, _columnSpacing;
    NSMutableArray *_listedConstraints, *_engineConstraints, *_engineGuides;
    NSMutableDictionary *_reusable;
    BOOL _arranging;
    unsigned char _settleState, _flagDepth;
    NS_LEGACY_IVAR_PAD(_NSGridViewReserved, 1)
}

+ (instancetype) gridViewWithNumberOfColumns: (NSInteger) columnCount rows: (NSInteger) rowCount;
+ (instancetype) gridViewWithViews: (NSArray<NSArray<NSView *> *> *) rows;

@property(readonly) NSInteger numberOfRows;
@property(readonly) NSInteger numberOfColumns;

- (NSGridRow *) rowAtIndex: (NSInteger) index;
- (NSInteger) indexOfRow: (NSGridRow *) row;
- (NSGridColumn *) columnAtIndex: (NSInteger) index;
- (NSInteger) indexOfColumn: (NSGridColumn *) column;
- (NSGridCell *) cellAtColumnIndex: (NSInteger) columnIndex rowIndex: (NSInteger) rowIndex;
- (nullable NSGridCell *) cellForView: (NSView *) view;

- (NSGridRow *) addRowWithViews: (NSArray<NSView *> *) views;
- (NSGridRow *) insertRowAtIndex: (NSInteger) index withViews: (NSArray<NSView *> *) views;
- (void) moveRowAtIndex: (NSInteger) fromIndex toIndex: (NSInteger) toIndex;
- (void) removeRowAtIndex: (NSInteger) index;

- (NSGridColumn *) addColumnWithViews: (NSArray<NSView *> *) views;
- (NSGridColumn *) insertColumnAtIndex: (NSInteger) index withViews: (NSArray<NSView *> *) views;
- (void) moveColumnAtIndex: (NSInteger) fromIndex toIndex: (NSInteger) toIndex;
- (void) removeColumnAtIndex: (NSInteger) index;

@property NSGridCellPlacement xPlacement;
@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property CGFloat rowSpacing;
@property CGFloat columnSpacing;

- (void) mergeCellsInHorizontalRange: (NSRange) hRange verticalRange: (NSRange) vRange;

- (instancetype) initWithCoder: (NSCoder *) coder;
- (void) encodeWithCoder: (NSCoder *) coder;
@end

@interface NSGridRow : NSObject <NSCoding> {
    NSGridView *_gridView;
    NSMutableArray *_cells;
    CGFloat _height, _topPadding, _bottomPadding;
    NSGridCellPlacement _yPlacement;
    NSGridRowAlignment _rowAlignment;
    NSLayoutGuide *_guide;
    BOOL _hidden;
    NS_LEGACY_IVAR_PAD(_NSGridRowReserved, 19)
}
@property(nullable, readonly, assign) NSGridView *gridView;
@property(readonly) NSInteger numberOfCells;
- (NSGridCell *) cellAtIndex: (NSInteger) index;
@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property CGFloat height;
@property CGFloat topPadding;
@property CGFloat bottomPadding;
@property(getter=isHidden) BOOL hidden;
- (void) mergeCellsInRange: (NSRange) range;
- (instancetype) initWithCoder: (NSCoder *) coder;
- (void) encodeWithCoder: (NSCoder *) coder;
@end

@interface NSGridColumn : NSObject <NSCoding> {
    NSGridView *_gridView;
    CGFloat _width, _leadingPadding, _trailingPadding;
    NSGridCellPlacement _xPlacement;
    NSLayoutGuide *_guide;
    BOOL _hidden;
    NS_LEGACY_IVAR_PAD(_NSGridColumnReserved, 19)
}
@property(nullable, readonly, assign) NSGridView *gridView;
@property(readonly) NSInteger numberOfCells;
- (NSGridCell *) cellAtIndex: (NSInteger) index;
@property NSGridCellPlacement xPlacement;
@property CGFloat width;
@property CGFloat leadingPadding;
@property CGFloat trailingPadding;
@property(getter=isHidden) BOOL hidden;
- (void) mergeCellsInRange: (NSRange) range;
- (instancetype) initWithCoder: (NSCoder *) coder;
- (void) encodeWithCoder: (NSCoder *) coder;
@end

@interface NSGridCell : NSObject <NSCoding> {
    NSGridRow *_row;
    NSGridColumn *_column;
    NSView *_contentView;
    NSGridCellPlacement _xPlacement, _yPlacement;
    NSGridRowAlignment _rowAlignment;
    NSInteger _columnSpan, _rowSpan;
    NSArray *_customPlacementConstraints;
    NSLayoutGuide *_areaGuide;
    BOOL _emptyAtFirstLayout;
    NS_LEGACY_IVAR_PAD(_NSGridCellReserved, 3)
}
// The row and column of the cell's top-leading corner.
@property(nullable, readonly, assign) NSGridRow *row;
@property(nullable, readonly, assign) NSGridColumn *column;
@property(nullable, strong) NSView *contentView;
@property(class, readonly, strong) NSView *emptyContentView;
@property NSGridCellPlacement xPlacement;
@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property(copy) NSArray<NSLayoutConstraint *> *customPlacementConstraints;
- (instancetype) initWithCoder: (NSCoder *) coder;
- (void) encodeWithCoder: (NSCoder *) coder;
@end

NS_ASSUME_NONNULL_END
