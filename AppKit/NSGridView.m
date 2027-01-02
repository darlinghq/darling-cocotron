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
#import <AppKit/NSLayoutGuide.h>
#import "NSLayoutConstraintInternal.h"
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
- (void) _arrangementChanged: (unsigned) settles;
- (void) _cellChanged: (NSGridCell *) cell settlesX: (BOOL) settlesX;
- (BOOL) _isCellHidden: (NSGridCell *) cell;
- (void) _hideOrShowContentOfLine: (id) line;
@end

// What a change settles (-_settle:), also the stale axes in _settleState with its other bits.
enum { GridSettlesX = 1, GridSettlesY = 2, GridSettlesBoth = 3, GridLaidOut = 4, GridKeepsFirstLayoutStale = 8, GridAddingConstraint = 16 };

@interface NSGridCell ()
- (void) _setRow: (NSGridRow *) row column: (NSGridColumn *) column;
- (NSInteger) _columnSpan;
- (NSInteger) _rowSpan;
- (void) _setColumnSpan: (NSInteger) columnSpan rowSpan: (NSInteger) rowSpan;
- (void) _dropContent;
- (void) _checkNotHeldByAnotherCell: (NSView *) view grid: (NSGridView *) grid;
- (BOOL) _emptyAtFirstLayout;
- (void) _setEmptyAtFirstLayout: (BOOL) flag;
- (NSLayoutGuide *) _areaGuide;
@end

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
- (NSLayoutGuide *) _guide;
@end

@interface NSGridColumn ()
- (void) _setGridView: (NSGridView *) gridView;
- (NSLayoutGuide *) _guide;
@end

// The line's private layout guide (not in the grid view's layoutGuides), kept as long as the line.
static NSLayoutGuide *LineGuide(NSLayoutGuide **guide, NSGridView *gridView) {
    if (*guide == nil) {
        *guide = [[NSLayoutGuide alloc] init];
        [*guide setOwningView: gridView];
    }
    return *guide;
}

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
    [_areaGuide release];
    [super dealloc];
}

// A merged cell's area, kept as long as the cell, as a constraint the app keeps may name it.
- (NSLayoutGuide *) _areaGuide {
    return LineGuide(&_areaGuide, [_row gridView]);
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
    [old release];
}

// A view of this grid view that another cell holds, or one inside that cell's content view, cannot
// be taken. A view held by a cell of another grid view is taken from it (its cell goes empty). So is one that a
// cell of this grid view still holds after it was taken out of the grid view: not measured on macOS.
- (void) _checkNotHeldByAnotherCell: (NSView *) view grid: (NSGridView *) grid {
    NSGridCell *owner = [grid cellForView: view];

    if (owner != nil && owner != self)
        [NSException raise: NSInvalidArgumentException
                    format: @"Error: content view %@ is already being managed by GridView cell %p.  This is not supported.", view, owner];

    if (owner == nil)
        for (NSInteger row = 0; row < [grid numberOfRows]; row++)
            for (NSInteger column = 0; column < [grid numberOfColumns]; column++) {
                NSGridCell *holder = [grid _cellAtColumn: column row: row];

                if (holder != self && [holder contentView] == view)
                    [holder _dropContent];
            }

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
    BOOL filling = _contentView == nil, real = view != nil && view != EmptyContentView();

    // Setting the view a cell already holds adds it back if it was taken out of the grid view (not measured on macOS).
    if (view == _contentView && (!real || [view superview] == grid))
        return;
    // The cell may hold the only reference to it.
    [[view retain] autorelease];
    // The cell is already empty when the check raises, as on macOS.
    [self _dropContent];
    @try {
        if (view != nil && view != EmptyContentView() && grid != nil)
            [self _checkNotHeldByAnotherCell: view grid: grid];
        _contentView = [view retain];
        if (view != nil && view != EmptyContentView() && grid != nil) {
            if ([view superview] != grid)
                [grid addSubview: view];
            // The grid view places its content views with constraints (macOS 26.1, X57: 0 after adding).
            [view setTranslatesAutoresizingMaskIntoConstraints: NO];
            // A view put into a hidden line is hidden at once and shown with the line (X43 p10-out:6-7).
            if ([grid _isCellHidden: self])
                [view setHidden: YES];
            _emptyAtFirstLayout = NO;
        }
    } @finally {
        // Filling an empty cell settles x (X61 T:8, T:18), replacing a view does not (X59 R:72); emptying is unprobed.
        [grid _cellChanged: self settlesX: filling || !real];
    }
}

- (BOOL) _emptyAtFirstLayout {
    return _emptyAtFirstLayout;
}

- (void) _setEmptyAtFirstLayout: (BOOL) flag {
    _emptyAtFirstLayout = flag;
}

- (void) setXPlacement: (NSGridCellPlacement) placement {
    _xPlacement = placement;
    [[_row gridView] _cellChanged: self settlesX: placement != NSGridCellPlacementCenter];
}

- (void) setYPlacement: (NSGridCellPlacement) placement {
    _yPlacement = placement;
    [[_row gridView] _cellChanged: self settlesX: YES];
}

- (void) setRowAlignment: (NSGridRowAlignment) alignment {
    _rowAlignment = alignment;
    [[_row gridView] _cellChanged: self settlesX: YES];
}

// Stored as given, whatever they name; activated at the next update (see -_activateCustomsOfCell:), and the ones
// left out deactivated at once (X70 chk-out:5).
- (void) setCustomPlacementConstraints: (NSArray *) constraints {
    constraints = constraints ? constraints : [NSArray array];
    if (constraints == _customPlacementConstraints)
        return;
    for (NSLayoutConstraint *old in _customPlacementConstraints)
        if ([constraints indexOfObjectIdenticalTo: old] == NSNotFound)
            [old setActive: NO];
    [_customPlacementConstraints release];
    _customPlacementConstraints = [constraints copy];
    [[_row gridView] _arrangementChanged];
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
    [_guide release];
    [super dealloc];
}

- (NSLayoutGuide *) _guide {
    return LineGuide(&_guide, _gridView);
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
    [_gridView _arrangementChanged: alignment == NSGridRowAlignmentFirstBaseline || alignment == NSGridRowAlignmentLastBaseline ? GridSettlesX : GridSettlesBoth];
}

- (void) setHeight: (CGFloat) height {
    _height = height;
    [_gridView _arrangementChanged];
}

