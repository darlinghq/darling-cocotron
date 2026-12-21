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

#import <AppKit/NSGridView.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSException.h>
#import "NSViewLayoutInternal.h"
#import <objc/runtime.h>
#include <float.h>
#include <pthread.h>

// QUIRK: the constant is the smallest positive normalized float. The documentation names it but
// not its value. Evidence: black-box observation of the constant, and of the width and height of
// a new column and row, on macOS 26.1 (tier 2; probe P21 of the research notes, value printed with
// %g). A new column's width and a new row's height are this value.
// Test: tests/appkit-grid-view.m (testDefaults, quirk size for content value)
const CGFloat NSGridViewSizeForContent = FLT_MIN;

@interface NSGridView ()
- (void) _arrangementChanged;
@end

@interface NSGridCell ()
- (void) _setRow: (NSGridRow *) row column: (NSGridColumn *) column;
- (NSInteger) _columnSpan;
- (NSInteger) _rowSpan;
- (void) _setColumnSpan: (NSInteger) columnSpan rowSpan: (NSInteger) rowSpan;
- (void) _dropContent;
- (void) _checkNotHeldByAnotherCell: (NSView *) view grid: (NSGridView *) grid;
@end

// What the grid view remembers per cell, until its content view changes (see NaturalSize): the size it took and the size it gave.
static const char naturalSizesKey;

// pthread_once, not dispatch_once: AppKit is also built by GCC (the ppc slice), which has no blocks, and
// +[NSGridCell emptyContentView] is public API an app may call from any thread.
static NSView *emptyContentView;
static pthread_once_t emptyContentViewOnce = PTHREAD_ONCE_INIT;

static void MakeEmptyContentView(void) {
    emptyContentView = [[NSView alloc] initWithFrame: NSZeroRect];
}

static NSView *EmptyContentView(void) {
    pthread_once(&emptyContentViewOnce, MakeEmptyContentView);
    return emptyContentView;
}

@interface NSGridView ()
- (NSGridCell *) _cellAtColumn: (NSInteger) column row: (NSInteger) row;
@end

@interface NSGridRow ()
- (NSMutableArray *) _cells;
- (void) _setGridView: (NSGridView *) gridView;
@end

@interface NSGridColumn ()
- (void) _setGridView: (NSGridView *) gridView;
@end

static void CheckIndex(NSInteger index, NSInteger count, NSString *what) {
    if (index < 0 || index >= count)
        [NSException raise: NSRangeException format: @"%@ index %ld is beyond bounds [0, %ld)", what, (long) index, (long) count];
}

// A cell that was merged with others sits in every position it covers, and records its top-leading
// row and column and its spans; a cell no longer in a grid view has neither row nor column.
@implementation NSGridCell

@synthesize row = _row, column = _column, contentView = _contentView, xPlacement = _xPlacement,
            yPlacement = _yPlacement, rowAlignment = _rowAlignment,
            customPlacementConstraints = _customPlacementConstraints;

+ (NSView *) emptyContentView {
    return EmptyContentView();
}

- (instancetype) init {
    if ((self = [super init]) != nil) {
        _columnSpan = _rowSpan = 1;
        _customPlacementConstraints = [[NSArray alloc] init];
    }
    return self;
}

// The keys of a cell's archive are not documented, so only the content view is archived, under a key of
// Darling's own; a decoded cell has no row or column. The grid view does not archive its cells, so a
// whole-grid archive holds each content view once, as a subview.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [self init]) != nil)
        _contentView = [[coder decodeObjectForKey: @"DarlingGridCellContentView"] retain];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (_contentView != nil && _contentView != EmptyContentView())
        [coder encodeObject: _contentView forKey: @"DarlingGridCellContentView"];
}

- (void) dealloc {
    [_contentView release];
    [_customPlacementConstraints release];
    [super dealloc];
}

- (void) _setRow: (NSGridRow *) row column: (NSGridColumn *) column {
    _row = row;
    _column = column;
}

- (NSInteger) _columnSpan {
    return _columnSpan;
}

- (NSInteger) _rowSpan {
    return _rowSpan;
}

- (void) _setColumnSpan: (NSInteger) columnSpan rowSpan: (NSInteger) rowSpan {
    _columnSpan = columnSpan;
    _rowSpan = rowSpan;
}

