/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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
#import "NSDelegateNotifications.h"
#import "NSViewDraggingImage-Private.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSBrowser.h>
#import <AppKit/NSBrowserCell.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSPasteboard.h>
#import <Foundation/NSIndexPath.h>
#import <Foundation/NSUserDefaults.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSMatrix.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSScroller.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSKeyedArchiver.h>
#import <AppKit/NSPrivateConstants.h>
#import "NSWeakOwner.h"
#import <AppKit/NSTypeSelect.h>
#include <math.h>

@interface NSBrowser (Private)
- (NSRect) frameOfScroller;
@end

@interface NSBrowser (ListGeometry)
- (NSScrollView *) createScrollViewAtIndex: (NSInteger) index;
- (NSMatrix *) _reloadColumn: (NSInteger) column preserveSelection: (BOOL) preserveSelection;
- (NSInteger) _effectiveVisibleColumns;
- (NSInteger) _wantedVisibleColumns;
- (BOOL) _usesColumnWidths;
- (void) _unloadAfterColumn: (NSInteger) column;
@end

NSString *const NSBrowserColumnConfigurationDidChangeNotification = @"NSBrowserColumnConfigurationDidChangeNotification";

@interface NSMatrix (NSBrowserEditing)
- (void) _editBrowserCellAtRow: (NSInteger) row withEvent: (NSEvent *) event select: (BOOL) select;
@end

@implementation NSBrowser