- (void) setTopPadding: (CGFloat) padding {
    _topPadding = padding;
    [_gridView _arrangementChanged: GridSettlesX];
}

- (void) setBottomPadding: (CGFloat) padding {
    _bottomPadding = padding;
    [_gridView _arrangementChanged];
}

- (void) setHidden: (BOOL) hidden {
    _hidden = hidden;
    [_gridView _hideOrShowContentOfLine: self];
    [_gridView _arrangementChanged: hidden ? GridSettlesX : GridSettlesBoth];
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

- (void) dealloc {
    [_guide release];
    [super dealloc];
}

- (void) _setGridView: (NSGridView *) gridView {
    _gridView = gridView;
}

- (NSLayoutGuide *) _guide {
    return LineGuide(&_guide, _gridView);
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
    [_gridView _arrangementChanged: GridSettlesY];
}

- (void) setLeadingPadding: (CGFloat) padding {
    _leadingPadding = padding;
    [_gridView _arrangementChanged: GridSettlesY];
}

- (void) setTrailingPadding: (CGFloat) padding {
    _trailingPadding = padding;
    [_gridView _arrangementChanged];
}

- (void) setHidden: (BOOL) hidden {
    _hidden = hidden;
    [_gridView _hideOrShowContentOfLine: self];
    [_gridView _arrangementChanged: hidden ? GridSettlesY : GridSettlesBoth];
}

@end

// QUIRK: the properties of a new grid view read leading and top (placements 2 and 2), no row
// alignment (1) and 6 points of row and column spacing; those of a new row, column and cell read
// inherited (0). The documentation gives no defaults. Evidence: black-box observation of the
// properties of a new grid view, row, column and cell on macOS 26.1 (tier 2; probe P21 of the
// research notes).
// Test: tests/appkit-grid-view.m (testDefaults, quirk defaults)
static const CGFloat DefaultSpacing = 6;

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
    return grid;
}

+ (instancetype) gridViewWithViews: (NSArray *) rows {
    NSGridView *grid = [[[self alloc] initWithFrame: NSZeroRect] autorelease];

    grid->_arranging = YES;
    for (NSArray *views in rows)
        [grid addRowWithViews: views];
    grid->_arranging = NO;
    [grid _arrangementChanged];
    grid->_settleState = GridSettlesBoth;
    return grid;
}

- (void) setXPlacement: (NSGridCellPlacement) placement {
    _xPlacement = placement;
    [self _arrangementChanged: GridKeepsFirstLayoutStale | GridSettlesBoth];
}

- (void) setYPlacement: (NSGridCellPlacement) placement {
    _yPlacement = placement;
    [self _arrangementChanged: GridKeepsFirstLayoutStale | (placement == NSGridCellPlacementBottom ? GridSettlesX : GridSettlesBoth)];
}

- (void) setRowAlignment: (NSGridRowAlignment) alignment {
    _rowAlignment = alignment;
    [self _arrangementChanged];
}

- (void) setRowSpacing: (CGFloat) spacing {
    _rowSpacing = spacing;
    [self _arrangementChanged: GridKeepsFirstLayoutStale | GridSettlesBoth];
}

- (void) setColumnSpacing: (CGFloat) spacing {
    _columnSpacing = spacing;
    [self _arrangementChanged: GridKeepsFirstLayoutStale | GridSettlesBoth];
}

- (void) _setUpGridView {
    _gridRows = [[NSMutableArray alloc] init];
    _gridColumns = [[NSMutableArray alloc] init];
    _xPlacement = NSGridCellPlacementLeading;
    _yPlacement = NSGridCellPlacementTop;
    _rowAlignment = NSGridRowAlignmentNone;
    _rowSpacing = _columnSpacing = DefaultSpacing;
    _listedConstraints = [[NSMutableArray alloc] init];
    _engineConstraints = [[NSMutableArray alloc] init];
    _engineGuides = [[NSMutableArray alloc] init];
    _reusable = [[NSMutableDictionary alloc] init];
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
    if ((self = [super initWithCoder: coder]) != nil) {
        [self _setUpGridView];
        _settleState = GridSettlesBoth;
    }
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
    // Removing constraints here, as NSView's -dealloc would, flags updates that settle nothing.
    _flagDepth++;
    // Before the cells release their views: no constraint may name a freed one.
    [NSLayoutConstraint deactivateConstraints: [self constraints]];
    for (NSLayoutConstraint *constraint in _engineConstraints)
        [constraint _detachFromOwner: self];
    [_engineConstraints release];
    [_engineGuides release];
    [_listedConstraints release];
    _listedConstraints = nil;
    [_reusable release];
    _reusable = nil;
    [_gridRows release];
    _gridRows = nil;
    [_gridColumns release];
    _gridColumns = nil;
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
    [self _arrangementChanged: GridSettlesBoth];
}

- (void) _arrangementChanged: (unsigned) settles {
    if (_arranging)
        return;
    [self _settle: settles];
    _flagDepth++;
    [self setNeedsUpdateConstraints: YES];
    _flagDepth--;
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
    unsigned settles = index == (NSInteger) [_gridRows count] ? GridSettlesBoth : GridSettlesX;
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
        [self _arrangementChanged: settles];
    }
    return row;
}

static const char RemovedGuidesKey;

static BOOL IsSolvedOn(NSArray *constraints, NSLayoutGuide *guide) {
    for (NSLayoutConstraint *constraint in constraints)
        if ([constraint _solverItem] == guide)
            return YES;
    return NO;
}