- (void) _dropContent {
    NSView *old = _contentView;

    _contentView = nil;
    // The view stays a subview of the grid view, as macOS leaves it, with whatever hidden state it has.
    _hiddenByGrid = NO;
    objc_setAssociatedObject(self, &naturalSizesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [old release];
}

// A view of this grid view that another cell holds, or one inside that cell's content view, cannot
// be taken. A view held by a cell of another grid view is taken from it (its cell goes empty).
- (void) _checkNotHeldByAnotherCell: (NSView *) view grid: (NSGridView *) grid {
    NSGridCell *owner = [grid cellForView: view];

    if (owner != nil && owner != self)
        [NSException raise: NSInvalidArgumentException
                    format: @"Error: content view %@ is already being managed by GridView cell %p.  This is not supported.", view, owner];

    NSGridView *source = [[view superview] isKindOfClass: [NSGridView class]] ? (NSGridView *) [view superview] : nil;
    NSGridCell *taken = source != grid ? [source cellForView: view] : nil;

    if (taken != nil) {
        [taken _dropContent];
        [source _arrangementChanged];
    }
}

// The empty content view stands for "no content": it is never made a subview.
- (void) setContentView: (NSView *) view {
    NSGridView *grid = [_row gridView];

    if (view == _contentView)
        return;
    // The cell is already empty when the check raises, as on macOS.
    [self _dropContent];
    @try {
        if (view != nil && view != EmptyContentView() && grid != nil)
            [self _checkNotHeldByAnotherCell: view grid: grid];
        _contentView = [view retain];
        if (view != nil && view != EmptyContentView() && grid != nil && [view superview] != grid)
            [grid addSubview: view];
    } @finally {
        [grid _arrangementChanged];
    }
}

- (void) setXPlacement: (NSGridCellPlacement) placement {
    _xPlacement = placement;
    [[_row gridView] _arrangementChanged];
}

- (void) setYPlacement: (NSGridCellPlacement) placement {
    _yPlacement = placement;
    [[_row gridView] _arrangementChanged];
}

- (void) setRowAlignment: (NSGridRowAlignment) alignment {
    _rowAlignment = alignment;
    [[_row gridView] _arrangementChanged];
}

// Stored and returned; the grid view places content views by frames and does not install them.
- (void) setCustomPlacementConstraints: (NSArray *) constraints {
    if (constraints == _customPlacementConstraints)
        return;
    [_customPlacementConstraints release];
    _customPlacementConstraints = [(constraints ? constraints : [NSArray array]) copy];
}

@end

@implementation NSGridRow

@synthesize gridView = _gridView, yPlacement = _yPlacement, rowAlignment = _rowAlignment,
            height = _height, topPadding = _topPadding, bottomPadding = _bottomPadding,
            hidden = _hidden;

- (instancetype) init {
    if ((self = [super init]) != nil) {
        _cells = [[NSMutableArray alloc] init];
        _height = NSGridViewSizeForContent;
    }
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [self init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    (void) coder;
}

- (void) dealloc {
    [_cells release];
    [super dealloc];
}

- (void) _setGridView: (NSGridView *) gridView {
    _gridView = gridView;
}

- (NSMutableArray *) _cells {
    return _cells;
}

- (NSInteger) numberOfCells {
    return [_cells count];
}

- (NSGridCell *) cellAtIndex: (NSInteger) index {
    CheckIndex(index, [_cells count], @"Cell");
    return [_cells objectAtIndex: index];
}

- (void) mergeCellsInRange: (NSRange) range {
    [_gridView mergeCellsInHorizontalRange: range verticalRange: NSMakeRange([_gridView indexOfRow: self], 1)];
}

- (void) setYPlacement: (NSGridCellPlacement) placement {
    _yPlacement = placement;
    [_gridView _arrangementChanged];
}

- (void) setRowAlignment: (NSGridRowAlignment) alignment {
    _rowAlignment = alignment;
    [_gridView _arrangementChanged];
}

- (void) setHeight: (CGFloat) height {
    _height = height;
    [_gridView _arrangementChanged];
}

- (void) setTopPadding: (CGFloat) padding {
    _topPadding = padding;
    [_gridView _arrangementChanged];
}

- (void) setBottomPadding: (CGFloat) padding {
    _bottomPadding = padding;
    [_gridView _arrangementChanged];
}

- (void) setHidden: (BOOL) hidden {
    _hidden = hidden;
    [_gridView _arrangementChanged];
}

@end

@implementation NSGridColumn

@synthesize gridView = _gridView, xPlacement = _xPlacement, width = _width,
            leadingPadding = _leadingPadding, trailingPadding = _trailingPadding, hidden = _hidden;

- (instancetype) init {
    if ((self = [super init]) != nil)
        _width = NSGridViewSizeForContent;
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [self init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    (void) coder;
}

- (void) _setGridView: (NSGridView *) gridView {
    _gridView = gridView;
}

- (NSInteger) numberOfCells {
    return [_gridView numberOfRows];
}

- (NSGridCell *) cellAtIndex: (NSInteger) index {
    CheckIndex(index, [self numberOfCells], @"Cell");
    return [_gridView cellAtColumnIndex: [_gridView indexOfColumn: self] rowIndex: index];
}

- (void) mergeCellsInRange: (NSRange) range {
    [_gridView mergeCellsInHorizontalRange: NSMakeRange([_gridView indexOfColumn: self], 1) verticalRange: range];
}

- (void) setXPlacement: (NSGridCellPlacement) placement {
    _xPlacement = placement;
    [_gridView _arrangementChanged];
}

- (void) setWidth: (CGFloat) width {
    _width = width;
    [_gridView _arrangementChanged];
}

- (void) setLeadingPadding: (CGFloat) padding {
    _leadingPadding = padding;
    [_gridView _arrangementChanged];
}

- (void) setTrailingPadding: (CGFloat) padding {
    _trailingPadding = padding;
    [_gridView _arrangementChanged];
}

- (void) setHidden: (BOOL) hidden {
    _hidden = hidden;
    [_gridView _arrangementChanged];
}

@end

// QUIRK: the properties of a new grid view read leading and top (placements 2 and 2), no row
// alignment (1) and 6 points of row and column spacing; those of a new row, column and cell read
// inherited (0). The documentation gives no defaults. Evidence: black-box observation of the
// properties of a new grid view, row, column and cell on macOS 26.1 (tier 2; probe P21 of the
// research notes). Where cells land for those values is implemented from the documented meaning of
// the placements, not observed.
// Test: tests/appkit-grid-view.m (testDefaults, quirk defaults), tests/appkit-grid-view-layout.m
// (testSizesAndPlacements, cells sit at the top of their row)
static const CGFloat DefaultSpacing = 6;

// The sizes and positions of a grid view's columns and rows, in a coordinate system whose origin is
// the grid view's top-leading corner: the content box of each visible column and row, the size of
// them all, and for each row the baseline extents of its baseline-aligned cells.
typedef struct {
    NSInteger columns, rows;
    CGFloat *width, *height, *left, *top;
    CGFloat *firstAscent, *firstDescent, *lastAscent, *lastDescent;
    BOOL *columnVisible, *rowVisible;
    NSSize size;
} GridMetrics;

static void GridMetricsInit(GridMetrics *m, NSInteger columns, NSInteger rows) {
    NSInteger total = 4 * columns + 8 * rows;

    m->columns = columns;
    m->rows = rows;
    m->width = calloc(total + 1, sizeof(CGFloat));
    m->left = m->width + columns;
    m->height = m->left + columns;
    m->top = m->height + rows;
    m->firstAscent = m->top + rows;
    m->firstDescent = m->firstAscent + rows;
    m->lastAscent = m->firstDescent + rows;
    m->lastDescent = m->lastAscent + rows;
    m->columnVisible = calloc(columns + rows + 1, sizeof(BOOL));
    m->rowVisible = m->columnVisible + columns;
    m->size = NSZeroSize;
}

static void GridMetricsFree(GridMetrics *m) {
    free(m->width);
    free(m->columnVisible);
}

static NSGridCellPlacement ResolvePlacement(NSGridCellPlacement cell, NSGridCellPlacement line, NSGridCellPlacement grid,
                                            NSGridCellPlacement fallback) {
    if (cell != NSGridCellPlacementInherited)
        return cell;
    if (line != NSGridCellPlacementInherited)
        return line;
    return grid != NSGridCellPlacementInherited ? grid : fallback;
}

static NSGridRowAlignment ResolveAlignment(NSGridCell *cell, NSGridRow *row, NSGridRowAlignment grid) {
    if ([cell rowAlignment] != NSGridRowAlignmentInherited)
        return [cell rowAlignment];
    if ([row rowAlignment] != NSGridRowAlignmentInherited)
        return [row rowAlignment];
    return grid != NSGridRowAlignmentInherited ? grid : NSGridRowAlignmentNone;
}

// What a view would take on its own: its intrinsic size, or for a dimension without one the frame
// the view had before the grid view first set it (a view's frame says nothing else once the grid view
// has stretched it). The grid view remembers, per cell and content view, the size it took and the size it gave.
static NSSize NaturalSize(NSGridCell *cell) {
    NSView *view = [cell contentView];
    NSSize intrinsic = [view intrinsicContentSize], frame = [view frame].size;
    NSValue *remembered = objc_getAssociatedObject(cell, &naturalSizesKey);
    NSRect sizes = remembered ? [remembered rectValue] : NSZeroRect;
    CGFloat width = intrinsic.width != NSViewNoIntrinsicMetric ? intrinsic.width
                    : remembered && frame.width == sizes.size.width ? sizes.origin.x : frame.width;
    CGFloat height = intrinsic.height != NSViewNoIntrinsicMetric ? intrinsic.height
                     : remembered && frame.height == sizes.size.height ? sizes.origin.y : frame.height;

    return NSMakeSize(width, height);
}

static void RememberNaturalSize(NSGridCell *cell, NSSize natural) {
    NSSize given = [[cell contentView] frame].size;

    objc_setAssociatedObject(cell, &naturalSizesKey, [NSValue valueWithRect: NSMakeRect(natural.width, natural.height, given.width, given.height)],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@interface NSGridCell (NSGridViewLayout)
- (BOOL) _hiddenByGrid;
- (void) _setHiddenByGrid: (BOOL) hidden;
@end

@implementation NSGridCell (NSGridViewLayout)
- (BOOL) _hiddenByGrid {
    return _hiddenByGrid;
}

- (void) _setHiddenByGrid: (BOOL) hidden {
    _hiddenByGrid = hidden;
}
@end
// The grid view keeps its rows, and each row keeps the cells of its columns, so a column is only
// an entry of the grid view's list. Row and column changes that start while the grid view is
// arranging (a creation method adding many) arrange once, at the end.
@implementation NSGridView

@synthesize xPlacement = _xPlacement, yPlacement = _yPlacement, rowAlignment = _rowAlignment,
            rowSpacing = _rowSpacing, columnSpacing = _columnSpacing;

+ (instancetype) gridViewWithNumberOfColumns: (NSInteger) columnCount rows: (NSInteger) rowCount {
    if (columnCount < 0 || rowCount < 0)
        [NSException raise: NSInvalidArgumentException format: @"A grid view cannot have %ld columns and %ld rows", (long) columnCount, (long) rowCount];

    NSGridView *grid = [[[self alloc] initWithFrame: NSZeroRect] autorelease];

    grid->_arranging = YES;
    while ([grid numberOfColumns] < columnCount)
        [grid addColumnWithViews: [NSArray array]];
    while ([grid numberOfRows] < rowCount)
        [grid addRowWithViews: [NSArray array]];
    grid->_arranging = NO;
    [grid _arrangementChanged];
    [grid setFrameSize: [grid intrinsicContentSize]];
    return grid;
}

+ (instancetype) gridViewWithViews: (NSArray *) rows {
    NSGridView *grid = [[[self alloc] initWithFrame: NSZeroRect] autorelease];

    grid->_arranging = YES;
    for (NSArray *views in rows)
        [grid addRowWithViews: views];
    grid->_arranging = NO;
    [grid _arrangementChanged];
    [grid setFrameSize: [grid intrinsicContentSize]];
    return grid;
}

- (void) setXPlacement: (NSGridCellPlacement) placement {
    _xPlacement = placement;
    [self _arrangementChanged];
}

- (void) setYPlacement: (NSGridCellPlacement) placement {
    _yPlacement = placement;
    [self _arrangementChanged];
}

- (void) setRowAlignment: (NSGridRowAlignment) alignment {
    _rowAlignment = alignment;
    [self _arrangementChanged];
}

- (void) setRowSpacing: (CGFloat) spacing {
    _rowSpacing = spacing;
    [self _arrangementChanged];
}

- (void) setColumnSpacing: (CGFloat) spacing {
    _columnSpacing = spacing;
    [self _arrangementChanged];
}

- (void) _setUpGridView {
    _gridRows = [[NSMutableArray alloc] init];
    _gridColumns = [[NSMutableArray alloc] init];
    _xPlacement = NSGridCellPlacementLeading;
    _yPlacement = NSGridCellPlacementTop;
    _rowAlignment = NSGridRowAlignmentNone;
    _rowSpacing = _columnSpacing = DefaultSpacing;
    _naturalSize = NSMakeSize(-1, -1);
}

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil)
        [self _setUpGridView];
    return self;
}

// The keys under which an archive holds the rows, columns, cells and settings are not documented,
// so none is read or written: a decoded grid view has its archived subviews and no rows, and an
// archive keeps no rows. (The row and column classes likewise decode and encode nothing; a cell
// archives only its content view.)
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil)
        [self _setUpGridView];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
}

- (void) dealloc {
    for (NSGridRow *row in _gridRows) {
        for (NSGridCell *cell in [row _cells])
            [cell _setRow: nil column: nil];
        [row _setGridView: nil];
    }
    for (NSGridColumn *column in _gridColumns)
        [column _setGridView: nil];
    [_gridRows release];
    [_gridColumns release];
    [super dealloc];
}

- (NSInteger) numberOfRows {
    return [_gridRows count];
}

- (NSInteger) numberOfColumns {
    return [_gridColumns count];
}

- (NSGridRow *) rowAtIndex: (NSInteger) index {
    CheckIndex(index, [_gridRows count], @"Row");
    return [_gridRows objectAtIndex: index];
}

- (NSInteger) indexOfRow: (NSGridRow *) row {
    NSUInteger index = [_gridRows indexOfObjectIdenticalTo: row];

    return index == NSNotFound ? NSNotFound : (NSInteger) index;
}

- (NSGridColumn *) columnAtIndex: (NSInteger) index {
    CheckIndex(index, [_gridColumns count], @"Column");
    return [_gridColumns objectAtIndex: index];
}

- (NSInteger) indexOfColumn: (NSGridColumn *) column {
    NSUInteger index = [_gridColumns indexOfObjectIdenticalTo: column];

    return index == NSNotFound ? NSNotFound : (NSInteger) index;
}

- (NSGridCell *) _cellAtColumn: (NSInteger) column row: (NSInteger) row {
    return [[[_gridRows objectAtIndex: row] _cells] objectAtIndex: column];
}

- (NSGridCell *) cellAtColumnIndex: (NSInteger) columnIndex rowIndex: (NSInteger) rowIndex {
    CheckIndex(columnIndex, [_gridColumns count], @"Column");
    CheckIndex(rowIndex, [_gridRows count], @"Row");
    return [self _cellAtColumn: columnIndex row: rowIndex];
}

// The content view of a cell, or one of its ancestors below the grid view, is the given view.
- (NSGridCell *) cellForView: (NSView *) view {
    while (view != nil && [view superview] != self)
        view = [view superview];
    if (view == nil)
        return nil;
    for (NSGridRow *row in _gridRows)
        for (NSGridCell *cell in [row _cells])
            if ([cell contentView] == view)
                return cell;
    return nil;
}

- (void) _arrangementChanged {
    if (_arranging)
        return;
    [self setNeedsLayout: YES];
    [self _arrange];
}

// NSNull and the empty content view leave their cell empty.
- (void) _setContentOfCell: (NSGridCell *) cell toView: (id) view {
    if ([view isKindOfClass: [NSView class]] && view != [NSGridCell emptyContentView])
        [cell setContentView: view];
}

- (void) _checkInsertIndex: (NSInteger) index count: (NSUInteger) count what: (NSString *) what {
    if (index < 0 || index > (NSInteger) count)
        [NSException raise: NSRangeException format: @"%@ index %ld is beyond bounds [0, %lu]", what, (long) index, (unsigned long) count];
}

#pragma mark - Rows

- (NSGridRow *) addRowWithViews: (NSArray *) views {
    return [self insertRowAtIndex: [_gridRows count] withViews: views];
}

// A row of more views than the grid has columns adds columns. An insert that raises on a view that
// another cell holds keeps the row and the columns it added, as on macOS. A row cannot be inserted
// inside a merged cell.
- (NSGridRow *) insertRowAtIndex: (NSInteger) index withViews: (NSArray *) views {
    [self _checkInsertIndex: index count: [_gridRows count] what: @"Row"];
    if (index > 0 && index < (NSInteger) [_gridRows count])
        for (NSInteger column = 0; column < [self numberOfColumns]; column++)
            if ([self _cellAtColumn: column row: index - 1] == [self _cellAtColumn: column row: index])
                [NSException raise: NSInternalInconsistencyException format: @"Inserting a row at index %ld would split a merged cell, and is not allowed.", (long) index];

    BOOL wasArranging = _arranging;
    NSGridRow *row = [[[NSGridRow alloc] init] autorelease];
    NSInteger column;

    _arranging = YES;
    @try {
        while ((NSInteger) [views count] > [self numberOfColumns])
            [self addColumnWithViews: [NSArray array]];
        [row _setGridView: self];
        for (column = 0; column < [self numberOfColumns]; column++) {
            NSGridCell *cell = [[[NSGridCell alloc] init] autorelease];

            [cell _setRow: row column: [_gridColumns objectAtIndex: column]];
            [[row _cells] addObject: cell];
        }
        [_gridRows insertObject: row atIndex: index];
        for (column = 0; column < (NSInteger) [views count]; column++) {
            NSGridCell *cell = [[row _cells] objectAtIndex: column];

            [self _setContentOfCell: cell toView: [views objectAtIndex: column]];
        }
    } @finally {
        _arranging = wasArranging;
        [self _arrangementChanged];
    }
    return row;
}

// A row that holds a merged cell cannot be removed; the cells of any other row go with it.
- (void) removeRowAtIndex: (NSInteger) index {
    CheckIndex(index, [_gridRows count], @"Row");
    for (NSGridCell *cell in [[_gridRows objectAtIndex: index] _cells])
        if ([cell _rowSpan] > 1 || [cell _columnSpan] > 1)
            [NSException raise: NSInternalInconsistencyException format: @"The row at index %ld contains a merged cell and cannot be removed.", (long) index];

    NSGridRow *row = [[[_gridRows objectAtIndex: index] retain] autorelease];
    NSArray *cells = [row _cells];
    NSInteger column;

    for (column = 0; column < (NSInteger) [cells count]; column++) {
        NSGridCell *cell = [cells objectAtIndex: column];

        [cell _dropContent];
        [cell _setRow: nil column: nil];
    }
    [row _setGridView: nil];
    [_gridRows removeObjectAtIndex: index];
    [self _arrangementChanged];
}

#pragma mark - Columns

- (NSGridColumn *) addColumnWithViews: (NSArray *) views {
    return [self insertColumnAtIndex: [_gridColumns count] withViews: views];
}

// A column of more views than the grid has rows adds rows. An insert that raises on a view that
// another cell holds keeps the column and the rows it added, as on macOS. A column cannot be
// inserted inside a merged cell.
- (NSGridColumn *) insertColumnAtIndex: (NSInteger) index withViews: (NSArray *) views {
    [self _checkInsertIndex: index count: [_gridColumns count] what: @"Column"];
    if (index > 0 && index < (NSInteger) [_gridColumns count])
        for (NSInteger row = 0; row < [self numberOfRows]; row++)
            if ([self _cellAtColumn: index - 1 row: row] == [self _cellAtColumn: index row: row])
                [NSException raise: NSInternalInconsistencyException format: @"Inserting a column at index %ld would split a merged cell, and is not allowed.", (long) index];

    BOOL wasArranging = _arranging;
    NSGridColumn *column = [[[NSGridColumn alloc] init] autorelease];
    NSInteger row;

    _arranging = YES;
    @try {
        while ((NSInteger) [views count] > [self numberOfRows])
            [self addRowWithViews: [NSArray array]];
        [column _setGridView: self];
        [_gridColumns insertObject: column atIndex: index];
        for (row = 0; row < [self numberOfRows]; row++) {
            NSMutableArray *cells = [[_gridRows objectAtIndex: row] _cells];
            NSGridCell *cell = [[[NSGridCell alloc] init] autorelease];

            [cell _setRow: [_gridRows objectAtIndex: row] column: column];
            [cells insertObject: cell atIndex: index];
        }
        for (row = 0; row < (NSInteger) [views count]; row++) {
            [self _setContentOfCell: [self _cellAtColumn: index row: row] toView: [views objectAtIndex: row]];
        }
    } @finally {
        _arranging = wasArranging;
        [self _arrangementChanged];
    }
    return column;
}

// A column that holds a merged cell cannot be removed (the message mirrors the row's; not observed).
- (void) removeColumnAtIndex: (NSInteger) index {
    CheckIndex(index, [_gridColumns count], @"Column");
    for (NSInteger line = 0; line < [self numberOfRows]; line++) {
        NSGridCell *cell = [self _cellAtColumn: index row: line];

        if ([cell _rowSpan] > 1 || [cell _columnSpan] > 1)
            [NSException raise: NSInternalInconsistencyException format: @"The column at index %ld contains a merged cell and cannot be removed.", (long) index];
    }

    NSGridColumn *column = [[[_gridColumns objectAtIndex: index] retain] autorelease];
    NSInteger row;

    for (row = 0; row < [self numberOfRows]; row++) {
        NSGridCell *cell = [self _cellAtColumn: index row: row];

        [cell _dropContent];
        [cell _setRow: nil column: nil];
    }
    for (NSGridRow *gridRow in _gridRows)
        [[gridRow _cells] removeObjectAtIndex: index];
    [column _setGridView: nil];
    [_gridColumns removeObjectAtIndex: index];
    [self _arrangementChanged];
}

#pragma mark - Moving

// A move changes the order of the rows or columns from the old index to the new one, so none of
// them may belong to a cell that spans rows (columns), which the move could split.
- (void) _checkNoMergeFrom: (NSInteger) from to: (NSInteger) to rows: (BOOL) rows {
    NSInteger line, other;
    NSInteger others = rows ? [self numberOfColumns] : [self numberOfRows];

    for (line = MIN(from, to); line <= MAX(from, to); line++)
        for (other = 0; other < others; other++) {
            NSGridCell *cell = rows ? [self _cellAtColumn: other row: line] : [self _cellAtColumn: line row: other];

            if ((rows ? [cell _rowSpan] : [cell _columnSpan]) > 1)
                [NSException raise: NSInternalInconsistencyException
                            format: @"The %@ at fromIndex contains a merged cell, and cannot be moved.", rows ? @"row" : @"column"];
        }
}

- (void) moveRowAtIndex: (NSInteger) fromIndex toIndex: (NSInteger) toIndex {
    CheckIndex(fromIndex, [_gridRows count], @"Row");
    CheckIndex(toIndex, [_gridRows count], @"Row");
    if (fromIndex == toIndex)
        return;
    [self _checkNoMergeFrom: fromIndex to: toIndex rows: YES];

    NSGridRow *row = [[[_gridRows objectAtIndex: fromIndex] retain] autorelease];

    [_gridRows removeObjectAtIndex: fromIndex];
    [_gridRows insertObject: row atIndex: toIndex];
    [self _arrangementChanged];
}

- (void) moveColumnAtIndex: (NSInteger) fromIndex toIndex: (NSInteger) toIndex {
    CheckIndex(fromIndex, [_gridColumns count], @"Column");
    CheckIndex(toIndex, [_gridColumns count], @"Column");
    if (fromIndex == toIndex)
        return;
    [self _checkNoMergeFrom: fromIndex to: toIndex rows: NO];

    NSGridColumn *column = [[[_gridColumns objectAtIndex: fromIndex] retain] autorelease];

    [_gridColumns removeObjectAtIndex: fromIndex];
    [_gridColumns insertObject: column atIndex: toIndex];
    for (NSGridRow *row in _gridRows) {
        NSGridCell *cell = [[[row _cells] objectAtIndex: fromIndex] retain];

        [[row _cells] removeObjectAtIndex: fromIndex];
        [[row _cells] insertObject: cell atIndex: toIndex];
        [cell release];
    }
    [self _arrangementChanged];
}

#pragma mark - Merging

// The cell at the top-leading corner of the ranges covers them all; the others are dropped and
// their content views stay in the grid view, outside any cell. A cell already merged must lie inside the ranges.
- (void) mergeCellsInHorizontalRange: (NSRange) hRange verticalRange: (NSRange) vRange {
    if (hRange.length == 0 || vRange.length == 0)
        return;
    if (NSMaxRange(hRange) > [_gridColumns count] || NSMaxRange(vRange) > [_gridRows count])
        [NSException raise: NSRangeException format: @"Merge range %@ x %@ is beyond the %ld columns and %ld rows",
                                                     NSStringFromRange(hRange), NSStringFromRange(vRange),
                                                     (long) [self numberOfColumns], (long) [self numberOfRows]];

    NSUInteger column, row;

    for (row = vRange.location; row < NSMaxRange(vRange); row++)
        for (column = hRange.location; column < NSMaxRange(hRange); column++) {
            NSGridCell *cell = [self _cellAtColumn: column row: row];
            NSUInteger cellColumn = [self indexOfColumn: [cell column]], cellRow = [self indexOfRow: [cell row]];

            if (cellColumn < hRange.location || cellColumn + [cell _columnSpan] > NSMaxRange(hRange) ||
                cellRow < vRange.location || cellRow + [cell _rowSpan] > NSMaxRange(vRange))
                [NSException raise: NSInvalidArgumentException
                            format: @"A merged cell reaches outside the range %@ x %@", NSStringFromRange(hRange), NSStringFromRange(vRange)];
        }

    NSGridCell *merged = [self _cellAtColumn: hRange.location row: vRange.location];

    for (row = vRange.location; row < NSMaxRange(vRange); row++)
        for (column = hRange.location; column < NSMaxRange(hRange); column++) {
            NSGridCell *cell = [self _cellAtColumn: column row: row];

            if (cell != merged) {
                [cell _dropContent];
                [cell _setRow: nil column: nil];
            }
            [[[_gridRows objectAtIndex: row] _cells] replaceObjectAtIndex: column withObject: merged];
        }
    [merged _setColumnSpan: hRange.length rowSpan: vRange.length];
    [self _arrangementChanged];
}

#pragma mark - Layout

// The visible columns (rows) a cell covers: the first and last index, or -1 when all are hidden.
- (void) _visibleColumnsOfCell: (NSGridCell *) cell metrics: (const GridMetrics *) m first: (NSInteger *) first last: (NSInteger *) last {
    NSInteger column = [self indexOfColumn: [cell column]], i;

    *first = *last = -1;
    for (i = column; i < column + [cell _columnSpan]; i++)
        if (m->columnVisible[i]) {
            if (*first < 0)
                *first = i;
            *last = i;
        }
}

- (void) _visibleRowsOfCell: (NSGridCell *) cell metrics: (const GridMetrics *) m first: (NSInteger *) first last: (NSInteger *) last {
    NSInteger row = [self indexOfRow: [cell row]], i;

    *first = *last = -1;
    for (i = row; i < row + [cell _rowSpan]; i++)
        if (m->rowVisible[i]) {
            if (*first < 0)
                *first = i;
            *last = i;
        }
}

// The length of the area between the content boxes of two visible columns or rows.
static CGFloat SpanLength(const CGFloat *start, const CGFloat *length, NSInteger first, NSInteger last) {
    return start[last] + length[last] - start[first];
}

// Fills the metrics: each visible column's width is its set width or what its widest cell needs,
// each row's height likewise (with its baseline-aligned cells' extents), then columns and rows are
// laid out from the top-leading corner, spacing apart. A cell that spans lines widens the last
// content-sized one it covers if the lines are too small for it.
- (void) _measure: (GridMetrics *) m {
    NSInteger columns = [self numberOfColumns], rows = [self numberOfRows], column, row, pass;

    GridMetricsInit(m, columns, rows);
    for (column = 0; column < columns; column++) {
        NSGridColumn *line = [_gridColumns objectAtIndex: column];

        m->columnVisible[column] = ![line isHidden];
        m->width[column] = m->columnVisible[column] && [line width] != NSGridViewSizeForContent ? [line width] : 0;
    }
    for (row = 0; row < rows; row++) {
        NSGridRow *line = [_gridRows objectAtIndex: row];

        m->rowVisible[row] = ![line isHidden];
        m->height[row] = m->rowVisible[row] && [line height] != NSGridViewSizeForContent ? [line height] : 0;
    }
    // Pass 0 takes the cells of one column and one row, pass 1 those that span, whose columns and rows
    // have their widths and positions by then.
    for (pass = 0; pass < 2; pass++) {
        if (pass == 1)
            [self _positionMetrics: m];
        for (row = 0; row < rows; row++)
            for (column = 0; column < columns; column++) {
                NSGridCell *cell = [self _cellAtColumn: column row: row];
                NSInteger firstColumn, lastColumn, firstRow, lastRow;
                NSSize natural;

                if ([cell row] != [_gridRows objectAtIndex: row] || [cell column] != [_gridColumns objectAtIndex: column] ||
                    [cell contentView] == nil || [cell contentView] == [NSGridCell emptyContentView])
                    continue;
                [self _visibleColumnsOfCell: cell metrics: m first: &firstColumn last: &lastColumn];
                [self _visibleRowsOfCell: cell metrics: m first: &firstRow last: &lastRow];
                if (firstColumn < 0 || firstRow < 0)
                    continue;
                natural = NaturalSize(cell);
                if (pass == 0)
                    [self _measureSingleCell: cell natural: natural column: column row: row metrics: m];
                else
                    [self _measureSpanningCell: cell natural: natural columns: firstColumn to: lastColumn rows: firstRow to: lastRow metrics: m];
            }
    }
    [self _positionMetrics: m];
}

- (void) _measureSingleCell: (NSGridCell *) cell natural: (NSSize) natural column: (NSInteger) column row: (NSInteger) row metrics: (GridMetrics *) m {
    NSView *view = [cell contentView];

    if ([cell _columnSpan] == 1 && [[_gridColumns objectAtIndex: column] width] == NSGridViewSizeForContent)
        m->width[column] = MAX(m->width[column], natural.width);
    if ([cell _rowSpan] != 1)
        return;
    switch (ResolveAlignment(cell, [_gridRows objectAtIndex: row], _rowAlignment)) {
    case NSGridRowAlignmentFirstBaseline: {
        CGFloat ascent = MIN(MAX([view firstBaselineOffsetFromTop], 0), natural.height);

        m->firstAscent[row] = MAX(m->firstAscent[row], ascent);
        m->firstDescent[row] = MAX(m->firstDescent[row], natural.height - ascent);
        break;
    }
    case NSGridRowAlignmentLastBaseline: {
        CGFloat descent = MIN(MAX([view lastBaselineOffsetFromBottom], 0), natural.height);

        m->lastAscent[row] = MAX(m->lastAscent[row], natural.height - descent);
        m->lastDescent[row] = MAX(m->lastDescent[row], descent);
        break;
    }
    default:
        if ([[_gridRows objectAtIndex: row] height] == NSGridViewSizeForContent)
            m->height[row] = MAX(m->height[row], natural.height);
    }
    if ([[_gridRows objectAtIndex: row] height] == NSGridViewSizeForContent)
        m->height[row] = MAX(m->height[row], MAX(m->firstAscent[row] + m->firstDescent[row], m->lastAscent[row] + m->lastDescent[row]));
}

- (void) _measureSpanningCell: (NSGridCell *) cell natural: (NSSize) natural columns: (NSInteger) firstColumn to: (NSInteger) lastColumn
                         rows: (NSInteger) firstRow to: (NSInteger) lastRow metrics: (GridMetrics *) m {
    NSInteger line;

    if ([cell _columnSpan] > 1) {
        CGFloat missing = natural.width - SpanLength(m->left, m->width, firstColumn, lastColumn);

        for (line = lastColumn; missing > 0 && line >= firstColumn; line--)
            if (m->columnVisible[line] && [[_gridColumns objectAtIndex: line] width] == NSGridViewSizeForContent) {
                m->width[line] += missing;
                [self _positionMetrics: m];
                break;
            }
    }
    if ([cell _rowSpan] > 1) {
        CGFloat missing = natural.height - SpanLength(m->top, m->height, firstRow, lastRow);

        for (line = lastRow; missing > 0 && line >= firstRow; line--)
            if (m->rowVisible[line] && [[_gridRows objectAtIndex: line] height] == NSGridViewSizeForContent) {
                m->height[line] += missing;
                [self _positionMetrics: m];
                break;
            }
    }
}

// Where each visible column and row's content box starts, and the size of all of them.
- (void) _positionMetrics: (GridMetrics *) m {
    CGFloat offset = 0;
    BOOL first = YES;
    NSInteger line;

    for (line = 0; line < m->columns; line++) {
        NSGridColumn *column = [_gridColumns objectAtIndex: line];

        if (!m->columnVisible[line])
            continue;
        offset += (first ? 0 : _columnSpacing) + [column leadingPadding];
        m->left[line] = offset;
        offset += m->width[line] + [column trailingPadding];
        first = NO;
    }
    m->size.width = offset;
    offset = 0;
    first = YES;
    for (line = 0; line < m->rows; line++) {
        NSGridRow *row = [_gridRows objectAtIndex: line];

        if (!m->rowVisible[line])
            continue;
        offset += (first ? 0 : _rowSpacing) + [row topPadding];
        m->top[line] = offset;
        offset += m->height[line] + [row bottomPadding];
        first = NO;
    }
    m->size.height = offset;
}

// Sets the frame of each cell's content view in its area, and hides the views of hidden rows and
// columns. A cell whose placement is none on an axis keeps its view's frame on that axis.
- (void) _arrange {
    GridMetrics m = {0};
    NSRect bounds = [self bounds];
    BOOL changed;
    NSInteger column, row;

    if (_arranging)
        return;
    _arranging = YES;
    @try {
        [self _measure: &m];
        for (row = 0; row < m.rows; row++)
            for (column = 0; column < m.columns; column++) {
                NSGridCell *cell = [self _cellAtColumn: column row: row];
                NSGridRow *originRow = [cell row];
                NSView *view = [cell contentView];
                NSInteger firstColumn, lastColumn, firstRow, lastRow;

                if (originRow != [_gridRows objectAtIndex: row] || [cell column] != [_gridColumns objectAtIndex: column] ||
                    view == nil || view == [NSGridCell emptyContentView])
                    continue;
                [self _visibleColumnsOfCell: cell metrics: &m first: &firstColumn last: &lastColumn];
                [self _visibleRowsOfCell: cell metrics: &m first: &firstRow last: &lastRow];
                [self _hideView: firstColumn < 0 || firstRow < 0 ofCell: cell];
                if (firstColumn < 0 || firstRow < 0)
                    continue;

                NSSize natural = NaturalSize(cell);
                NSRect frame = [view frame];
                NSRect area = NSMakeRect(m.left[firstColumn], m.top[firstRow], SpanLength(m.left, m.width, firstColumn, lastColumn),
                                         SpanLength(m.top, m.height, firstRow, lastRow));
                NSGridCellPlacement x = ResolvePlacement([cell xPlacement], [[cell column] xPlacement], _xPlacement, NSGridCellPlacementLeading);
                NSGridCellPlacement y = ResolvePlacement([cell yPlacement], [originRow yPlacement], _yPlacement, NSGridCellPlacementTop);
                NSGridRowAlignment alignment = [cell _rowSpan] == 1 ? ResolveAlignment(cell, originRow, _rowAlignment) : NSGridRowAlignmentNone;
                CGFloat top = 0, height = natural.height;

                CGFloat left = frame.origin.x - NSMinX(bounds);

                [self _place: x within: area.origin.x length: area.size.width natural: natural.width origin: &left size: &frame.size.width];
                frame.origin.x = NSMinX(bounds) + left;
                if (alignment == NSGridRowAlignmentFirstBaseline && y != NSGridCellPlacementFill) {
                    top = area.origin.y + m.firstAscent[row] - MIN(MAX([view firstBaselineOffsetFromTop], 0), natural.height);
                } else if (alignment == NSGridRowAlignmentLastBaseline && y != NSGridCellPlacementFill) {
                    top = area.origin.y + area.size.height - m.lastDescent[row] + MIN(MAX([view lastBaselineOffsetFromBottom], 0), natural.height) - natural.height;
                } else {
                    [self _place: y within: area.origin.y length: area.size.height natural: natural.height origin: &top size: &height];
                }
                if (y != NSGridCellPlacementNone) {
                    frame.size.height = height;
                    frame.origin.y = [self isFlipped] ? NSMinY(bounds) + top : NSMaxY(bounds) - top - height;
                }
                if (!NSEqualRects(frame, [view frame]))
                    [view setFrame: frame];
                RememberNaturalSize(cell, natural);
            }
        changed = !NSEqualSizes(m.size, _naturalSize);
        _naturalSize = m.size;
    } @finally {
        GridMetricsFree(&m);
        _arranging = NO;
    }
    if (changed)
        [self invalidateIntrinsicContentSize];
}

// A line placement within the area: leading at its start, trailing at its end, center in the middle,
// fill the area; none leaves the view as it is (the caller's origin and size stay).
- (void) _place: (NSGridCellPlacement) placement within: (CGFloat) start length: (CGFloat) length natural: (CGFloat) natural
         origin: (CGFloat *) origin size: (CGFloat *) size {
    switch (placement) {
    case NSGridCellPlacementLeading:
        *origin = start;
        *size = natural;
        break;
    case NSGridCellPlacementTrailing:
        *origin = start + length - natural;
        *size = natural;
        break;
    case NSGridCellPlacementCenter:
        *origin = start + (length - natural) / 2;
        *size = natural;
        break;
    case NSGridCellPlacementFill:
        *origin = start;
        *size = length;
        break;
    default:
        break;
    }
}

// A view hidden only because its row or column is hidden is shown again with them.
- (void) _hideView: (BOOL) hide ofCell: (NSGridCell *) cell {
    NSView *view = [cell contentView];

    if (hide && ![view isHidden]) {
        [view setHidden: YES];
        [cell _setHiddenByGrid: YES];
    } else if (!hide && [cell _hiddenByGrid]) {
        [view setHidden: NO];
        [cell _setHiddenByGrid: NO];
    }
}

- (NSSize) intrinsicContentSize {
    GridMetrics m;
    NSSize size;

    [self _measure: &m];
    size = m.size;
    GridMetricsFree(&m);
    return size;
}

- (NSSize) fittingSize {
    return [self intrinsicContentSize];
}

// -layout of the base class only clears the need for layout, so it comes first: a content view that
// invalidates its intrinsic size while it is placed asks for another pass.
- (void) layout {
    [super layout];
    [self _arrange];
}

// The cells' views are placed by the grid view, not by their autoresizing masks.
- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    for (NSView *view in [self subviews])
        if ([self cellForView: view] == nil)
            [view resizeWithOldSuperviewSize: oldSize];
    [self _arrange];
}

- (void) _subviewIntrinsicContentSizeDidChange: (NSView *) subview {
    if ([self cellForView: subview] == nil)
        return;
    if (_arranging)
        [self setNeedsLayout: YES];
    else
        [self _arrangementChanged];
}

@end