+ (Class) cellClass {
    Class registered = [self _registeredCellClassUpTo: [NSBrowser class]];
    return registered != Nil ? registered : [NSBrowserCell class];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        unsigned flags = [self allowsMultipleSelection] ? 0x80000000 : 0;
        flags |= [self allowsBranchSelection] ? 0x40000000 : 0;
        flags |= [self isTitled] ? 0x10000000 : 0;
        flags |= [self separatesColumns] ? 0x04000000 : 0;
        flags |= [self acceptsArrowKeys] ? 0x00100000 : 0;
        flags |= [self sendsActionOnArrowKeys] ? 0x00040000 : 0;
        flags |= [self allowsEmptySelection] ? 0 : 0x00020000;
        flags |= [self hasHorizontalScroller] ? 0x00010000 : 0;
        flags |= [self reusesColumns] ? 0x20000000 : 0;
        flags |= [self takesTitleFromPreviousColumn] ? 0x08000000 : 0;
        flags |= [self prefersAllColumnUserResizing] ? 0x00000002 : 0;
        [coder encodeInt: (int) flags forKey: @"NSBrFlags"];
        [coder encodeObject: [self titleOfColumn: 0] forKey: @"NSFirstColumnTitle"];
        [coder encodeInt: (int) [self numberOfVisibleColumns] forKey: @"NSNumberOfVisibleColumns"];
        if ([self maxVisibleColumns] != 0)
            [coder encodeInt: (int) [self maxVisibleColumns] forKey: @"NSMaxNumberOfVisibleColumns"];
        [coder encodeObject: [self pathSeparator] forKey: @"NSPathSeparator"];
        [coder encodeBool: [self allowsTypeSelect] forKey: @"NSAllowsTypeSelect"];
        [coder encodeInt: (int) [self columnResizingType] forKey: @"NSColumnResizingType"];
        [coder encodeInt: (int) [self minColumnWidth] forKey: @"NSMinColumnWidth"];
        if ([self defaultColumnWidth] >= 0)
            [coder encodeDouble: [self defaultColumnWidth] forKey: @"NSPreferedColumnWidth"]; // spelled like this
        if ([self rowHeight] > 0)
            [coder encodeDouble: [self rowHeight] forKey: @"NSBrowserRowHeight"];
        if ([[self columnsAutosaveName] length] != 0)
            [coder encodeObject: [self columnsAutosaveName] forKey: @"NSColumnsAutosaveName"];
        if (_cellPrototype != nil)
            [coder encodeObject: _cellPrototype forKey: @"NSCellPrototype"];
    }
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned flags = [keyed decodeIntForKey: @"NSBrFlags"];
        NSString *firstTitle =
                [keyed decodeObjectForKey: @"NSFirstColumnTitle"];

        NS_EXTRA(NSBrowser, self)->_explicitTitles = [NSMutableArray new];
        if (firstTitle != nil)
            [NS_EXTRA(NSBrowser, self)->_explicitTitles addObject: firstTitle];
        _titles = [NSMutableArray new];

        NS_EXTRA(NSBrowser, self)->_matrices = [NSMutableArray new];
        NS_EXTRA(NSBrowser, self)->_scrollViews = [NSMutableArray new];

        NS_EXTRA(NSBrowser, self)->_backgroundColor = [[NSColor whiteColor] copy];

        _matrixClass = [NSMatrix class];
        NS_EXTRA(NSBrowser, self)->_cellClass = [[self class] cellClass];
        _cellPrototype = nil;

        NS_EXTRA(NSBrowser, self)->_numberOfVisibleColumns =
                [keyed decodeIntForKey: @"NSNumberOfVisibleColumns"];
        NS_EXTRA(NSBrowser, self)->_selectedColumn = -1;
        NS_EXTRA(NSBrowser, self)->_clickedColumn = -1;
        NS_EXTRA(NSBrowser, self)->_clickedRow = -1;

        NS_EXTRA(NSBrowser, self)->_allowsMultipleSelection = (flags & 0x80000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_allowsEmptySelection = (flags & 0x00020000) ? NO : YES;
        NS_EXTRA(NSBrowser, self)->_allowsBranchSelection = (flags & 0x40000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_separatesColumns = (flags & 0x04000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_isTitled = (flags & 0x10000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_hasHorizontalScroller = (flags & 0x00010000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_horizontalScroller = nil; // not stored
        [self setHasHorizontalScroller: NS_EXTRA(NSBrowser, self)->_hasHorizontalScroller];
        NS_EXTRA(NSBrowser, self)->_acceptsArrowKeys = (flags & 0x00100000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_sendsActionOnArrowKeys = (flags & 0x00040000) ? YES : NO;

        NS_EXTRA(NSBrowser, self)->_takesTitleFromPreviousColumn = YES;

        NS_EXTRA(NSBrowser, self)->_pathSeparator = [[keyed decodeObjectForKey: @"NSPathSeparator"] copy];
        NS_EXTRA(NSBrowser, self)->_reusesColumns = (flags & 0x20000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_prefersAllColumnUserResizing = (flags & 0x00000002) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_maxVisibleColumns = [keyed decodeIntForKey: @"NSMaxNumberOfVisibleColumns"];
        NS_EXTRA(NSBrowser, self)->_columnResizingType = [keyed containsValueForKey: @"NSColumnResizingType"]
                                                                 ? [keyed decodeIntForKey: @"NSColumnResizingType"]
                                                                 : NSBrowserAutoColumnResizing;
        NS_EXTRA(NSBrowser, self)->_minColumnWidth = [keyed decodeIntForKey: @"NSMinColumnWidth"];
        NS_EXTRA(NSBrowser, self)->_defaultColumnWidth =
                [keyed containsValueForKey: @"NSPreferedColumnWidth"] ? [keyed decodeDoubleForKey: @"NSPreferedColumnWidth"] : -1;
        NS_EXTRA(NSBrowser, self)->_rowHeight = [keyed decodeDoubleForKey: @"NSBrowserRowHeight"];
        id prototype = [keyed decodeObjectForKey: @"NSCellPrototype"];
        if ([prototype isKindOfClass: [NSCell class]])
            [self setCellPrototype: prototype];
        if ([keyed containsValueForKey: @"NSAllowsTypeSelect"])
            [self setAllowsTypeSelect: [keyed decodeBoolForKey: @"NSAllowsTypeSelect"]];
        [self setColumnsAutosaveName: [keyed decodeObjectForKey: @"NSColumnsAutosaveName"]];
        [self tile];
    } else {
        NSInteger version = [coder versionForClassName: @"NSBrowser"];

        if (version < 60)
            [NSException raise: NSInvalidArgumentException
                        format: @"NSBrowser cannot decode class version %ld", (long) version];

        // Two objects (not mapped), then the cell prototype, the path separator, one more
        // object (not mapped), the action and double action, the matrix class, three
        // shorts (the last is the maximum number of visible columns; the others change when
        // the minimum column width is set, meaning not mapped) and the flag word: bit 29
        // reuses columns, 28 titled, 27 takes the title from the previous column, 17 does not
        // allow an empty selection, the others as in a keyed archive.
        id prototype = nil, separator = nil, unknownObject = nil;
        SEL action = NULL, doubleAction = NULL;
        Class matrixClass = Nil;
        short unknownShorts[2], maxVisibleColumns;
        int flags;

        [coder decodeObject];
        [coder decodeObject];
        [coder decodeValuesOfObjCTypes: "@@@::#sssi", &prototype, &separator, &unknownObject, &action,
                                        &doubleAction, &matrixClass, &unknownShorts[0], &unknownShorts[1],
                                        &maxVisibleColumns, &flags];
        NS_EXTRA(NSBrowser, self)->_pathSeparator = [separator copy];
        [separator release];
        [unknownObject release];

        NS_EXTRA(NSBrowser, self)->_explicitTitles = [NSMutableArray new];
        [NS_EXTRA(NSBrowser, self)->_explicitTitles addObject: @"Browser"];
        _titles = [NSMutableArray new];
        NS_EXTRA(NSBrowser, self)->_matrices = [NSMutableArray new];
        NS_EXTRA(NSBrowser, self)->_scrollViews = [NSMutableArray new];
        NS_EXTRA(NSBrowser, self)->_backgroundColor = [[NSColor whiteColor] copy];

        _matrixClass = matrixClass != Nil ? matrixClass : [NSMatrix class];
        if ([prototype isKindOfClass: [NSCell class]]) {
            _cellPrototype = prototype;
            NS_EXTRA(NSBrowser, self)->_cellClass = [prototype class];
        } else {
            [prototype release];
            NS_EXTRA(NSBrowser, self)->_cellClass = [[self class] cellClass];
        }
        [self setAction: action];
        [self setDoubleAction: doubleAction];
        NS_EXTRA(NSBrowser, self)->_maxVisibleColumns = maxVisibleColumns;
        NS_EXTRA(NSBrowser, self)->_numberOfVisibleColumns = 1;
        NS_EXTRA(NSBrowser, self)->_defaultColumnWidth = -1;
        NS_EXTRA(NSBrowser, self)->_columnResizingType = NSBrowserAutoColumnResizing;
        NS_EXTRA(NSBrowser, self)->_selectedColumn = -1;
        NS_EXTRA(NSBrowser, self)->_clickedColumn = -1;
        NS_EXTRA(NSBrowser, self)->_clickedRow = -1;

        NS_EXTRA(NSBrowser, self)->_allowsMultipleSelection = (flags & 0x80000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_allowsBranchSelection = (flags & 0x40000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_reusesColumns = (flags & 0x20000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_isTitled = (flags & 0x10000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_takesTitleFromPreviousColumn = (flags & 0x08000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_separatesColumns = (flags & 0x04000000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_acceptsArrowKeys = (flags & 0x00100000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_sendsActionOnArrowKeys = (flags & 0x00040000) ? YES : NO;
        NS_EXTRA(NSBrowser, self)->_allowsEmptySelection = (flags & 0x00020000) ? NO : YES;
        NS_EXTRA(NSBrowser, self)->_hasHorizontalScroller = (flags & 0x00010000) ? YES : NO;
        [self setHasHorizontalScroller: NS_EXTRA(NSBrowser, self)->_hasHorizontalScroller];

        [self tile];
    }
    return self;
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];

    NS_EXTRA(NSBrowser, self)->_explicitTitles = [NSMutableArray new];
    [NS_EXTRA(NSBrowser, self)->_explicitTitles addObject: @"Browser"];
    _titles = [NSMutableArray new];

    NS_EXTRA(NSBrowser, self)->_matrices = [NSMutableArray new];
    NS_EXTRA(NSBrowser, self)->_scrollViews = [NSMutableArray new];

    NS_EXTRA(NSBrowser, self)->_horizontalScroller = nil;
    NS_EXTRA(NSBrowser, self)->_backgroundColor = [[NSColor whiteColor] copy];
    _matrixClass = [NSMatrix class];
    NS_EXTRA(NSBrowser, self)->_cellClass = [[self class] cellClass];
    _cellPrototype = nil;

    // No maximum: as many columns as the width has room for. Observed defaults of macOS 10.14.4 and 26.7.3.
    NS_EXTRA(NSBrowser, self)->_numberOfVisibleColumns = 0;
    NS_EXTRA(NSBrowser, self)->_minColumnWidth = 100;
    NS_EXTRA(NSBrowser, self)->_defaultColumnWidth = -1;
    NS_EXTRA(NSBrowser, self)->_columnResizingType = NSBrowserAutoColumnResizing;
    NS_EXTRA(NSBrowser, self)->_clickedColumn = -1;
    NS_EXTRA(NSBrowser, self)->_clickedRow = -1;
    NS_EXTRA(NSBrowser, self)->_allowsMultipleSelection = NO;
    NS_EXTRA(NSBrowser, self)->_allowsEmptySelection = NO;
    NS_EXTRA(NSBrowser, self)->_allowsBranchSelection = NO;
    NS_EXTRA(NSBrowser, self)->_separatesColumns = NO;
    NS_EXTRA(NSBrowser, self)->_isTitled = YES;
    NS_EXTRA(NSBrowser, self)->_hasHorizontalScroller = NO;

    NS_EXTRA(NSBrowser, self)->_takesTitleFromPreviousColumn = YES;

    return self;
}

- (void) dealloc {
    objc_storeWeak(&_delegate, nil);
    objc_storeWeak(&NS_EXTRA(NSBrowser, self)->_target, nil);
    [_cellPrototype release];
    [NS_EXTRA(NSBrowser, self)->_explicitTitles release];
    [_titles release];
    [NS_EXTRA(NSBrowser, self)->_matrices release];
    [NS_EXTRA(NSBrowser, self)->_scrollViews release];
    [NS_EXTRA(NSBrowser, self)->_horizontalScroller release];
    [NS_EXTRA(NSBrowser, self)->_columnsAutosaveName release];
    [NS_EXTRA(NSBrowser, self)->_columnItems release];
    [NS_EXTRA(NSBrowser, self)->_columnWidths release];
    [NS_EXTRA(NSBrowser, self)->_pathSeparator release];
    [NS_EXTRA(NSBrowser, self)->_typeSelection release];
    [NS_EXTRA(NSBrowser, self)->_backgroundColor release];
    NS_EXTRA_FREE(NSBrowser, self);
    [super dealloc];
}

- (Class) cellClass {
    return NS_EXTRA(NSBrowser, self)->_cellClass;
}

- (id) cellPrototype {
    return _cellPrototype;
}

- (void) setCellPrototype: (NSCell *) cell {
    [cell retain];
    [_cellPrototype release];
    _cellPrototype = cell;
    if (cell != nil)
        NS_EXTRA(NSBrowser, self)->_cellClass = [cell class];
}

// The target and delegate are zeroing weak references, as the public documentation declares them
- target {
    return objc_loadWeak(&NS_EXTRA(NSBrowser, self)->_target);
}

- (SEL) action {
    return NS_EXTRA(NSBrowser, self)->_action;
}

- (void) setTarget: target {
    storeWeakOwner(&NS_EXTRA(NSBrowser, self)->_target, target);
}

- (void) setAction: (SEL) action {
    NS_EXTRA(NSBrowser, self)->_action = action;
}

- delegate {
    return objc_loadWeak(&_delegate);
}

- (NSColor *) backgroundColor {
    return NS_EXTRA(NSBrowser, self)->_backgroundColor;
}

- (SEL) doubleAction {
    return _doubleAction;
}

- (Class) matrixClass {
    return _matrixClass;
}

- (NSInteger) maxVisibleColumns {
    return NS_EXTRA(NSBrowser, self)->_maxVisibleColumns;
}

- (BOOL) hasHorizontalScroller {
    return NS_EXTRA(NSBrowser, self)->_hasHorizontalScroller;
}

- (BOOL) separatesColumns {
    return NS_EXTRA(NSBrowser, self)->_separatesColumns;
}

- (BOOL) isTitled {
    return NS_EXTRA(NSBrowser, self)->_isTitled;
}

- (BOOL) takesTitleFromPreviousColumn {
    return NS_EXTRA(NSBrowser, self)->_takesTitleFromPreviousColumn;
}

- (BOOL) allowsMultipleSelection {
    return NS_EXTRA(NSBrowser, self)->_allowsMultipleSelection;
}

- (BOOL) allowsBranchSelection {
    return NS_EXTRA(NSBrowser, self)->_allowsBranchSelection;
}

- (BOOL) allowsEmptySelection {
    return NS_EXTRA(NSBrowser, self)->_allowsEmptySelection;
}

- (BOOL) acceptsArrowKeys {
    return NS_EXTRA(NSBrowser, self)->_acceptsArrowKeys;
}

- (BOOL) sendsActionOnArrowKeys {
    return NS_EXTRA(NSBrowser, self)->_sendsActionOnArrowKeys;
}

- (BOOL) reusesColumns {
    return NS_EXTRA(NSBrowser, self)->_reusesColumns;
}

- (NSInteger) lastColumn {
    return [NS_EXTRA(NSBrowser, self)->_matrices count] - 1;
}

- (NSInteger) lastVisibleColumn {
    return [self firstVisibleColumn] + ([self _wantedVisibleColumns] - 1);
}

- (NSInteger) firstVisibleColumn {
    return NS_EXTRA(NSBrowser, self)->_firstVisibleColumn;
}

- (NSMatrix *) matrixInColumn: (NSInteger) column {
    if (column >= 0 && (NSUInteger) column < [NS_EXTRA(NSBrowser, self)->_matrices count])
        return [NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: column];

    return nil;
}

- (NSInteger) columnOfMatrix: (NSMatrix *) matrix {
    return [NS_EXTRA(NSBrowser, self)->_matrices indexOfObjectIdenticalTo: matrix];
}

- (NSString *) titleOfColumn: (NSInteger) column {
    id result;

    if (column < 0 || (NSUInteger) column >= [_titles count])
        result = @"";
    else {
        result = [_titles objectAtIndex: column];

        if (result == [NSNull null]) {
            if (column < [NS_EXTRA(NSBrowser, self)->_explicitTitles count])
                result = [NS_EXTRA(NSBrowser, self)->_explicitTitles objectAtIndex: column];
            else
                result = @"";
        }
    }

    return result;
}

- (NSArray *) selectedCells {
    return [[self matrixInColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn] selectedCells];
}

- selectedCell {
    return [self selectedCellInColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn];
}

- selectedCellInColumn: (NSInteger) column {
    return [[self matrixInColumn: column] selectedCell];
}

// This needs to be computed, manipulating individual cell state bypasses
// NS_EXTRA(NSBrowser, self)->_selectedColumn We should get rid of NS_EXTRA(NSBrowser, self)->_selectedColumn eventually
- (NSInteger) selectedColumn {
    NSInteger i, count = [NS_EXTRA(NSBrowser, self)->_matrices count];

    for (i = 0; i < count; i++) {
        NSMatrix *matrix = [NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: i];

        if ([matrix selectedCell] == nil)
            break;
    }

    return i - 1;
}

// The rows whose cells are selected in a column: an empty set when none is, nil for a column that is not loaded (observed on
// macOS 26.7.3 and Mac OS X 10.14.4; test: appkit-browser-selected-row-indexes).
- (NSIndexSet *) selectedRowIndexesInColumn: (NSInteger) column {
    NSMatrix *matrix = column >= 0 ? [self matrixInColumn: column] : nil;

    if (matrix == nil)
        return nil;

    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];

    for (NSCell *cell in [matrix selectedCells]) {
        NSInteger row, matrixColumn;

        if ([matrix getRow: &row column: &matrixColumn ofCell: cell])
            [indexes addIndex: row];
    }
    return indexes;
}

// Observed on macOS 26.7.3 and Mac OS X 10.14.4: an empty set clears the selection; a column that is not loaded is ignored; a
// browser that does not allow multiple selection selects the first row of the set only; one that does raises NSRangeException
// when a row is beyond the column's rows.
- (void) selectRowIndexes: (NSIndexSet *) indexes inColumn: (NSInteger) column {
    NSMatrix *matrix = column >= 0 ? [self matrixInColumn: column] : nil;

    if (matrix == nil)
        return;
    if ([indexes count] == 0) {
        // a radio-mode matrix that does not allow an empty selection ignores deselectAllCells, which is not what the caller asked for;
        // the cells stay highlighted otherwise, which is what selectedCells reports
        BOOL allowedEmpty = [matrix allowsEmptySelection];

        [matrix setAllowsEmptySelection: YES];
        [matrix deselectAllCells];
        [matrix setAllowsEmptySelection: allowedEmpty];
        for (NSCell *cell in [matrix cells])
            [cell setHighlighted: NO];
        [matrix setNeedsDisplay: YES];
        [self _reloadSelectionInColumn: column];
        return;
    }

    if (![self allowsMultipleSelection]) {
        [self selectRow: [indexes firstIndex] inColumn: column];
        return;
    }

    if ([indexes lastIndex] >= (NSUInteger) [matrix numberOfRows])
        [NSException raise: NSRangeException
                    format: @"*** -[NSBrowser selectRowIndexes:inColumn:]: index %lu beyond bounds [0 .. %ld]",
                            (unsigned long) [indexes lastIndex], (long) [matrix numberOfRows] - 1];

    [self selectRow: [indexes firstIndex] inColumn: column];

    NSUInteger row = [indexes indexGreaterThanIndex: [indexes firstIndex]];

    for (; row != NSNotFound; row = [indexes indexGreaterThanIndex: row])
        [[matrix cellAtRow: row column: 0] setHighlighted: YES];
    [matrix setNeedsDisplay: YES];
}

// Two NSBrowser methods that are not in the public headers, with the behaviour observed on macOS 26.7.3 and Mac OS X 10.14.4 (the
// same on both): the first records the column and row that clickedColumn and clickedRow then answer (-1 and -1 when there is no
// click), the second answers the view of a loaded column (the column's matrix) and nil for a column that is not loaded, also
// a negative one. Test: appkit-browser-private-column-selectors.
- (void) _setClickedColumn: (NSInteger) column clickedRow: (NSInteger) row {
    NS_EXTRA(NSBrowser, self)->_clickedColumn = (int) column;
    NS_EXTRA(NSBrowser, self)->_clickedRow = (int) row;
}

- (NSView *) _viewInColumn: (NSInteger) column {
    return column >= 0 ? [self matrixInColumn: column] : nil;
}

- (NSInteger) selectedRowInColumn: (NSInteger) column {
    return [[self matrixInColumn: column] selectedRow];
}

- (NSInteger) clickedColumn {
    return NS_EXTRA(NSBrowser, self)->_clickedColumn;
}

- (NSInteger) clickedRow {
    return NS_EXTRA(NSBrowser, self)->_clickedRow;
}

- (CGFloat) minColumnWidth {
    return (CGFloat) NS_EXTRA(NSBrowser, self)->_minColumnWidth;
}

- (void) setMinColumnWidth: (CGFloat) columnWidth {
    NS_EXTRA(NSBrowser, self)->_minColumnWidth = (int) MAX(0, columnWidth);
    [self tile];
}

- (CGFloat) defaultColumnWidth {
    return NS_EXTRA(NSBrowser, self)->_defaultColumnWidth;
}

- (void) setDefaultColumnWidth: (CGFloat) columnWidth {
    NS_EXTRA(NSBrowser, self)->_defaultColumnWidth = columnWidth;
    [self tile];
}

- (BOOL) autohidesScroller {
    return NS_EXTRA(NSBrowser, self)->_autohidesScroller;
}

- (void) setAutohidesScroller: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_autohidesScroller = flag;
    for (NSScrollView *scrollView in NS_EXTRA(NSBrowser, self)->_scrollViews)
        [scrollView setAutohidesScrollers: flag];
}

- (BOOL) prefersAllColumnUserResizing {
    return NS_EXTRA(NSBrowser, self)->_prefersAllColumnUserResizing;
}

- (void) setPrefersAllColumnUserResizing: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_prefersAllColumnUserResizing = flag;
}

- (CGFloat) rowHeight {
    return NS_EXTRA(NSBrowser, self)->_rowHeight;
}

- (void) setRowHeight: (CGFloat) rowHeight {
    NS_EXTRA(NSBrowser, self)->_rowHeight = MAX(0, rowHeight);
    if (rowHeight > 0) {
        for (NSMatrix *matrix in NS_EXTRA(NSBrowser, self)->_matrices) {
            NSSize cellSize = [matrix cellSize];
            cellSize.height = rowHeight;
            [matrix setCellSize: cellSize];
        }
    }
}

- (NSString *) columnsAutosaveName {
    return NS_EXTRA(NSBrowser, self)->_columnsAutosaveName ?: @"";
}

- (void) setColumnsAutosaveName: (NSString *) name {
    name = [name copy];
    [NS_EXTRA(NSBrowser, self)->_columnsAutosaveName release];
    NS_EXTRA(NSBrowser, self)->_columnsAutosaveName = name;
    if ([name length] > 0) {
        NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:
                                 [@"NSBrowser Columns " stringByAppendingString: name]];
        if (saved != nil) {
            [NS_EXTRA(NSBrowser, self)->_columnWidths release];
            NS_EXTRA(NSBrowser, self)->_columnWidths = [saved mutableCopy];
            [self tile];
        }
    }
}

- (NSBrowserColumnResizingType) columnResizingType {
    return NS_EXTRA(NSBrowser, self)->_columnResizingType;
}

- (void) setColumnResizingType: (NSBrowserColumnResizingType) type {
    NS_EXTRA(NSBrowser, self)->_columnResizingType = type;
    [self tile];
    [self setNeedsDisplay: YES];
}

- (nullable id) parentForItemsInColumn: (NSInteger) column {
    LOAD_DELEGATE;
    if (column == 0) {
        if ([_delegate respondsToSelector: @selector(rootItemForBrowser:)])
            return [_delegate rootItemForBrowser: self];
        return nil;
    }
    NSInteger selectedRow = [[self matrixInColumn: column - 1] selectedRow];
    if (selectedRow < 0)
        return nil;
    return [self itemAtRow: selectedRow inColumn: column - 1];
}

- (nullable id) itemAtRow: (NSInteger) row inColumn: (NSInteger) column {
    NSMutableArray *columnItems = NS_EXTRA(NSBrowser, self)->_columnItems;
    if (column < 0 || column >= [columnItems count])
        return nil;
    NSArray *items = [columnItems objectAtIndex: column];
    if (row < 0 || row >= [items count])
        return nil;
    id item = [items objectAtIndex: row];
    return item == [NSNull null] ? nil : item;
}

- (CGFloat) seperatorWidth {
    return 2;
}

- (CGFloat) titleHeight {
    return 20;
}

// The columns the program asked for, or all that fit when it gave no maximum
- (NSInteger) _wantedVisibleColumns {
    NSInteger wanted = NS_EXTRA(NSBrowser, self)->_numberOfVisibleColumns;
    return wanted > 0 ? wanted : [self _effectiveVisibleColumns];
}

- (NSInteger) _effectiveVisibleColumns {
    NSInteger visibleCols = NS_EXTRA(NSBrowser, self)->_numberOfVisibleColumns;
    CGFloat minWidth = MAX((CGFloat) NS_EXTRA(NSBrowser, self)->_minColumnWidth,
                           NS_EXTRA(NSBrowser, self)->_defaultColumnWidth);
    if (minWidth > 0 && [self bounds].size.width > 0) {
        NSInteger fitCols = MAX(1, (NSInteger) (([self bounds].size.width + [self seperatorWidth]) / (minWidth + [self seperatorWidth])));
        if (fitCols < visibleCols || visibleCols <= 0)
            visibleCols = fitCols;
    }
    return MAX(1, visibleCols);
}

- (BOOL) _usesColumnWidths {
    return NS_EXTRA(NSBrowser, self)->_columnWidths != nil &&
           NS_EXTRA(NSBrowser, self)->_columnResizingType != NSBrowserAutoColumnResizing;
}

- (NSRect) titleFrameOfColumn: (NSInteger) column {
    NSRect result;
    // Observed on macOS 10.14.4 and 26.7.3: the gap is there whatever separatesColumns says, and the widths are whole points.
    CGFloat columnGap = [self seperatorWidth];
    NSInteger visibleCols = [self _effectiveVisibleColumns];

    column -= [self firstVisibleColumn];

    result.size.width = floor(([self bounds].size.width - (visibleCols - 1) * columnGap) / visibleCols + 0.5);
    result.size.height = [self titleHeight];
    result.origin.x = column * (result.size.width + columnGap);
    // Columns that resize automatically share the width of the browser evenly.
    NSDictionary *widths = [self _usesColumnWidths] ? NS_EXTRA(NSBrowser, self)->_columnWidths : nil;
    if (widths != nil) {
        NSInteger first = [self firstVisibleColumn];
        NSInteger absolute = first + column;
        CGFloat baseWidth = result.size.width;
        for (NSInteger c = MIN(first, absolute); c < MAX(first, absolute); c++) {
            NSNumber *savedWidth = [widths objectForKey: [NSString stringWithFormat: @"%ld", (long) c]];
            if (savedWidth != nil)
                result.origin.x += (absolute >= first ? 1 : -1) * ([savedWidth doubleValue] - baseWidth);
        }
        NSNumber *savedWidth = [widths objectForKey: [NSString stringWithFormat: @"%ld", (long) absolute]];
        if (savedWidth != nil)
            result.size.width = [savedWidth doubleValue];
    }
    result.origin.y = [self bounds].size.height - result.size.height;

    return result;
}

- (NSRect) frameOfScrollerBorder {
    NSRect result = [self bounds];

    result = NSInsetRect(result, 2, 2);
    result.size.height = [NSScroller scrollerWidth];
    result = NSInsetRect(result, -2, -2);
    return result;
}

- (NSRect) frameOfScroller {
    NSRect result = [self frameOfScrollerBorder];

    return NSInsetRect(result, 2, 2);
}

- (NSRect) frameOfColumn: (NSInteger) column {
    NSRect result;
    NSRect titleFrame = [self titleFrameOfColumn: column];

    result.origin.x = titleFrame.origin.x;
    result.size.width = titleFrame.size.width;
    result.origin.y = [self bounds].origin.y;
    result.size.height = [self bounds].size.height;

    if ([self isTitled])
        result.size.height -= titleFrame.size.height + [self seperatorWidth];

    if ([self hasHorizontalScroller]) {
        result.origin.y += [self frameOfScrollerBorder].size.height;
        result.size.height -= [self frameOfScrollerBorder].size.height;
    }

    return result;
}

- (NSRect) frameOfInsideOfColumn: (NSInteger) column {
    // The scroll views exist once the browser has been tiled; loading a column before that makes them.
    NSSize size;
    if (![self _usesColumnWidths])
        size = [[self createScrollViewAtIndex: 0] contentSize];
    else
        size = [NSScrollView contentSizeForFrameSize: [self frameOfColumn: column].size
                              hasHorizontalScroller: NO hasVerticalScroller: YES borderType: NSBezelBorder];

    return NSMakeRect(0, 0, size.width, size.height);
}

- (void) setDelegate: delegate {
    // check delegate validity; no delegate is valid
    if (delegate != nil &&
        ![delegate respondsToSelector: @selector(browser:createRowsForColumn:inMatrix:)] &&
        ![delegate respondsToSelector: @selector(browser:numberOfChildrenOfItem:)])
        if (![delegate respondsToSelector: @selector(browser:
                                                   numberOfRowsInColumn:)] &&
            ![delegate respondsToSelector: @selector
                       (browser:willDisplayCell:atRow:column:)])
            [NSException raise: NSInternalInconsistencyException
                        format: @"-[NSBrowser setDelegate:] doesn't implement "
                                @"delegate methods"];

    // The delegate is an observer of the browser's notification.
    NSDelegateNotification notes[] = {
        {NSBrowserColumnConfigurationDidChangeNotification, @selector(browserColumnConfigurationDidChange:)},
        {nil, NULL}};

    NSDelegateNotificationsRemove(objc_loadWeak(&_delegate), self, notes);
    storeWeakOwner(&_delegate, delegate);
    NSDelegateNotificationsAdd(objc_loadWeak(&_delegate), self, notes);
    // The first column is loaded in -viewWillDraw, which only a view that needs display is sent.
    [self setNeedsDisplay: YES];
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color retain];
    [NS_EXTRA(NSBrowser, self)->_backgroundColor release];
    NS_EXTRA(NSBrowser, self)->_backgroundColor = color;
    BOOL draws = (color != nil && [color alphaComponent] > 0.0);
    for (NSScrollView *scrollView in NS_EXTRA(NSBrowser, self)->_scrollViews) {
        [scrollView setDrawsBackground: draws];
        if (color != nil)
            [scrollView setBackgroundColor: color];
        [scrollView setNeedsDisplay: YES];
    }
    [self setNeedsDisplay: YES];
}

- (void) setDoubleAction: (SEL) action {
    _doubleAction = action;
}

- (void) setMatrixClass: (Class) class {
    _matrixClass = class;
}

- (void) setCellClass: (Class) class {
    NS_EXTRA(NSBrowser, self)->_cellClass = class;
    [_cellPrototype release];
    _cellPrototype = nil;
}

- (void) setMaxVisibleColumns: (NSInteger) count {
    NS_EXTRA(NSBrowser, self)->_maxVisibleColumns = count;
    NS_EXTRA(NSBrowser, self)->_numberOfVisibleColumns = count;
    [self tile];
    [self setNeedsDisplay: YES];
}

- (void) setHasHorizontalScroller: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_hasHorizontalScroller = flag;
    if (flag) {
        if (NS_EXTRA(NSBrowser, self)->_horizontalScroller == nil) {
            NS_EXTRA(NSBrowser, self)->_horizontalScroller =
                    [[NSScroller alloc] initWithFrame: [self frameOfScroller]];
            [NS_EXTRA(NSBrowser, self)->_horizontalScroller setTarget: self];
            [NS_EXTRA(NSBrowser, self)->_horizontalScroller setAction: @selector(scrollViaScroller:)];
        }
    } else {
        [NS_EXTRA(NSBrowser, self)->_horizontalScroller release];
        NS_EXTRA(NSBrowser, self)->_horizontalScroller = nil;
    }
}

- (void) setSeparatesColumns: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_separatesColumns = flag;
    [self tile];
    [self setNeedsDisplay: YES];
}

- (void) setTitled: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_isTitled = flag;
    [self tile];
    [self setNeedsDisplay: YES];
}

- (void) setTakesTitleFromPreviousColumn: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_takesTitleFromPreviousColumn = flag;
}

- (void) setAllowsMultipleSelection: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_allowsMultipleSelection = flag;
}

- (void) setAllowsBranchSelection: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_allowsBranchSelection = flag;
}