// QUIRK: a grid constraint the app deactivated and activated again is no longer the grid's (X59 R:25-26): it outlives
// the removal of its line, active and listed (X72 item 1: 55, then 37 after removeRowAtIndex:1). The removed line's
// guide and its cells' areas it may be solved on are kept here, and laid out by each update while a constraint of the
// grid view is solved on them (-_layOutRemovedGuides). Not documented. Evidence: black-box Mac probe X72 (macOS 26.1).
- (void) _keepGuidesOfLine: (id) line cells: (NSArray *) cells {
    NSMutableArray *removed = objc_getAssociatedObject(self, &RemovedGuidesKey);
    NSArray *constraints = [self constraints];

    if (removed == nil) {
        removed = [NSMutableArray array];
        objc_setAssociatedObject(self, &RemovedGuidesKey, removed, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (IsSolvedOn(constraints, [line _guide]))
        [removed addObject: [line _guide]];
    for (NSGridCell *cell in cells)
        if (IsSolvedOn(constraints, [cell _areaGuide]))
            [removed addObject: [cell _areaGuide]];
}

// After the rebuild has removed the grid view's own constraints on removed lines: a guide still solved on is laid out
// (free, so its constraints hold where they are), one no longer solved on is forgotten.
- (void) _layOutRemovedGuides {
    NSMutableArray *removed = objc_getAssociatedObject(self, &RemovedGuidesKey);
    NSArray *constraints = [self constraints];

    for (NSLayoutGuide *guide in [[removed copy] autorelease])
        if (IsSolvedOn(constraints, guide))
            [_engineGuides addObject: guide];
        else
            [removed removeObjectIdenticalTo: guide];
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

    [self _keepGuidesOfLine: row cells: cells];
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
    unsigned settles = index == (NSInteger) [_gridColumns count] ? GridSettlesBoth : GridSettlesY;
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
        [self _arrangementChanged: settles];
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
    NSMutableArray *cells = [NSMutableArray array];
    NSInteger row;

    for (row = 0; row < [self numberOfRows]; row++)
        [cells addObject: [self _cellAtColumn: index row: row]];
    [self _keepGuidesOfLine: column cells: cells];
    for (row = 0; row < [self numberOfRows]; row++) {
        NSGridCell *cell = [self _cellAtColumn: index row: row];

        [cell _dropContent];
        [cell _setRow: nil column: nil];
    }
    for (NSGridRow *gridRow in _gridRows)
        [[gridRow _cells] removeObjectAtIndex: index];
    [column _setGridView: nil];
    [_gridColumns removeObjectAtIndex: index];
    [self _arrangementChanged: GridSettlesY];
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
    [self _arrangementChanged: GridSettlesY];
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
    // Before the first layout a merge keeps it stale (X43 p05-out:11-21, X68 item 1: the span's first line absorbs).
    [self _arrangementChanged: GridKeepsFirstLayoutStale |
        (hRange.length > 1 && vRange.length == 1 ? GridSettlesX : hRange.length == 1 && vRange.length > 1 ? GridSettlesY : GridSettlesBoth)];
}

#pragma mark - Constraints

// QUIRK: the listed constraints name items macOS does not expose: a line's start is the grid view's edge
// (Leading, Top) for an unpadded first visible line, else the grid view with attribute 0 (nil.0 when padded);
// a line's end and centre are nil.0. Per content view and axis, constant 0: Leading (Top) start == near (1000),
// end >= far (1000), end <= far (249); Trailing (Bottom) the mirror; Center centre == centre (1000) with both
// containments and both sizings; None both containments and sizings; Fill start == near and end == far. A line
// with an explicit size lists nil.0 == nil.0 (its size, 1000) and no sizings; one with no content view lists
// start == nil.0 (the grid view's Bottom for an empty last row; the first and middle row forms are unverified).
// layoutGuides is empty; spacing, padding and the edge ties are unlisted. Evidence: black-box Mac probes X57 O:7-66, O:263, O:338-362, X58 Q:57-279, Q:384-476,
// X60 S:5-28 and X61 T:43-61 (macOS 26.1, tier 2). Test: tests/appkit-grid-view-layout.m
typedef struct {
    BOOL rows;
    NSLayoutAttribute near, far, center, size;
    NSString *nearPlacement, *farPlacement, *nearContainment, *farContainment, *sizing, *centering, *explicitSize, *emptySize;
} GridAxis;

static const GridAxis ColumnAxis = { NO, NSLayoutAttributeLeading, NSLayoutAttributeTrailing, NSLayoutAttributeCenterX,
    NSLayoutAttributeWidth, @"GridView_leading_placement", @"GridView_trailing_placement", @"GridView.leading_containment",
    @"GridView.trailing_containment", @"GridView.column_sizing", @"GridView_X_centering", @"NSGridColumn.explicit_size",
    @"NSGridColumn.empty_size" };
static const GridAxis RowAxis = { YES, NSLayoutAttributeTop, NSLayoutAttributeBottom, NSLayoutAttributeCenterY, NSLayoutAttributeHeight,
    @"GridView_top_placement", @"GridView_bottom_placement", @"GridView.top_containment", @"GridView.bottom_containment",
    @"GridView.row_sizing", @"GridView_Y_centering", @"NSGridRow.explicit_size", @"NSGridRow.empty_size" };

// Each sizing is repeated just above itself for lines that do not end the axis, so those fit their content
// and the last line takes the extra space of a grid view larger than its content (X57 B:17-21, X61 T:32).
static const NSLayoutPriority SettledHugPriority = 249.5;
static const NSLayoutPriority SizingPriority = 249;
static const NSLayoutPriority BaselinePlacementPriority = 650;
static const NSLayoutPriority PlacementYieldPriority = 999.5;
// Above the yield, so a custom on a cell stretches the cell past its area instead of moving the grid view's far edge
// (X71 item 1: a 210 wide, the grid 206); and above an app's size constraint up to 999.9, which leaves the grid at its
// content width (X73 items 1-2). Only a required one moves the edge.
static const NSLayoutPriority FarEdgePriority = 999.99;

static CGFloat Padding(id line, const GridAxis *axis, BOOL near) {
    if (axis->rows)
        return near ? [(NSGridRow *) line topPadding] : [(NSGridRow *) line bottomPadding];
    return near ? [(NSGridColumn *) line leadingPadding] : [(NSGridColumn *) line trailingPadding];
}

static CGFloat ExplicitSize(id line, const GridAxis *axis) {
    return axis->rows ? [(NSGridRow *) line height] : [(NSGridColumn *) line width];
}

// A line's start as listed: the grid view's edge for an unpadded first visible line, else attribute 0 (nil when padded).
static id LineStart(NSGridView *grid, id line, NSArray *visible, const GridAxis *axis, NSLayoutAttribute *attribute) {
    BOOL edge = line == [visible objectAtIndex: 0], padded = edge && Padding(line, axis, YES) != 0;

    *attribute = edge && !padded ? axis->near : NSLayoutAttributeNotAnAttribute;
    return padded ? nil : grid;
}

static NSArray *VisibleLines(NSArray *lines) {
    NSMutableArray *visible = [NSMutableArray array];

    for (id line in lines)
        if (![line isHidden])
            [visible addObject: line];
    return visible;
}

// The first and last visible lines a cell spans; NO when its first line is hidden.
// A merged cell goes with its first line: hidden, it hides and drops the cell even if later lines show (X68 item 2).
static BOOL SpannedLines(NSArray *lines, NSInteger origin, NSInteger span, id *first, id *last) {
    NSArray *spanned = [[lines objectAtIndex: origin] isHidden] ? [NSArray array] : VisibleLines([lines subarrayWithRange: NSMakeRange(origin, span)]);

    *first = [spanned firstObject];
    *last = [spanned lastObject];
    return *first != nil;
}

// Read only while laying out, never after -dealloc started.
- (NSArray *) _layoutEngineGuides {
    return _engineGuides;
}

- (NSArray *) _layoutEngineConstraints {
    return _engineConstraints;
}

- (void) _addEngineConstraint: (NSLayoutConstraint *) constraint priority: (NSLayoutPriority) priority {
    [constraint setPriority: priority];
    [constraint _attachToOwner: self];
    [_engineConstraints addObject: constraint];
}

// Not the constant: a kept constraint whose constant the app changed is reused with the built one (X64 item 3).
static NSString *IdentityKey(id item, NSLayoutAttribute attribute, NSLayoutRelation relation, id view, NSLayoutAttribute side,
                             id guide, NSLayoutPriority priority, NSString *identifier) {
    return [NSString stringWithFormat: @"%p %ld %ld %p %ld %p %g %@", item, (long) attribute, (long) relation, view, (long) side, guide,
                                       (double) priority, identifier];
}

// Listed, as macOS shows it (item, attribute), and solved on the guide's edge of the same side as the view's.
- (void) _list: (id) item attribute: (NSLayoutAttribute) attribute relatedBy: (NSLayoutRelation) relation view: (NSView *) view
          side: (NSLayoutAttribute) side guide: (NSLayoutGuide *) guide constant: (CGFloat) constant priority: (NSLayoutPriority) priority
    identifier: (NSString *) identifier {
    NSString *key = IdentityKey(item, attribute, relation, view, side, guide ? guide : item, priority, identifier);
    NSLayoutConstraint *constraint = [_reusable objectForKey: key];

    if (constraint != nil) {
        [constraint setConstant: constant];
        [_listedConstraints addObject: constraint];
        [_reusable removeObjectForKey: key];
        return;
    }
    constraint = [[[NSLayoutConstraint alloc] _initWithItem: item attribute: attribute relatedBy: relation toItem: view
        attribute: side multiplier: 1 constant: constant solverItem: guide solverAttribute: side] autorelease];
    [constraint setPriority: priority];
    [constraint setIdentifier: identifier];
    [_listedConstraints addObject: constraint];
    [self addConstraint: constraint];
}

// Not listed: the first line starts at the grid view's edge, each next one a spacing after the previous, and
// the last ends at the far edge (FarEdgePriority).
- (void) _arrangeLines: (NSArray *) visible axis: (const GridAxis *) axis {
    CGFloat spacing = axis->rows ? _rowSpacing : _columnSpacing;
    id previous = nil;

    for (id line in visible) {
        CGFloat gap = previous ? Padding(previous, axis, NO) + spacing : 0;

        [_engineGuides addObject: [line _guide]];
        [self _addEngineConstraint: [NSLayoutConstraint constraintWithItem: [line _guide] attribute: axis->near relatedBy: NSLayoutRelationEqual
                                       toItem: previous ? [previous _guide] : self attribute: previous ? axis->far : axis->near
                                   multiplier: 1 constant: gap + Padding(line, axis, YES)]
                          priority: NSLayoutPriorityRequired];
        previous = line;
    }
    if (previous != nil)
        [self _addEngineConstraint: [NSLayoutConstraint constraintWithItem: self attribute: axis->far relatedBy: NSLayoutRelationEqual
                                       toItem: [previous _guide] attribute: axis->far multiplier: 1 constant: Padding(previous, axis, NO)]
                          priority: FarEdgePriority];
}

// One side of a cell held inside its line (solved on the area when given, so a required custom can break it): the containment and, unless the line has an explicit size, the 249 sizing.
// Unlisted, the sizing again. Settled: just above itself, so the cell's lines go tight unless they end the axis.
// Stale: for a cell after the first line, in the sizings' tier at a tiny weight growing with the line, so of lines with
// as many sizings the earliest takes the extra space (X57 O:72-75, X59 R:32), else the one with fewest (X61 T:7).
- (void) _hold: (NSView *) view side: (NSLayoutAttribute) side item: (id) item attribute: (NSLayoutAttribute) attribute line: (id) line
        inside: (NSLayoutRelation) inside identifier: (NSString *) identifier from: (id) first to: (id) last visible: (NSArray *) visible
          axis: (const GridAxis *) axis area: (NSLayoutGuide *) area {
    NSLayoutGuide *guide = [line _guide];
    BOOL stale = (_settleState & (axis->rows ? GridSettlesY : GridSettlesX)) != 0;

    [self _list: item attribute: attribute relatedBy: inside view: view side: side guide: area ? area : guide constant: 0
         priority: NSLayoutPriorityRequired identifier: identifier];
    if (ExplicitSize(line, axis) != NSGridViewSizeForContent)
        return;
    // -inside: <= is -1, >= is 1
    [self _list: item attribute: attribute relatedBy: -inside view: view side: side guide: guide constant: 0 priority: SizingPriority
         identifier: axis->sizing];
    NSLayoutConstraint *again = [NSLayoutConstraint constraintWithItem: guide attribute: side relatedBy: -inside toItem: view
                                                             attribute: side multiplier: 1 constant: 0];

    if (!stale && last != [visible lastObject])
        [self _addEngineConstraint: again priority: SettledHugPriority];
    else if (stale && first != [visible objectAtIndex: 0]) {
        [again _setTierWeight: 1e-3 * [visible indexOfObjectIdenticalTo: first] / [visible count]];
        [self _addEngineConstraint: again priority: SizingPriority];
    }
}

// The cell's area, lines first to last, that its placements are solved on: a merged Center cell lists only the usual
// centering constraint (X43 p05-out:26, X68 item 5: M centred in 105..310); one object per cell, so a placement keeps
// its identity while customs come and go (X71 item 3).
- (NSLayoutGuide *) _areaOf: (NSGridCell *) cell from: (id) first to: (id) last axis: (const GridAxis *) axis
                    priority: (NSLayoutPriority) priority {
    NSLayoutGuide *area = [cell _areaGuide];

    if ([_engineGuides indexOfObjectIdenticalTo: area] == NSNotFound)
        [_engineGuides addObject: area];
    NSLayoutConstraint *near = [NSLayoutConstraint constraintWithItem: area attribute: axis->near relatedBy: NSLayoutRelationEqual
                                                               toItem: [first _guide] attribute: axis->near multiplier: 1 constant: 0];

    // Yielding, the near tie weighs more, so the 999.5 tier has one optimum: the area moves at its far end first.
    if (priority < NSLayoutPriorityRequired)
        [near _setTierWeight: 2];
    [self _addEngineConstraint: near priority: priority];
    [self _addEngineConstraint: [NSLayoutConstraint constraintWithItem: area attribute: axis->far relatedBy: NSLayoutRelationEqual
                                    toItem: [last _guide] attribute: axis->far multiplier: 1 constant: 0]
                      priority: priority];
    return area;
}

static BOOL OnAxis(NSLayoutAttribute attribute, const GridAxis *axis) {
    BOOL vertical = attribute == NSLayoutAttributeTop || attribute == NSLayoutAttributeBottom || attribute == NSLayoutAttributeHeight ||
                    attribute == NSLayoutAttributeCenterY || attribute == NSLayoutAttributeFirstBaseline ||
                    attribute == NSLayoutAttributeLastBaseline;

    return attribute != NSLayoutAttributeNotAnAttribute && vertical == axis->rows;
}

static BOOL HasCustomOnAxis(NSGridCell *cell, NSView *view, const GridAxis *axis) {
    for (NSLayoutConstraint *custom in [cell customPlacementConstraints])
        if (([custom firstItem] == view && OnAxis([custom firstAttribute], axis)) ||
            ([custom secondItem] == view && OnAxis([custom secondAttribute], axis)))
            return YES;
    return NO;
}

// QUIRK: a required custom placement constraint wins over the cell's own placement, which stays listed, active,
// required and the same object (X70 item 1, X71 items 2-3: at 20 with leading == grid.leading + 20 at 1000; at 999 and
// 500 the placement wins, the custom staying active); a centring on a Leading view is met by stretching it past its
// 100 wide column, the containment giving way (X71 item 1: {-2, 22}, {210, 16}). So placements and containments are
// solved on the cell's area, tied to its lines: required, or 999.5 on an axis a custom names the view on, which only
// a required custom beats; an unfixed line still grows to keep the ties (X70 item 1: t01 moved 15.5).
// Divergence, measured: with no intrinsic width to stretch, a required centring beats Leading here where X43
// p07-out:7 kept the placement. Unverified: customs on the 650 and 1000 placements of a baseline row's first cell.
- (void) _placeView: (NSView *) view cell: (NSGridCell *) cell placement: (NSGridCellPlacement) placement from: (id) first
                 to: (id) last visible: (NSArray *) visible axis: (const GridAxis *) axis {
    NSLayoutAttribute startAttribute;
    id start = LineStart(self, first, visible, axis, &startAttribute);
    NSLayoutGuide *area = [self _areaOf: cell from: first to: last axis: axis
                                priority: HasCustomOnAxis(cell, view, axis) ? PlacementYieldPriority : NSLayoutPriorityRequired];
    BOOL fill = placement == NSGridCellPlacementFill, trailing = placement == NSGridCellPlacementTrailing;
    BOOL center = placement == NSGridCellPlacementCenter, none = placement == NSGridCellPlacementNone;
    BOOL nearPinned = fill || !(trailing || center || none), farPinned = fill || trailing;

    if (nearPinned)
        [self _list: start attribute: startAttribute relatedBy: NSLayoutRelationEqual view: view side: axis->near
                guide: area constant: 0 priority: NSLayoutPriorityRequired identifier: axis->nearPlacement];
    if (farPinned)
        [self _list: nil attribute: NSLayoutAttributeNotAnAttribute relatedBy: NSLayoutRelationEqual view: view side: axis->far
                guide: area constant: 0 priority: NSLayoutPriorityRequired identifier: axis->farPlacement];
    if (center)
        [self _list: nil attribute: NSLayoutAttributeNotAnAttribute relatedBy: NSLayoutRelationEqual view: view side: axis->center
                guide: area constant: 0 priority: NSLayoutPriorityRequired identifier: axis->centering];
    if (!nearPinned)
        [self _hold: view side: axis->near item: start attribute: startAttribute line: first inside: NSLayoutRelationLessThanOrEqual
            identifier: axis->nearContainment from: first to: last visible: visible axis: axis area: area];
    if (!farPinned)
        [self _hold: view side: axis->far item: nil attribute: NSLayoutAttributeNotAnAttribute line: last
             inside: NSLayoutRelationGreaterThanOrEqual identifier: axis->farContainment from: first to: last visible: visible axis: axis
               area: area];
    // QUIRK: None lists no position; in a line larger than the view macOS solves it to the line's far end (X66 items 1-3:
    // a 40 wide view at 80 in a 120 column, at the bottom of a 60 high row; X58 Q:275), but a merged one to its near
    // end (X43 p05-out:23, X68 item 3: M at 105 in 105..310). Unlisted here, in the 249.5
    // tier: inside the containments it can always be met, fixes only the None view's free position, and at weight
    // 1e-6 costs nothing else. D8: a laid-out grid switched to right-to-left keeps its frames on macOS (X66) and, after
    // an update, mirrors only the cells of later columns (X67 item 4: b and d at -5); Darling mirrors every cell, as
    // macOS does for a grid created right-to-left (X67 item 4).
    if (none) {
        NSLayoutAttribute end = first == last ? axis->far : axis->near;
        NSLayoutConstraint *atEnd = [NSLayoutConstraint constraintWithItem: [(first == last ? last : first) _guide] attribute: end
                                                                 relatedBy: NSLayoutRelationEqual toItem: view attribute: end multiplier: 1 constant: 0];

        [atEnd _setTierWeight: 1e-6];
        [self _addEngineConstraint: atEnd priority: SettledHugPriority];
    }
}

// An explicit size fixes the line (X58 Q:384-413); a line with no content view gets size 0 (X60 S:21), shown for an
// empty last row as its start equal to the grid view's bottom (X61 T:53). Both are made anew on each update. A line a
// merged view only crosses counts as empty: derived from X43 p06-out:35-38 (17 constraints, the crossed last row 0
// high); a crossed row with cells of its own is sized by them alone (X69 item 3: 30 to 34 constraints, no
// empty_size), and so is a crossed column (X70 item 3: 18 constraints). Unverified: the shape, and a horizontal
// merge crossing a column with no cell of its own.
- (void) _sizeLines: (NSArray *) visible used: (NSSet *) used axis: (const GridAxis *) axis {
    for (id line in visible) {
        NSLayoutAttribute startAttribute;
        id start = LineStart(self, line, visible, axis, &startAttribute);
        BOOL lastRow = axis->rows && line == [visible lastObject], fixed = ExplicitSize(line, axis) != NSGridViewSizeForContent;
        NSLayoutConstraint *constraint;

        if (!fixed && [used containsObject: line])
            continue;
        if (fixed)
            constraint = [[NSLayoutConstraint alloc] _initWithItem: nil attribute: NSLayoutAttributeNotAnAttribute
                relatedBy: NSLayoutRelationEqual toItem: nil attribute: NSLayoutAttributeNotAnAttribute multiplier: 1
                constant: ExplicitSize(line, axis) solverItem: [line _guide] solverAttribute: axis->size];
        else
            constraint = [[NSLayoutConstraint alloc] _initWithItem: start attribute: startAttribute relatedBy: NSLayoutRelationEqual
                toItem: lastRow ? self : nil attribute: lastRow ? NSLayoutAttributeBottom : NSLayoutAttributeNotAnAttribute multiplier: 1
                constant: 0 solverItem: [line _guide] solverAttribute: lastRow ? NSLayoutAttributeTop : axis->size];
        [constraint setIdentifier: fixed ? axis->explicitSize : axis->emptySize];
        [_listedConstraints addObject: constraint];
        [self addConstraint: constraint];
        [constraint release];
    }
}

// The item's view (a guide's owning view) is, or is inside, a content view that was taken out of the grid view.
- (BOOL) _isRemovedContent: (id) item {
    NSView *view = [item isKindOfClass: [NSLayoutGuide class]] ? [(NSLayoutGuide *) item owningView] : item;

    for (NSGridRow *row in _gridRows)
        for (NSGridCell *cell in [row _cells]) {
            NSView *content = [cell contentView];

            if (content != nil && content != EmptyContentView() && [content superview] != self && [view isDescendantOf: content])
                return YES;
        }
    return NO;
}

// QUIRK: a placed cell's custom placement constraints, inactive after the setter, are the app's own objects activated
// at the next layout: listed in the grid view's constraints when they relate the cell to the grid view (24 to 25), in
// the one view's when they name only it, whichever view that is; the rebuild never removes or remakes them. Not
// documented. Evidence: black-box Mac probes X43 p07-out:4-15 and X70 items 1-2, chk-out:1-5 (macOS 26.1, tier 2).
// Test: tests/appkit-grid-view-layout.m (testCustomPlacementConstraints)
- (void) _activateCustomsOfCell: (NSGridCell *) cell {
    for (NSLayoutConstraint *custom in [cell customPlacementConstraints])
        if (![custom isActive] && ![self _isRemovedContent: [custom firstItem]] && ![self _isRemovedContent: [custom secondItem]])
            [custom setActive: YES];
}

- (NSGridRowAlignment) _alignmentOfCell: (NSGridCell *) cell {
    NSGridRowAlignment own = [cell rowAlignment], line = [[cell row] rowAlignment];

    return own != NSGridRowAlignmentInherited ? own : line != NSGridRowAlignmentInherited ? line : _rowAlignment;
}

// QUIRK: a cell of a baseline row is held inside its rows on both sides with both sizings; the row's first such cell
// is also placed by the row's (else the grid view's) yPlacement, at the row's top or bottom (Fill: both) at 650 or
// centred at 1000, and each next one has its baseline equal to the previous one's (one chain, identifier nil, each
// side naming its own cell's first or last baseline). A merged cell takes part with its first row, and the cell's own
// yPlacement is ignored. Not documented. Evidence: black-box Mac probes X58 Q:280-382, X59 R:13-21, X60 S:5-74, X43
// p06-out:4-38, X69 items 1-3 and X70 item 4 (macOS 26.1, tier 2). Divergence, measured: with the grid view's
// yPlacement set to Inherited macOS stretches the first cell as with Bottom (p06-out:25); Darling places it at the top.
// Test: tests/appkit-grid-view-layout.m (testBaselines)
- (void) _alignView: (NSView *) view cell: (NSGridCell *) cell placement: (NSGridCellPlacement) placement after: (NSView **) previous
          attribute: (NSLayoutAttribute *) previousBaseline baseline: (NSLayoutAttribute) baseline from: (id) first
                 to: (id) last visible: (NSArray *) visible {
    NSLayoutAttribute startAttribute;
    id start = LineStart(self, first, visible, &RowAxis, &startAttribute);
    BOOL fill = placement == NSGridCellPlacementFill;

    if (*previous == nil && placement == NSGridCellPlacementCenter)
        [self _list: nil attribute: NSLayoutAttributeNotAnAttribute relatedBy: NSLayoutRelationEqual view: view side: RowAxis.center
              guide: first == last ? [first _guide]
                     : [self _areaOf: cell from: first to: last axis: &RowAxis priority: NSLayoutPriorityRequired] constant: 0
           priority: NSLayoutPriorityRequired identifier: RowAxis.centering];
    else if (*previous == nil) {
        if (fill || placement != NSGridCellPlacementTrailing)
            [self _list: start attribute: startAttribute relatedBy: NSLayoutRelationEqual view: view side: NSLayoutAttributeTop
                  guide: [first _guide] constant: 0 priority: BaselinePlacementPriority identifier: RowAxis.nearPlacement];
        if (fill || placement == NSGridCellPlacementTrailing)
            [self _list: nil attribute: NSLayoutAttributeNotAnAttribute relatedBy: NSLayoutRelationEqual view: view
                   side: NSLayoutAttributeBottom guide: [last _guide] constant: 0 priority: BaselinePlacementPriority
             identifier: RowAxis.farPlacement];
    } else
        [self _list: *previous attribute: *previousBaseline relatedBy: NSLayoutRelationEqual view: view side: baseline guide: nil constant: 0
             priority: NSLayoutPriorityRequired identifier: nil];
    [self _hold: view side: NSLayoutAttributeTop item: start attribute: startAttribute line: first inside: NSLayoutRelationLessThanOrEqual
        identifier: RowAxis.nearContainment from: first to: last visible: visible axis: &RowAxis area: nil];
    [self _hold: view side: NSLayoutAttributeBottom item: nil attribute: NSLayoutAttributeNotAnAttribute line: last
         inside: NSLayoutRelationGreaterThanOrEqual identifier: RowAxis.farContainment from: first to: last visible: visible axis: &RowAxis
           area: nil];
    *previous = view;
    *previousBaseline = baseline;
}

- (NSGridCellPlacement) _placementOfCell: (NSGridCell *) cell axis: (const GridAxis *) axis {
    NSGridCellPlacement own = axis->rows ? [cell yPlacement] : [cell xPlacement];
    NSGridCellPlacement line = axis->rows ? [[cell row] yPlacement] : [[cell column] xPlacement];

    return own != NSGridCellPlacementInherited ? own : line != NSGridCellPlacementInherited ? line : axis->rows ? _yPlacement : _xPlacement;
}

// Whether every line the cell spans on either axis is hidden; NO for a cell outside the grid view.
- (BOOL) _isCellHidden: (NSGridCell *) cell {
    NSInteger column = [_gridColumns indexOfObjectIdenticalTo: [cell column]], row = [_gridRows indexOfObjectIdenticalTo: [cell row]];
    id first, last;

    return column != NSNotFound && row != NSNotFound && (!SpannedLines(_gridColumns, column, [cell _columnSpan], &first, &last) ||
                                                         !SpannedLines(_gridRows, row, [cell _rowSpan], &first, &last));
}

// QUIRK: hiding a line hides each content view of its cells at once; showing it shows each one, with no memory of
// what the app set and even while the other axis hides the cell (the view is then shown but not laid out). A view
// the app hides keeps its lines. Not documented. Evidence: black-box Mac probes X43 p04-out:9-44 and X67 items 1-3
// (macOS 26.1, tier 2). A merged view goes with its first line only (X43 p05-out:28-32, X68 item 2).
// Test: tests/appkit-grid-view-layout.m (testHiddenLines, testMergedCells)
- (void) _hideOrShowContentOfLine: (id) line {
    NSInteger column = [_gridColumns indexOfObjectIdenticalTo: line];
    NSArray *lines = column != NSNotFound ? _gridColumns : _gridRows;
    id first, last;

    for (NSGridRow *row in _gridRows)
        if (row == line || column != NSNotFound)
            for (NSGridCell *cell in column != NSNotFound ? [NSArray arrayWithObject: [[row _cells] objectAtIndex: column]] : [row _cells]) {
                NSView *view = [cell contentView];
                id origin = column != NSNotFound ? (id) [cell column] : (id) [cell row];
                NSInteger span = column != NSNotFound ? [cell _columnSpan] : [cell _rowSpan];

                if (view != nil && view != EmptyContentView())
                    [view setHidden: !SpannedLines(lines, [lines indexOfObjectIdenticalTo: origin], span, &first, &last)];
            }
}

// A cell change settles y unless the cell is in the last visible row (X58 Q:85-88, X59 R:66, R:72, X61 T:8-18).
- (void) _cellChanged: (NSGridCell *) cell settlesX: (BOOL) settlesX {
    NSInteger row = [_gridRows indexOfObjectIdenticalTo: [cell row]];
    id first, last = nil;

    if (row != NSNotFound)
        SpannedLines(_gridRows, row, [cell _rowSpan], &first, &last);
    [self _arrangementChanged: (settlesX ? GridSettlesX : 0) | (last != nil && last == [VisibleLines(_gridRows) lastObject] ? 0 : GridSettlesY)];
}

// QUIRK: a grid made by gridViewWithViews: or decoded lays out first with its extra space before the last line of
// each axis (stale) and keeps it until a change settles the axis: an outside -setNeedsUpdateConstraints:YES or
// constraint deactivation settles both, each setter what it settled on macOS (masks at the setters), and while a cell
// that was empty at the first layout stays empty nothing settles. A setter before the first layout settles both,
// except the grid's own placements and spacings and a merge (X68 item 1: spacings, then a merge, x still stale; y
// unverified). An app's -addConstraint: on the grid neither settles nor rebuilds it.
// Evidence: black-box Mac probes X57 B:2-21, X58 Q:37-502, Qn:13-17, X59 R:5-72, X60 S:60-121, X61 T:5-36, X65 items 1-3,
// X68 items 1 and 4 (macOS 26.1, tier 2). Divergences: Darling breaks ties toward the earliest line (macOS gave a grid-level Center
// tie to the middle one, T:31), settles y of a grid whose yPlacement was Center before its first layout (T:33-34),
// settles x when an empty (0,0) is filled (T:13-15), and lays out a filled gridViewWithNumberOfColumns:rows: grid
// settled (T:26-28). Test: tests/appkit-grid-view-settling.m
- (void) _settle: (unsigned) settles {
    if (!(_settleState & GridLaidOut)) {
        if (!(settles & GridKeepsFirstLayoutStale))
            _settleState &= ~GridSettlesBoth;
        return;
    }
    for (NSGridRow *row in _gridRows)
        for (NSGridCell *cell in [row _cells])
            if ([cell _emptyAtFirstLayout] && [cell row] == row)
                return;
    _settleState &= ~(settles & GridSettlesBoth);
}

- (void) setNeedsUpdateConstraints: (BOOL) flag {
    if (flag && (_settleState & GridAddingConstraint)) {
        [self setNeedsLayout: YES];
        return;
    }
    if (flag && _flagDepth == 0)
        [self _settle: GridSettlesBoth];
    [super setNeedsUpdateConstraints: flag];
}

// An added constraint is solved at the next layout without a rebuild (X65 item 1).
- (void) addConstraint: (NSLayoutConstraint *) constraint {
    unsigned char adding = _settleState & GridAddingConstraint;

    _settleState |= GridAddingConstraint;
    @try {
        [super addConstraint: constraint];
    } @finally {
        _settleState = (_settleState & ~GridAddingConstraint) | adding;
    }
}

// Untracks it, so the next update neither reuses nor removes it.
- (void) removeConstraint: (NSLayoutConstraint *) constraint {
    [_listedConstraints removeObjectIdenticalTo: constraint];
    [_reusable removeObjectsForKeys: [_reusable allKeysForObject: constraint]];
    [super removeConstraint: constraint];
}

// The unlisted constraints may not name a view outside the view tree, which the cell may free before the next update
// (the listed ones are deactivated by the removal itself). -addSubview: of a subview passes here too.
- (void) willRemoveSubview: (NSView *) view {
    BOOL placed = [self cellForView: view] != nil;

    for (NSUInteger i = [_engineConstraints count]; i-- > 0;) {
        NSLayoutConstraint *constraint = [_engineConstraints objectAtIndex: i];

        if ([constraint firstItem] == view || [constraint secondItem] == view) {
            [constraint _detachFromOwner: self];
            [_engineConstraints removeObjectAtIndex: i];
            placed = YES;
        }
    }
    if (placed) {
        [self _layoutEngineListsChanged];
        _flagDepth++;
        [self setNeedsUpdateConstraints: YES];
        _flagDepth--;
    }
    [super willRemoveSubview: view];
}

// A content view put back with -addSubview: is constrained again at the next update.
- (void) didAddSubview: (NSView *) view {
    if ([self cellForView: view] != nil) {
        _flagDepth++;
        [self setNeedsUpdateConstraints: YES];
        _flagDepth--;
    }
    [super didAddSubview: view];
}

// Rebuilt on every update: the listed constraints through -removeConstraint:/-addConstraint:, the others
// detached and attached here, as -removeConstraint: ignores constraints -constraints does not list.
- (void) _rebuildConstraints {
    for (NSLayoutConstraint *constraint in _engineConstraints)
        [constraint _detachFromOwner: self];
    [_engineConstraints removeAllObjects];
    [_engineGuides removeAllObjects];
    // QUIRK: an update keeps the same object for a listed constraint whose first item is not nil and whose
    // second item is a content view, if built again unchanged; the others are made anew. One removed from outside
    // (the app's -setActive:NO) is no longer the grid's: reactivated, it stays beside the grid's new one (X59 R:25-26).
    // Not documented. Evidence: black-box Mac probes X58 Qb:2-8 (8 of 24 kept across rowSpacing), X59 R:81-88
    // (near containments and sizings kept, Trailing and Bottom placements not), X61 T:38-41 (padded starts not
    // kept), X59 R:23-24 (a deactivated one is replaced), macOS 26.1, tier 2. Test: tests/appkit-grid-view-identity.m
    NSArray *previous = [[_listedConstraints copy] autorelease];

    [_listedConstraints removeAllObjects];
    for (NSLayoutConstraint *constraint in previous)
        if ([constraint firstItem] != nil && [constraint secondItem] != nil && [constraint secondItem] != self)
            [_reusable setObject: constraint forKey: IdentityKey([constraint firstItem], [constraint firstAttribute], [constraint relation],
                [constraint secondItem], [constraint secondAttribute], [constraint _solverItem], [constraint priority], [constraint identifier])];
        else
            [self removeConstraint: constraint];

    NSArray *columns = VisibleLines(_gridColumns), *rows = VisibleLines(_gridRows);
    NSMutableSet *usedColumns = [NSMutableSet set], *usedRows = [NSMutableSet set];

    [self _arrangeLines: columns axis: &ColumnAxis];
    [self _arrangeLines: rows axis: &RowAxis];
    for (NSUInteger rowIndex = 0; rowIndex < [_gridRows count]; rowIndex++) {
        NSGridRow *row = [_gridRows objectAtIndex: rowIndex];
        NSArray *cells = [row _cells];
        NSView *chained = nil;
        NSLayoutAttribute chainedBaseline = NSLayoutAttributeNotAnAttribute;

        for (NSUInteger columnIndex = 0; columnIndex < [cells count]; columnIndex++) {
            NSGridCell *cell = [cells objectAtIndex: columnIndex];
            NSView *view = [cell contentView];
            id firstColumn, lastColumn, firstRow, lastRow;

            // A merged cell is placed once, from its top-leading position; covered and empty cells get nothing.
            if ([cell row] != row || [cell column] != [_gridColumns objectAtIndex: columnIndex] ||
                !SpannedLines(_gridColumns, columnIndex, [cell _columnSpan], &firstColumn, &lastColumn) ||
                !SpannedLines(_gridRows, rowIndex, [cell _rowSpan], &firstRow, &lastRow))
                continue;
            if (view == nil || view == EmptyContentView()) {
                if (!(_settleState & GridLaidOut))
                    [cell _setEmptyAtFirstLayout: YES];
                continue;
            }
            // Placed like an empty cell, but the cell keeps the view: what macOS does with the cell is not measured.
            if ([view superview] != self)
                continue;
            NSGridRowAlignment alignment = [self _alignmentOfCell: cell];
            NSGridCellPlacement y = [self _placementOfCell: cell axis: &RowAxis];
            NSGridCellPlacement lineY = [row yPlacement] != NSGridCellPlacementInherited ? [row yPlacement] : _yPlacement;
            BOOL baseline = alignment == NSGridRowAlignmentFirstBaseline || alignment == NSGridRowAlignmentLastBaseline;

            [usedColumns addObject: firstColumn];
            [usedRows addObject: firstRow];
            [self _placeView: view cell: cell placement: [self _placementOfCell: cell axis: &ColumnAxis] from: firstColumn to: lastColumn
                     visible: columns axis: &ColumnAxis];
            if (baseline)
                [self _alignView: view cell: cell placement: lineY after: &chained attribute: &chainedBaseline
                        baseline: alignment == NSGridRowAlignmentLastBaseline ? NSLayoutAttributeLastBaseline : NSLayoutAttributeFirstBaseline
                            from: firstRow to: lastRow visible: rows];
            else
                [self _placeView: view cell: cell placement: y from: firstRow to: lastRow visible: rows axis: &RowAxis];
            [self _activateCustomsOfCell: cell];
        }
    }
    [self _sizeLines: columns used: usedColumns axis: &ColumnAxis];
    [self _sizeLines: rows used: usedRows axis: &RowAxis];
    [self removeConstraints: [_reusable allValues]];
    [_reusable removeAllObjects];
    [self _layOutRemovedGuides];
    _settleState |= GridLaidOut;
}

// The rebuild's own -removeConstraint: calls settle nothing.
- (void) updateConstraints {
    _flagDepth++;
    @try {
        [self _rebuildConstraints];
    } @finally {
        _flagDepth--;
        // A layout made during the rebuild read half-made lists, and no later listed constraint may tell of the rest.
        [self _layoutEngineListsChanged];
    }
    // Last: the -removeConstraint: calls above flag the view again, and NSView's update clears the flag.
    [super updateConstraints];
}

@end