- (void) setAllowsEmptySelection: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_allowsEmptySelection = flag;
}

- (void) setAcceptsArrowKeys: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_acceptsArrowKeys = flag;
}

- (void) setSendsActionOnArrowKeys: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_sendsActionOnArrowKeys = flag;
}

- (void) setReusesColumns: (BOOL) flag {
    NS_EXTRA(NSBrowser, self)->_reusesColumns = flag ? YES : NO;
}

- (void) setTitle: (NSString *) title ofColumn: (NSInteger) column {
    while ([NS_EXTRA(NSBrowser, self)->_explicitTitles count] <= column)
        [NS_EXTRA(NSBrowser, self)->_explicitTitles addObject: @""];

    [NS_EXTRA(NSBrowser, self)->_explicitTitles replaceObjectAtIndex: column withObject: title];
    [self setNeedsDisplay: YES];
}

- (void) _unloadAfterColumn: (NSInteger) column {
    while ([NS_EXTRA(NSBrowser, self)->_matrices count] > column + 1) {
        NSMatrix *matrix = [NS_EXTRA(NSBrowser, self)->_matrices lastObject];

        [matrix removeFromSuperview];
        [NS_EXTRA(NSBrowser, self)->_matrices removeLastObject];
        [_titles removeLastObject];
    }
    NSMutableArray *items = NS_EXTRA(NSBrowser, self)->_columnItems;
    while ((NSInteger) [items count] > column + 1)
        [items removeLastObject];

    [self setNeedsDisplay: YES];
    [self updateScroller];
}

- (void) _reloadSelectionInColumn: (NSInteger) column {
    NSMatrix *matrix = [self matrixInColumn: column];
    NSArray *selectedCells = [matrix selectedCells];

    [_cell autorelease];
    _cell = [[matrix selectedCell] retain];
    NS_EXTRA(NSBrowser, self)->_selectedColumn = column;

    // if multiple cells are selected, the display of that branch is invalid and
    // must be unloaded.
    if ([selectedCells count] > 1)
        [self _unloadAfterColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn];
    else if (_cell != nil && ![_cell isLeaf]) {
        [self reloadColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn + 1];
        [self _unloadAfterColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn + 1];

        if (NS_EXTRA(NSBrowser, self)->_selectedColumn == [self lastVisibleColumn])
            [self scrollColumnsRightBy: 1];
    } else if (_cell != nil) // valid cell, no following branch
        [self _unloadAfterColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn];

    [self scrollColumnToVisible: NS_EXTRA(NSBrowser, self)->_selectedColumn];
}

- (void) selectRow: (NSInteger) row inColumn: (NSInteger) column {
    // The delegate may do the selecting itself, also by calling this method.
    id delegate = [self delegate];
    if (!NS_EXTRA(NSBrowser, self)->_delegateSelectsRow &&
        [delegate respondsToSelector: @selector(browser:selectRow:inColumn:)]) {
        NS_EXTRA(NSBrowser, self)->_delegateSelectsRow = YES;
        BOOL selects = NO;
        @try {
            selects = [delegate browser: self selectRow: row inColumn: column];
        } @finally {
            NS_EXTRA(NSBrowser, self)->_delegateSelectsRow = NO;
        }
        if (!selects)
            return;
    }

    NS_EXTRA(NSBrowser, self)->_selectedColumn = column;

    if (column < [NS_EXTRA(NSBrowser, self)->_matrices count]) {
        NSMatrix *matrix = [self matrixInColumn: column];

#if 0
    if([self allowsMultipleSelection]){
     NSBrowserCell *theLuckyCell = [matrix cellAtRow:row column:0];

     // branch selection logic. "whether the user can 
     // select branch items when multiple selection is enabled"
     if ([self selectedCells] > 0 && theLuckyCell != [self selectedCell])
      if (![theLuckyCell isLeaf])
       if (![self allowsBranchSelection])
        return;
    }
#endif

        [matrix selectCellAtRow: row column: 0];
        [matrix scrollRectToVisible: [matrix cellFrameAtRow: row column: 0]];

        [self _reloadSelectionInColumn: column];
    }
}

// Moves the selection by an arrow key; with Shift the rows that are selected stay so.
- (void) _moveToRow: (NSInteger) row {
    NSInteger column = NS_EXTRA(NSBrowser, self)->_selectedColumn;
    NSMatrix *matrix = [self matrixInColumn: column];

    if ([matrix mode] == NSListModeMatrix && ([[[self window] currentEvent] modifierFlags] & NSShiftKeyMask)) {
        [matrix setSelectionFrom: row to: row anchor: row highlight: YES];
        [matrix scrollRectToVisible: [matrix cellFrameAtRow: row column: 0]];
        [self _reloadSelectionInColumn: column];
    } else {
        [self selectRow: row inColumn: column];
    }
    [self doClick: matrix];
}

- (NSString *) pathSeparator {
    return NS_EXTRA(NSBrowser, self)->_pathSeparator ?: @"/";
}

- (void) setPathSeparator: (NSString *) separator {
    NSString *copy = [separator copy];
    [NS_EXTRA(NSBrowser, self)->_pathSeparator release];
    NS_EXTRA(NSBrowser, self)->_pathSeparator = copy;
}

// QUIRK: the path to column 0, to a column that is not loaded and the one of a browser without a selection is empty; it does not
// consist of a separator. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2). Test: tests/appkit-browser-paths.m
- (NSString *) pathToColumn: (NSInteger) column {
    NSMutableString *path = [NSMutableString string];
    if (column > [self lastColumn] + 1)
        return path;
    for (NSInteger c = 0; c < column; c++) {
        NSCell *cell = [self selectedCellInColumn: c];
        if (cell == nil)
            break;
        [path appendString: [self pathSeparator]];
        [path appendString: [cell stringValue] ?: @""];
    }
    return path;
}

- (NSString *) path {
    return [self pathToColumn: [self selectedColumn] + 1];
}

// The row with the longest title that the path starts with, so that a title can contain the separator
- (NSInteger) _rowInColumn: (NSInteger) column startingPath: (NSString *) path titleLength: (NSUInteger *) titleLength {
    NSString *separator = [self pathSeparator];
    NSInteger row = 0, best = -1;

    *titleLength = 0;
    for (NSCell *cell in [[self matrixInColumn: column] cells]) {
        NSString *title = [cell stringValue];
        NSUInteger length = [title length];
        if (length > *titleLength && [path hasPrefix: title] &&
            (length == [path length] || [separator length] == 0 || [[path substringFromIndex: length] hasPrefix: separator])) {
            *titleLength = length;
            best = row;
        }
        row++;
    }
    return best;
}

// A path that starts with the separator begins at the first column, another one behind the current selection. What is found of a path
// stays selected. Observed on macOS 10.14.4 and 26.7.3: an empty path changes nothing, and the delegate is asked to select each title
// if it can. Test: tests/appkit-browser-paths.m
- (BOOL) setPath: (NSString *) path {
    NSString *separator = [self pathSeparator];
    NSInteger column = [self selectedColumn] + 1;

    if ([path length] == 0)
        return path != nil;
    if (![self isLoaded])
        [self loadColumnZero];
    if ([separator length] != 0 && [path hasPrefix: separator]) {
        path = [path substringFromIndex: [separator length]];
        column = 0;
        [self loadColumnZero];
        if ([path length] == 0)
            return YES;
    }

    id delegate = [self delegate];
    BOOL delegateSelects = [delegate respondsToSelector: @selector(browser:selectCellWithString:inColumn:)];
    while ([path length] != 0) {
        if ([self matrixInColumn: column] == nil)
            return NO;

        NSUInteger length = 0;
        NSInteger row = [self _rowInColumn: column startingPath: path titleLength: &length];
        if (row < 0) {
            NSRange end = [path rangeOfString: separator];
            length = end.location == NSNotFound ? [path length] : end.location;
        }
        if (delegateSelects) {
            if (![delegate browser: self selectCellWithString: [path substringToIndex: length] inColumn: column])
                return NO;
            // The delegate may have selected a cell of another title, or left that to the browser.
            if (row < 0 || [self selectedRowInColumn: column] >= 0)
                row = [self selectedRowInColumn: column];
        }
        if (row < 0)
            return NO;
        [self selectRow: row inColumn: column++];
        path = length + [separator length] < [path length] ? [path substringFromIndex: length + [separator length]] : @"";
    }
    return YES;
}

- (BOOL) allowsTypeSelect {
    return !NS_EXTRA(NSBrowser, self)->_disallowsTypeSelect;
}

- (void) setAllowsTypeSelect: (BOOL) allows {
    NS_EXTRA(NSBrowser, self)->_disallowsTypeSelect = !allows;
    [NS_EXTRA(NSBrowser, self)->_typeSelection release];
    NS_EXTRA(NSBrowser, self)->_typeSelection = nil;
}

- (BOOL) isLoaded {
    return [self matrixInColumn: 0] != nil;
}

- (NSInteger) numberOfVisibleColumns {
    return [self _effectiveVisibleColumns];
}

- (NSIndexPath *) indexPathForColumn: (NSInteger) column {
    if (column < 0 || column > [self lastColumn])
        return nil;
    NSMutableData *data = [NSMutableData dataWithLength: (NSUInteger) column * sizeof(NSUInteger)];
    NSUInteger *rows = [data mutableBytes];
    for (NSInteger c = 0; c < column; c++) {
        NSInteger row = [self selectedRowInColumn: c];
        if (row < 0)
            return nil;
        rows[c] = row;
    }
    return [NSIndexPath indexPathWithIndexes: rows length: column];
}

- (NSArray *) selectionIndexPaths {
    NSInteger column = [self selectedColumn];
    NSIndexPath *parent = [self indexPathForColumn: column];
    NSMutableArray *paths = [NSMutableArray array];
    NSIndexSet *indexes = [self selectedRowIndexesInColumn: column];
    if (parent != nil)
        for (NSUInteger row = [indexes firstIndex]; row != NSNotFound; row = [indexes indexGreaterThanIndex: row])
            [paths addObject: [parent indexPathByAddingIndex: row]];
    return paths;
}

- (NSIndexPath *) selectionIndexPath {
    return [[self selectionIndexPaths] firstObject];
}

- (void) setSelectionIndexPaths: (NSArray *) paths {
    NSIndexPath *path = [paths firstObject];
    NSUInteger length = [path length];
    if (length == 0) {
        if ([self isLoaded])
            [self loadColumnZero];
        return;
    }
    NSIndexPath *parent = [path indexPathByRemovingLastIndex];
    for (NSIndexPath *other in paths)
        if ([other length] != length || ![[other indexPathByRemovingLastIndex] isEqual: parent])
            [NSException raise: NSInvalidArgumentException format: @"the selected items of a browser must be in one column"];
    if (![self isLoaded])
        [self loadColumnZero];
    for (NSUInteger i = 0; i + 1 < length; i++) {
        NSUInteger row = [path indexAtPosition: i];
        if ([self loadedCellAtRow: row column: i] == nil)
            return;
        [self selectRow: row inColumn: i];
    }
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    for (NSIndexPath *candidate in paths) {
        NSUInteger row = [candidate indexAtPosition: length - 1];
        if ([self loadedCellAtRow: row column: length - 1] != nil)
            [rows addIndex: row];
    }
    [self selectRowIndexes: rows inColumn: length - 1];
}

- (void) setSelectionIndexPath: (NSIndexPath *) path {
    [self setSelectionIndexPaths: path != nil ? [NSArray arrayWithObject: path] : nil];
}

- (id) itemAtIndexPath: (NSIndexPath *) path {
    if (path == nil || ![[self delegate] respondsToSelector: @selector(browser:child:ofItem:)] ||
        ![[self delegate] respondsToSelector: @selector(browser:numberOfChildrenOfItem:)])
        return nil;
    id parent = [self parentForItemsInColumn: 0];
    for (NSUInteger index = 0; index < [path length]; index++) {
        NSInteger rows = [[self delegate] browser: self numberOfChildrenOfItem: parent];
        NSUInteger row = [path indexAtPosition: index];
        if (rows <= 0 || row >= (NSUInteger) rows)
            return nil;
        parent = [[self delegate] browser: self child: row ofItem: parent];
        if (parent == nil)
            return nil;
    }
    return parent;
}

- (BOOL) isLeafItem: (id) item {
    if (item == nil)
        return NO;
    if ([[self delegate] respondsToSelector: @selector(browser:isLeafItem:)])
        return [[self delegate] browser: self isLeafItem: item];
    if ([item isKindOfClass: [NSBrowserCell class]])
        return [(NSBrowserCell *) item isLeaf];
    return [[self delegate] respondsToSelector: @selector(browser:numberOfChildrenOfItem:)] &&
        [[self delegate] browser: self numberOfChildrenOfItem: item] == 0;
}

- (NSBrowserCell *) loadedCellAtRow: (NSInteger) row column: (NSInteger) column {
    return [[self matrixInColumn: column] cellAtRow: row column: 0];
}

- (NSRect) frameOfRow: (NSInteger) row inColumn: (NSInteger) column {
    NSMatrix *matrix = [self matrixInColumn: column];
    if (row < 0 || row >= [matrix numberOfRows] || [matrix superview] == nil)
        return NSZeroRect;
    return [self convertRect: [matrix cellFrameAtRow: row column: 0] fromView: matrix];
}

- (BOOL) getRow: (NSInteger *) row column: (NSInteger *) column forPoint: (NSPoint) point {
    for (NSInteger c = [self firstVisibleColumn]; c < [self firstVisibleColumn] + [self numberOfVisibleColumns]; c++) {
        if (!NSPointInRect(point, [self frameOfColumn: c]))
            continue;
        NSMatrix *matrix = [self matrixInColumn: c];
        NSInteger r = -1, cellColumn = -1;
        if ([matrix getRow: &r column: &cellColumn forPoint: [matrix convertPoint: point fromView: self]] &&
            r >= 0 && r < [matrix numberOfRows] && cellColumn == 0) {
            if (row != NULL) *row = r;
            if (column != NULL) *column = c;
            return YES;
        }
        // in the column, below its rows
        if (row != NULL) *row = -1;
        if (column != NULL) *column = matrix != nil ? c : -1;
        return NO;
    }
    if (row != NULL) *row = -1;
    if (column != NULL) *column = -1;
    return NO;
}

- (void) scrollRowToVisible: (NSInteger) row inColumn: (NSInteger) column {
    NSMatrix *matrix = [self matrixInColumn: column];
    if (row >= 0 && row < [matrix numberOfRows]) {
        [self scrollColumnToVisible: column];
        [matrix scrollRectToVisible: [matrix cellFrameAtRow: row column: 0]];
    }
}

- (void) displayColumn: (NSInteger) column {
    [[self matrixInColumn: column] setNeedsDisplay: YES];
    [self setNeedsDisplayInRect: [self titleFrameOfColumn: column]];
}

- (void) displayAllColumns {
    for (NSInteger column = [self firstVisibleColumn]; column <= [self lastVisibleColumn]; column++)
        [self displayColumn: column];
}

- (void) noteHeightOfRowsWithIndexesChanged: (NSIndexSet *) indexes inColumn: (NSInteger) column {
    // The column matrix has one shared cell height.
    if ([indexes count] != 0) {
        [[self matrixInColumn: column] sizeToFit];
        [self displayColumn: column];
    }
}

- (void) reloadDataForRowIndexes: (NSIndexSet *) indexes inColumn: (NSInteger) column {
    NSMatrix *matrix = [self matrixInColumn: column];
    if (matrix == nil || [indexes count] == 0)
        return;
    if ([[self delegate] respondsToSelector: @selector(browser:createRowsForColumn:inMatrix:)]) {
        // An active delegate supplies the whole column.
        [self _reloadColumn: column preserveSelection: YES];
        return;
    }
    NSMutableArray *items = nil;
    NSMutableArray *allItems = NS_EXTRA(NSBrowser, self)->_columnItems;
    if (column >= 0 && column < (NSInteger) [allItems count])
        items = [allItems objectAtIndex: column];
    id parent = [self parentForItemsInColumn: column];
    for (NSUInteger row = [indexes firstIndex]; row != NSNotFound && row < (NSUInteger) [matrix numberOfRows];
         row = [indexes indexGreaterThanIndex: row]) {
        NSBrowserCell *cell = [matrix cellAtRow: row column: 0];
        if (row < [items count] && [[self delegate] respondsToSelector: @selector(browser:child:ofItem:)]) {
            id item = [[self delegate] browser: self child: row ofItem: parent];
            [items replaceObjectAtIndex: row withObject: item ?: [NSNull null]];
            [cell setLeaf: [self isLeafItem: item]];
            if ([[self delegate] respondsToSelector: @selector(browser:objectValueForItem:)])
                [cell setObjectValue: [[self delegate] browser: self objectValueForItem: item]];
        }
        if ([[self delegate] respondsToSelector: @selector(browser:willDisplayCell:atRow:column:)])
            [[self delegate] browser: self willDisplayCell: cell atRow: row column: column];
        [matrix setNeedsDisplayInRect: [matrix cellFrameAtRow: row column: 0]];
    }
}

- (void) editItemAtIndexPath: (NSIndexPath *) path withEvent: (NSEvent *) event select: (BOOL) select {
    if ([path length] == 0)
        return;
    [self setSelectionIndexPath: path];
    if ([[self selectionIndexPath] isEqual: path]) {
        NSInteger column = [path length] - 1;
        NSInteger row = [path indexAtPosition: column];
        NSMatrix *matrix = [self matrixInColumn: column];
        [matrix _editBrowserCellAtRow: row withEvent: event select: select];
    }
}

- (IBAction) selectAll: (id) sender {
    NSInteger column = MAX(0, [self selectedColumn]);
    if ([self allowsMultipleSelection]) {
        NSInteger count = [[self matrixInColumn: column] numberOfRows];
        [self selectRowIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, count)] inColumn: column];
    }
}

- (CGFloat) widthOfColumn: (NSInteger) column {
    if (column < 0)
        return [self defaultColumnWidth];
    // A width that was set is the answer even where the columns resize automatically and are drawn with another (observed on
    // macOS 10.14.4 and 26.7.3).
    NSNumber *width = [NS_EXTRA(NSBrowser, self)->_columnWidths objectForKey: [NSString stringWithFormat: @"%ld", (long) column]];
    if (width != nil)
        return [width doubleValue];
    return column > [self lastColumn] ? [self defaultColumnWidth] : NSWidth([self frameOfColumn: column]);
}

// Column -1 stands for the columns without a width of their own.
- (void) setWidth: (CGFloat) width ofColumn: (NSInteger) column {
    if (column < -1 || !isfinite(width))
        return;
    if (column == -1) {
        [self setDefaultColumnWidth: width];
        return;
    }
    width = floor(width + 0.5); // whole points, as observed on macOS 10.14.4 and 26.7.3
    if (NS_EXTRA(NSBrowser, self)->_columnWidths == nil)
        NS_EXTRA(NSBrowser, self)->_columnWidths = [NSMutableDictionary new];
    [NS_EXTRA(NSBrowser, self)->_columnWidths setObject: [NSNumber numberWithDouble: MAX([self minColumnWidth], width)]
                                                 forKey: [NSString stringWithFormat: @"%ld", (long) column]];
    NSString *name = [self columnsAutosaveName];
    if ([name length] != 0)
        [[NSUserDefaults standardUserDefaults] setObject: NS_EXTRA(NSBrowser, self)->_columnWidths
                                                   forKey: [@"NSBrowser Columns " stringByAppendingString: name]];
    if (![self _usesColumnWidths])
        return;
    [self tile];
    [self setNeedsDisplay: YES];
    // Observed on macOS 10.14.4 and 26.7.3: only a browser whose columns the user can resize announces it.
    if ([self columnResizingType] == NSBrowserUserColumnResizing)
        [[NSNotificationCenter defaultCenter] postNotificationName: NSBrowserColumnConfigurationDidChangeNotification object: self];
}

+ (void) removeSavedColumnsWithAutosaveName: (NSString *) name {
    if ([name length] != 0)
        [[NSUserDefaults standardUserDefaults] removeObjectForKey: [@"NSBrowser Columns " stringByAppendingString: name]];
}

- (CGFloat) columnContentWidthForColumnWidth: (CGFloat) width {
    NSSize size = [NSScrollView contentSizeForFrameSize: NSMakeSize(width, 0)
                                 hasHorizontalScroller: NO hasVerticalScroller: YES borderType: NSBezelBorder];
    return MAX(0, size.width);
}

- (CGFloat) columnWidthForColumnContentWidth: (CGFloat) width {
    NSSize size = [NSScrollView frameSizeForContentSize: NSMakeSize(width, 0)
                                 hasHorizontalScroller: NO hasVerticalScroller: YES borderType: NSBezelBorder];
    return size.width;
}

- (BOOL) canDragRowsWithIndexes: (NSIndexSet *) rows inColumn: (NSInteger) column withEvent: (NSEvent *) event {
    return [rows count] != 0 && [self matrixInColumn: column] != nil &&
        (![[self delegate] respondsToSelector: @selector(browser:canDragRowsWithIndexes:inColumn:withEvent:)] ||
         [[self delegate] browser: self canDragRowsWithIndexes: rows inColumn: column withEvent: event]);
}

- (NSImage *) draggingImageForRowsWithIndexes: (NSIndexSet *) rows inColumn: (NSInteger) column
                                    withEvent: (NSEvent *) event offset: (NSPoint *) offset {
    if (offset != NULL)
        *offset = NSZeroPoint;
    NSMatrix *matrix = [self matrixInColumn: column];
    NSUInteger row = [rows firstIndex];
    if (row == NSNotFound || row >= (NSUInteger) [matrix numberOfRows])
        return nil;
    NSMutableArray *images = [NSMutableArray array];
    NSMutableArray *frames = [NSMutableArray array];
    NSRect extent = NSZeroRect;
    for (; row != NSNotFound && row < (NSUInteger) [matrix numberOfRows]; row = [rows indexGreaterThanIndex: row]) {
        NSRect frame = [matrix cellFrameAtRow: row column: 0];
        NSImage *image = NSDraggingImageOfViewRect(matrix, frame);
        if (image != nil) {
            [images addObject: image];
            [frames addObject: [NSValue valueWithRect: frame]];
            extent = NSUnionRect(extent, frame);
        }
    }
    if (NSIsEmptyRect(extent))
        return nil;
    NSImage *image = [[[NSImage alloc] initWithSize: extent.size] autorelease];
    [image lockFocus];
    for (NSUInteger i = 0; i < [images count]; i++) {
        NSRect frame = [[frames objectAtIndex: i] rectValue];
        frame.origin = NSMakePoint(NSMinX(frame) - NSMinX(extent), NSMaxY(extent) - NSMaxY(frame));
        [[images objectAtIndex: i] drawInRect: frame fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1];
    }
    [image unlockFocus];
    if (offset != NULL && event != nil) {
        // from the pointer to the centre of the image, measured upwards
        NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
        NSRect area = [self convertRect: extent fromView: matrix];
        *offset = NSMakePoint(NSMidX(area) - point.x, NSMidY(area) - point.y);
    }
    return image;
}

- (BOOL) _trackBrowserDragWithEvent: (NSEvent *) event inMatrix: (NSMatrix *) matrix {
    if (![[self delegate] respondsToSelector: @selector(browser:writeRowsWithIndexes:inColumn:toPasteboard:)] ||
        [event clickCount] != 1)
        return NO;
    NSInteger row = -1;
    NSInteger cellColumn = -1;
    NSPoint location = [matrix convertPoint: [event locationInWindow] fromView: nil];
    if (![matrix getRow: &row column: &cellColumn forPoint: location] ||
        row < 0 || row >= [matrix numberOfRows] || cellColumn != 0)
        return NO;
    NSInteger column = [self columnOfMatrix: matrix];
    NSIndexSet *rows = [self selectedRowIndexesInColumn: column];
    if (![rows containsIndex: row])
        rows = [NSIndexSet indexSetWithIndex: row];
    if (![self canDragRowsWithIndexes: rows inColumn: column withEvent: event])
        return NO;

    // Small movements belong to a click. The end of the click is left for the matrix to find.
    for (;;) {
        NSEvent *next = [NSApp nextEventMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask
                                           untilDate: [NSDate distantFuture]
                                              inMode: NSEventTrackingRunLoopMode dequeue: NO];
        if ([next type] != NSLeftMouseDragged)
            return NO;
        NSPoint dragged = [matrix convertPoint: [next locationInWindow] fromView: nil];
        if (fabs(dragged.x - location.x) >= 3 || fabs(dragged.y - location.y) >= 3)
            break;
        [NSApp nextEventMatchingMask: NSLeftMouseDraggedMask untilDate: [NSDate distantPast]
                              inMode: NSEventTrackingRunLoopMode dequeue: YES];
    }
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSPasteboardNameDrag];
    if (![[self delegate] browser: self writeRowsWithIndexes: rows inColumn: column toPasteboard: pasteboard])
        return NO;
    NSPoint offset = NSZeroPoint;
    // The delegate can ask the browser for the image it would take.
    id delegate = [self delegate];
    NSImage *image = [delegate respondsToSelector: @selector(browser:draggingImageForRowsWithIndexes:inColumn:withEvent:offset:)]
                             ? [delegate browser: self draggingImageForRowsWithIndexes: rows inColumn: column withEvent: event offset: &offset]
                             : [self draggingImageForRowsWithIndexes: rows inColumn: column withEvent: event offset: &offset];
    if (image == nil)
        image = [[[NSImage alloc] initWithSize: NSZeroSize] autorelease];
    NSPoint pointer = [self convertPoint: [event locationInWindow] fromView: nil];
    NSSize size = [image size];
    [self dragImage: image
                at: NSMakePoint(pointer.x + offset.x - size.width / 2, pointer.y + offset.y - size.height / 2)
            offset: NSZeroSize
             event: event
        pasteboard: pasteboard
            source: self
         slideBack: YES];
    return YES;
}

- (void) setDraggingSourceOperationMask: (NSDragOperation) mask forLocal: (BOOL) local {
    if (local)
        NS_EXTRA(NSBrowser, self)->_localDragMask = mask ^ NSDragOperationEvery;
    else
        NS_EXTRA(NSBrowser, self)->_remoteDragMask = mask;
}

- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL) local {
    return local ? NS_EXTRA(NSBrowser, self)->_localDragMask ^ NSDragOperationEvery : NS_EXTRA(NSBrowser, self)->_remoteDragMask;
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) info {
    if (![[self delegate] respondsToSelector: @selector(browser:validateDrop:proposedRow:column:dropOperation:)])
        return NSDragOperationNone;
    NSInteger row = -1, column = -1;
    [self getRow: &row column: &column forPoint: [self convertPoint: [info draggingLocation] fromView: nil]];
    NSBrowserDropOperation operation = NSBrowserDropOn;
    return [[self delegate] browser: self validateDrop: info proposedRow: &row column: &column dropOperation: &operation];
}

- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) info {
    return [self draggingUpdated: info];
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) info {
    if (![[self delegate] respondsToSelector: @selector(browser:acceptDrop:atRow:column:dropOperation:)] ||
        ![[self delegate] respondsToSelector: @selector(browser:validateDrop:proposedRow:column:dropOperation:)])
        return NO;
    NSInteger row = -1, column = -1;
    [self getRow: &row column: &column forPoint: [self convertPoint: [info draggingLocation] fromView: nil]];
    NSBrowserDropOperation operation = NSBrowserDropOn;
    if ([[self delegate] browser: self validateDrop: info proposedRow: &row column: &column dropOperation: &operation] == NSDragOperationNone)
        return NO;
    return [[self delegate] browser: self acceptDrop: info atRow: row column: column dropOperation: operation];
}

- (BOOL) sendAction {
    return [self sendAction: [self action] to: [self target]];
}

- (void) doClick: sender {
    NSInteger col = [self columnOfMatrix: sender];
    NS_EXTRA(NSBrowser, self)->_clickedColumn = (int) col;
    NS_EXTRA(NSBrowser, self)->_clickedRow = (int) [sender selectedRow];
    [self _reloadSelectionInColumn: col];

    if ([[[self window] currentEvent] type] != NSKeyDown ||
        NS_EXTRA(NSBrowser, self)->_sendsActionOnArrowKeys == YES)
        [self sendAction];
}

- (void) doDoubleClick: sender {
    NS_EXTRA(NSBrowser, self)->_clickedColumn = (int) [self columnOfMatrix: sender];
    NS_EXTRA(NSBrowser, self)->_clickedRow = (int) [sender selectedRow];
    [self sendAction: [self doubleAction] to: [self target]];
}

- (void) unloadLastColumn {
    NSMatrix *matrix = [NS_EXTRA(NSBrowser, self)->_matrices lastObject];

    [(NSClipView *) [matrix superview] setDocumentView: nil];
    [NS_EXTRA(NSBrowser, self)->_matrices removeLastObject];
    [_titles removeLastObject];
    [self setNeedsDisplay: YES];
    [self updateScroller];
}

- (void) loadColumnZero {
    while ([NS_EXTRA(NSBrowser, self)->_matrices count] > 1)
        [self unloadLastColumn];

    [self reloadColumn: 0];
}

- (void) viewWillDraw {
    // This should be a flag really

    if ([NS_EXTRA(NSBrowser, self)->_matrices count] == 0 ||
        [[NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: 0] numberOfRows] == 0) {
        [self loadColumnZero];
    }

    [super viewWillDraw];
}

- (NSMatrix *) createMatrixInColumn: (NSInteger) column {
    while ([NS_EXTRA(NSBrowser, self)->_matrices count] <= column) {
        NSRect frame = [self frameOfInsideOfColumn: column];
        NSMatrix *matrix =
                [[[_matrixClass alloc] initWithFrame: frame] autorelease];

        [matrix setTarget: self];
        [matrix setAction: @selector(doClick:)];
        [matrix setDoubleAction: @selector(doDoubleClick:)];

        if (_cellPrototype != nil)
            [matrix setPrototype: _cellPrototype];
        else
            [matrix setCellClass: [self cellClass]];
        CGFloat rowHeight = NS_EXTRA(NSBrowser, self)->_rowHeight;
        [matrix setCellSize: NSMakeSize(frame.size.width, rowHeight > 0 ? rowHeight : 16)];
        [matrix setAutoresizingMask: NSViewWidthSizable];
        [matrix setAutosizesCells: YES];
        [matrix setAllowsEmptySelection: [self allowsEmptySelection]];

        if ([self allowsMultipleSelection])
            [matrix setMode: NSListModeMatrix];
        else
            [matrix setMode: NSRadioModeMatrix];

#if 0
    if(column>=[self firstVisibleColumn] && column<=[self lastVisibleColumn]){
     NSScrollView *scrollView=[NS_EXTRA(NSBrowser, self)->_scrollViews objectAtIndex:column-[self firstVisibleColumn]];

     [scrollView setDocumentView:matrix];
    }
#endif

        [_titles addObject: [NSNull null]];
        [NS_EXTRA(NSBrowser, self)->_matrices addObject: matrix];
    }

    // -lastVisibleColumn counts the columns that were asked for, only as many as fit the width have a scroll view. A browser that
    // was not tiled yet has none for this column.
    if (column >= [self firstVisibleColumn] &&
        column <= [self lastVisibleColumn] &&
        column - [self firstVisibleColumn] < [self _effectiveVisibleColumns]) {
        NSScrollView *scrollView = [self createScrollViewAtIndex: column - [self firstVisibleColumn]];

        [scrollView setDocumentView: [NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: column]];
        [scrollView setLineScroll: [[NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: column] cellSize]
                                           .height];
        [scrollView
                setPageScroll: [[scrollView contentView] frame].size.height];
    }

    [self updateScroller];
    return [NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: column];
}

- (NSMatrix *) _reloadColumn: (NSInteger) column
           preserveSelection: (BOOL) preserveSelection
{
    NSMatrix *matrix = [self createMatrixInColumn: column];
    NSInteger selectedRow = [matrix selectedRow],
              selectedColumn = [matrix selectedColumn];
    id title = [NSNull null];

    // Loading a column selects nothing, also where the user cannot empty the selection.
    BOOL allowsEmptySelection = [matrix allowsEmptySelection];
    [matrix setAllowsEmptySelection: YES];
    [matrix renewRows: 0 columns: 1];

    if ([[self delegate] respondsToSelector: @selector(browser:
                                               createRowsForColumn:inMatrix:)]) {
        [[self delegate] browser: self createRowsForColumn: column inMatrix: matrix];
    } else if ([[self delegate] respondsToSelector: @selector(browser:numberOfChildrenOfItem:)]) {
        id parentItem = [self parentForItemsInColumn: column];
        NSInteger nrows = 0;
        if (column == 0 || parentItem != nil)
            nrows = [[self delegate] browser: self numberOfChildrenOfItem: parentItem];

        if (NS_EXTRA(NSBrowser, self)->_columnItems == nil)
            NS_EXTRA(NSBrowser, self)->_columnItems = [NSMutableArray new];
        NSMutableArray *allColumnItems = NS_EXTRA(NSBrowser, self)->_columnItems;
        while ([allColumnItems count] <= (NSUInteger) column)
            [allColumnItems addObject: [NSMutableArray array]];
        NSMutableArray *items = [allColumnItems objectAtIndex: column];
        [items removeAllObjects];

        [matrix renewRows: nrows columns: 1];
        BOOL hasChild = [[self delegate] respondsToSelector: @selector(browser:child:ofItem:)];
        BOOL hasIsLeaf = [[self delegate] respondsToSelector: @selector(browser:isLeafItem:)];
        BOOL hasObjectValue = [[self delegate] respondsToSelector: @selector(browser:objectValueForItem:)];
        BOOL hasWillDisplay = [[self delegate] respondsToSelector: @selector(browser:willDisplayCell:atRow:column:)];

        for (NSInteger i = 0; i < nrows; i++) {
            id item = hasChild ? [[self delegate] browser: self child: i ofItem: parentItem] : nil;
            [items addObject: item ?: [NSNull null]];
            id cell = [matrix cellAtRow: i column: 0];
            if (item != nil) {
                if ([cell respondsToSelector: @selector(setLeaf:)])
                    [cell setLeaf: hasIsLeaf ? [[self delegate] browser: self isLeafItem: item] : YES];
                if (hasObjectValue)
                    [cell setObjectValue: [[self delegate] browser: self objectValueForItem: item]];
            }
            if (hasWillDisplay)
                [[self delegate] browser: self willDisplayCell: cell atRow: i column: column];
        }
    } else {
        NSInteger nrows = [[self delegate] browser: self
                        numberOfRowsInColumn: column];
        NSInteger i;

        [matrix renewRows: nrows columns: 1];

        id delegate = [self delegate];
        if ([delegate respondsToSelector: @selector(browser:willDisplayCell:atRow:column:)])
            for (i = 0; i < nrows; i++) {
                [delegate browser: self
                        willDisplayCell: [matrix cellAtRow: i column: 0]
                                  atRow: i
                                 column: column];
            }
    }

    [matrix sizeToFit];

    if (preserveSelection)
        [matrix selectCellAtRow: selectedRow column: selectedColumn];
    else
        [self _unloadAfterColumn: column];
    [matrix setAllowsEmptySelection: allowsEmptySelection];

    [matrix setNeedsDisplay: YES];

    if ([[self delegate] respondsToSelector: @selector(browser:titleOfColumn:)])
        title = [[self delegate] browser: self titleOfColumn: column];
    else if (NS_EXTRA(NSBrowser, self)->_takesTitleFromPreviousColumn) {
        if (column > 0) {
            title = [[[self matrixInColumn: column - 1] selectedCell]
                    stringValue];
        }
    }

    [_titles replaceObjectAtIndex: column withObject: title ?: [NSNull null]];

    return matrix;
}

- (void) reloadColumn: (NSInteger) column {
    [self _reloadColumn: column preserveSelection: NO];
}

- (void) addColumn {
    NSUnimplementedMethod();
}

- (void) setLastColumn: (NSInteger) column {
    [self _reloadColumn: column preserveSelection: YES];

    while ([NS_EXTRA(NSBrowser, self)->_matrices count] > column + 1)
        [NS_EXTRA(NSBrowser, self)->_matrices removeLastObject];

    [self tile];
}

- (void) validateVisibleColumns {
    NSInteger i;

    if ([[self delegate] respondsToSelector: @selector(browser:isColumnValid:)]) {
        for (i = [self firstVisibleColumn]; i <= [self lastVisibleColumn];
             i++) {
            NSMatrix *matrix;

            if (![[self delegate] browser: self isColumnValid: i])
                [self _reloadColumn: i preserveSelection: YES];

            matrix = [self matrixInColumn: i];
            if ([matrix selectedRow] < 0) {
                [self _unloadAfterColumn: i];
                break;
            }
        }
    }
}

- (void) scrollColumnsLeftBy: (NSInteger) offset {
    NSInteger i, scrollViewIndex = 0;

    if (NS_EXTRA(NSBrowser, self)->_firstVisibleColumn - offset < 0)
        offset = NS_EXTRA(NSBrowser, self)->_firstVisibleColumn;

    if (offset < 1)
        return;

    NS_EXTRA(NSBrowser, self)->_firstVisibleColumn -= offset;

    for (i = NS_EXTRA(NSBrowser, self)->_firstVisibleColumn;
         i <= [self lastVisibleColumn] && i < [NS_EXTRA(NSBrowser, self)->_matrices count]; i++) {
        NSView *matrix =
                (i < [NS_EXTRA(NSBrowser, self)->_matrices count]) ? [NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: i] : nil;

        [[NS_EXTRA(NSBrowser, self)->_scrollViews objectAtIndex: scrollViewIndex++]
                setDocumentView: matrix];
    }
    if ([self _usesColumnWidths])
        [self tile];

    [self updateScroller];
}

- (void) scrollColumnsRightBy: (NSInteger) offset {
    NSInteger i, scrollViewIndex = 0;

    if ([self lastVisibleColumn] + offset >= [NS_EXTRA(NSBrowser, self)->_matrices count])
        offset = [NS_EXTRA(NSBrowser, self)->_matrices count] - [self lastVisibleColumn] - 1;

    if (offset < 1)
        return;

    NS_EXTRA(NSBrowser, self)->_firstVisibleColumn += offset;

    // NB here we swap in reverse, since a view doesn't display properly if it
    // is the docView of two scrollViews at once. bug or feature?
    scrollViewIndex = [NS_EXTRA(NSBrowser, self)->_scrollViews count] - 1;
    for (i = [self lastVisibleColumn]; i >= NS_EXTRA(NSBrowser, self)->_firstVisibleColumn; --i) {
        [[NS_EXTRA(NSBrowser, self)->_scrollViews objectAtIndex: scrollViewIndex--]
                setDocumentView: [NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: i]];
    }
    if ([self _usesColumnWidths])
        [self tile];

    [self updateScroller];
}

- (void) scrollColumnToVisible: (NSInteger) column {
    if (column >= [self firstVisibleColumn] &&
        column <= [self lastVisibleColumn])
        return; // already visible

    if (column < NS_EXTRA(NSBrowser, self)->_firstVisibleColumn)
        [self scrollColumnsLeftBy: NS_EXTRA(NSBrowser, self)->_firstVisibleColumn - column];
    else
        [self scrollColumnsRightBy: column - [self lastVisibleColumn]];
}

- (void) scrollViaScroller: (NSScroller *) sender {
    switch ([sender hitPart]) {
    case NSScrollerDecrementLine:
    case NSScrollerDecrementPage:
        [self scrollColumnsLeftBy: 1];
        break;

    case NSScrollerIncrementLine:
    case NSScrollerIncrementPage:
        [self scrollColumnsRightBy: 1];
        break;

    case NSScrollerKnob:
    case NSScrollerKnobSlot:
        [self scrollColumnToVisible: [sender floatValue] * [NS_EXTRA(NSBrowser, self)->_matrices count]];
        break;

    default:
        break;
    }

    [self setNeedsDisplay: YES];
}

- (void) updateScroller {
    if (NS_EXTRA(NSBrowser, self)->_firstVisibleColumn + [self _wantedVisibleColumns] > [NS_EXTRA(NSBrowser, self)->_matrices count])
        [self scrollColumnsLeftBy: 1];

    if ([NS_EXTRA(NSBrowser, self)->_matrices count] == 0 ||
        [NS_EXTRA(NSBrowser, self)->_matrices count] <= [self _wantedVisibleColumns]) {
        [NS_EXTRA(NSBrowser, self)->_horizontalScroller setFloatValue: 0.0 knobProportion: 1.0];
        [NS_EXTRA(NSBrowser, self)->_horizontalScroller setEnabled: NO];
    } else {
        CGFloat val = (CGFloat) NS_EXTRA(NSBrowser, self)->_firstVisibleColumn /
                      (CGFloat)([NS_EXTRA(NSBrowser, self)->_matrices count] - [self _wantedVisibleColumns]);
        CGFloat knobP =
                (CGFloat) [self _wantedVisibleColumns] / (CGFloat)[NS_EXTRA(NSBrowser, self)->_matrices count];

        [NS_EXTRA(NSBrowser, self)->_horizontalScroller setFloatValue: val knobProportion: knobP];
        [NS_EXTRA(NSBrowser, self)->_horizontalScroller setEnabled: YES];
    }

    [NS_EXTRA(NSBrowser, self)->_horizontalScroller setNeedsDisplay: YES];
}

// QUIRK: the title is not drawn: on macOS 10.14 a titled browser keeps the title area (-titleFrameOfColumn:) but
// draws nothing in it. Evidence: black-box renders on macOS 10.14.4 (tier 2): -drawTitleOfColumn:inRect: called
// directly for a column with the title "Title" draws no pixels, and the title area of a titled browser stays
// transparent in -cacheDisplayInRect:toBitmapImageRep:. Subclasses can still draw titles by overriding this method.
// Test: appkit-browser-title-drawing.m
- (void) drawTitleOfColumn: (NSInteger) column inRect: (NSRect) rect {
}

- (NSScrollView *) createScrollViewAtIndex: (NSInteger) index {
    while ([NS_EXTRA(NSBrowser, self)->_scrollViews count] <= index) {
        NSInteger column = NS_EXTRA(NSBrowser, self)->_firstVisibleColumn + [NS_EXTRA(NSBrowser, self)->_scrollViews count];
        NSRect frame = [self frameOfColumn: column];
        NSScrollView *view =
                [[[NSScrollView alloc] initWithFrame: frame] autorelease];

        [view setBorderType: NSBezelBorder];
        [view setHasVerticalScroller: YES];
        [view setHasHorizontalScroller: NO];
        [view setAutohidesScrollers: NS_EXTRA(NSBrowser, self)->_autohidesScroller];
        [view setAutoresizesSubviews: YES];
        NSColor *bg = [self backgroundColor];
        [view setDrawsBackground: (bg != nil && [bg alphaComponent] > 0.0)];
        if (bg != nil)
            [view setBackgroundColor: bg];

        [NS_EXTRA(NSBrowser, self)->_scrollViews addObject: view];
        [self addSubview: view];
    }

    return [NS_EXTRA(NSBrowser, self)->_scrollViews objectAtIndex: index];
}

- (void) tile {
    NSInteger i;
    NSInteger visibleCols = [self _effectiveVisibleColumns];

    for (i = 0; i < visibleCols; i++) {
        NSInteger column = NS_EXTRA(NSBrowser, self)->_firstVisibleColumn + i;
        NSRect frame = [self frameOfColumn: column];
        NSView *scrollView = [self createScrollViewAtIndex: i];

        [scrollView setFrame: frame];
    }

    while ([NS_EXTRA(NSBrowser, self)->_scrollViews count] > NS_EXTRA(NSBrowser, self)->_firstVisibleColumn + i) {
        [[NS_EXTRA(NSBrowser, self)->_scrollViews lastObject] removeFromSuperview];
        [NS_EXTRA(NSBrowser, self)->_scrollViews removeLastObject];
    }

    [NS_EXTRA(NSBrowser, self)->_horizontalScroller setFrame: [self frameOfScroller]];
}

- (void) setEnabled: (BOOL) enabled {
    NSInteger count = [NS_EXTRA(NSBrowser, self)->_matrices count];

    while (--count >= 0) {
        [[NS_EXTRA(NSBrowser, self)->_matrices objectAtIndex: count] setEnabled: enabled];
    }
    [self setNeedsDisplay: YES];
}

- (void) drawRect: (NSRect) rect {
    NSInteger i;

    [NS_EXTRA(NSBrowser, self)->_backgroundColor setFill];
    NSRectFill(rect);

    if ([self isTitled]) {
        for (i = [self firstVisibleColumn]; i <= [self lastVisibleColumn];
             i++) {
            NSRect titleRect = [self titleFrameOfColumn: i];

            [[self graphicsStyle] drawBrowserTitleBackgroundInRect: titleRect];

            titleRect = NSInsetRect(titleRect, 2, 2);

            [self drawTitleOfColumn: i inRect: titleRect];
        }
    }

    if ([self hasHorizontalScroller])
        [[self graphicsStyle] drawBrowserHorizontalScrollerWellInRect:
                                      [self frameOfScrollerBorder]
                                                             clipRect: rect];
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    [self tile];
}

- (void) mouseDown: (NSEvent *) event {
    // do nothing, but override NSControl's implementation
}

- (NSString *) _typeSelectStringForRow: (NSInteger) row inColumn: (NSInteger) column {
    id delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(browser:typeSelectStringForRow:inColumn:)])
        return [delegate browser: self typeSelectStringForRow: row inColumn: column];
    return [[self loadedCellAtRow: row column: column] stringValue];
}

- (NSInteger) _typeSelectMatchFromRow: (NSInteger) start toRow: (NSInteger) end inColumn: (NSInteger) column forString: (NSString *) search {
    id delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(browser:nextTypeSelectMatchFromRow:toRow:inColumn:forString:)])
        return [delegate browser: self nextTypeSelectMatchFromRow: start toRow: end inColumn: column forString: search];

    NSInteger count = [[self matrixInColumn: column] numberOfRows], match = -1;
    CFLocaleRef locale = CFLocaleCopyCurrent();
    CFStringRef folded = NSTypeSelectCopyFoldedString((CFStringRef) search, locale);
    for (NSInteger offset = 0; offset < count && match < 0; offset++) {
        NSInteger row = (start + offset) % count;
        if (NSTypeSelectHasPrefix((CFStringRef) [self _typeSelectStringForRow: row inColumn: column], folded, locale))
            match = row;
    }
    CFRelease(folded);
    CFRelease(locale);
    return match;
}

// Selects by typing, with the rules of NSTableView. A key that finds no row is left to the responder chain.
- (BOOL) _typeSelectBrowserWithEvent: (NSEvent *) event {
    NSInteger column = MAX(0, [self selectedColumn]);
    NSMatrix *matrix = [self matrixInColumn: column];
    NSInteger count = [matrix numberOfRows];
    NSString *characters = [self allowsTypeSelect] && count > 0 ? NSTypeSelectCharactersForEvent(event) : nil;
    if (characters == nil)
        return NO;

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSString *current = [[NS_EXTRA(NSBrowser, self)->_typeSelection retain] autorelease];
    if (!NSTypeSelectCanContinue(NS_EXTRA(NSBrowser, self)->_typeSelectionTime, now))
        current = nil;
    id delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(browser:shouldTypeSelectForEvent:withCurrentSearchString:)] &&
        ![delegate browser: self shouldTypeSelectForEvent: event withCurrentSearchString: current])
        return NO;

    NSString *search = NSTypeSelectExtend(current, characters);
    NSInteger selected = [matrix selectedRow], start = 0, end = 0;
    if (selected >= 0) {
        // A search that goes on starts at the selected row, a new one behind it.
        start = current != nil ? selected : (selected + 1) % count;
        end = current != nil ? 0 : selected;
    }
    NSInteger match = [self _typeSelectMatchFromRow: start toRow: end inColumn: column forString: search];
    BOOL found = match >= 0 && match < [[self matrixInColumn: column] numberOfRows];
    if (found || current == nil) {
        [NS_EXTRA(NSBrowser, self)->_typeSelection release];
        NS_EXTRA(NSBrowser, self)->_typeSelection = found ? [search copy] : nil;
    }
    NS_EXTRA(NSBrowser, self)->_typeSelectionTime = now;
    if (found) {
        [self selectRow: match inColumn: column];
        [self doClick: [self matrixInColumn: column]];
    }
    return found;
}

- (void) keyDown: (NSEvent *) event {
    if ([self _typeSelectBrowserWithEvent: event])
        return;
    if (NS_EXTRA(NSBrowser, self)->_acceptsArrowKeys == YES)
        [self interpretKeyEvents: [NSArray arrayWithObject: event]];
}

//  up arrow
- (void) moveBackward: sender {
    NSInteger selectedRow = [self selectedRowInColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn];

    if (selectedRow > 0) {
        [self _moveToRow: selectedRow - 1];
    }
}

- (void) moveForward: sender {
    NSInteger selectedRow = [self selectedRowInColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn];
    if (selectedRow <
        [[self matrixInColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn] numberOfRows] - 1) {
        [self _moveToRow: selectedRow + 1];
    }
}

- (void) moveUp: sender {
    [self moveBackward: sender];
}

- (void) moveDown: sender {
    [self moveForward: sender];
}

- (void) moveLeft: sender {
    if (NS_EXTRA(NSBrowser, self)->_selectedColumn > 0) {
        if (![[self selectedCell] isLeaf])
            [self _unloadAfterColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn];
        if ([self allowsEmptySelection] == YES)
            [[self matrixInColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn] deselectAllCells];

        //        [self selectRow:0 inColumn:NS_EXTRA(NSBrowser, self)->_selectedColumn - 1];
        NS_EXTRA(NSBrowser, self)->_selectedColumn--;
        // NSLog(@"selectedColumn %d count %d", _selectedColumn, [_matrices
        // count]);
        [self doClick: [self matrixInColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn]];
    }
}

- (void) moveRight: sender {
    if (![[self selectedCell] isLeaf]) {
        [self selectRow: 0
                inColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn +
                          1]; // nb this changes NS_EXTRA(NSBrowser, self)->_selectedColumn
        [self doClick: [self matrixInColumn: NS_EXTRA(NSBrowser, self)->_selectedColumn]];
    }
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const _NSBrowserDidUserResizeColumns = @"_NSBrowserDidUserResizeColumns";

#import <AppKit/NSSplitView.h>

@interface _NSBrowserColumnView : NSView
@end
@implementation _NSBrowserColumnView
@end

@interface _NSBrowserScrollView : NSScrollView
@end
@implementation _NSBrowserScrollView
@end

@interface NSNavSplitView : NSSplitView
@end
@implementation NSNavSplitView
@end

@interface NSInputFeedbackManager : NSObject
+ (instancetype)defaultPerformer;
- (void)performFeedbackPattern:(NSInteger)pattern performanceTime:(NSUInteger)performanceTime;
@end
@implementation NSInputFeedbackManager
+ (instancetype)defaultPerformer {
    static NSInputFeedbackManager *shared = nil;
    if (!shared) shared = [[self alloc] init];
    return shared;
}
- (void)performFeedbackPattern:(NSInteger)pattern performanceTime:(NSUInteger)performanceTime {
    (void)pattern; (void)performanceTime;
}
@end
