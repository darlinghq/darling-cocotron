/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009 Markus Hitter <mah@jump-ing.de>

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

#import "NSKeyValueBinding/NSKVOBinder.h"
#import "NSKeyValueBinding/NSMultipleValueBinder.h"
#import <AppKit/AppKit.h>
#import <AppKit/NSColor_dynamic.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTableCornerView.h>
#import <AppKit/NSTableCellView.h>
#import <AppKit/NSImageView.h>
#import <Foundation/NSKeyedArchiver.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#import <AppKit/NSPrivateConstants.h>
#import <AppKit/NSTypeSelect.h>
#import "NSWeakOwner.h"
#import "NSControl-Private.h"
#import "NSViewDraggingImage-Private.h"
#import <objc/runtime.h>
#import "NSTableViewStyleData.h"

NSString *const NSTableViewSelectionIsChangingNotification =
        @"NSTableViewSelectionIsChangingNotification";
NSString *const NSTableViewSelectionDidChangeNotification =
        @"NSTableViewSelectionDidChangeNotification";
// Placeholder value (Medium), NEEDS-REAL-MAC: the public header documents only the enumerator.
NSTableViewRowSizeStyle NSTableViewCurrentRowSizeStyle(void) {
    return NSTableViewRowSizeStyleMedium;
}

static NSTableViewRowSizeStyle clampedStyleDataRowSize(NSTableViewRowSizeStyle rowSize) {
    if (rowSize < NSTableViewRowSizeStyleCustom)
        return NSTableViewRowSizeStyleCustom;
    if (rowSize > NSTableViewRowSizeStyleLarge)
        return NSTableViewRowSizeStyleLarge;
    return rowSize;
}

NSString *const NSTableViewColumnDidMoveNotification =
        @"NSTableViewColumnDidMoveNotification";
NSString *const NSTableViewColumnDidResizeNotification =
        @"NSTableViewColumnDidResizeNotification";

NSString *const NSTableViewRowViewKey = @"NSTableViewRowViewKey";

// Private: AppKit exports this name but no public header declares it. GUESS: a notification name, with the
// value following the public notifications above (the name itself).
extern NSString *const NSTableViewCurrentRowSizeStyleDidChange;
NSString *const NSTableViewCurrentRowSizeStyleDidChange = @"NSTableViewCurrentRowSizeStyleDidChange";

// The row height of a new table view, as macOS 10.14.4 gives it (17 points;
// the intercell spacing is {3, 2}).
const CGFloat NSTableViewDefaultRowHeight = 17.0f;

// The diffable data source of a view-based table stands between the table and the program's delegate.
@interface NSObject (NSTableViewDiffableDelegate)
- (void) _setForwardedTableDelegate: (id) delegate;
- (id) _forwardedTableDelegate;
@end

@interface NSTableView (NSTableView_notifications)

- (BOOL) delegateShouldSelectTableColumn: (NSTableColumn *) tableColumn;
- (BOOL) delegateShouldSelectRow: (NSInteger) row;
- (BOOL) delegateShouldEditTableColumn: (NSTableColumn *) tableColumn
                                   row: (NSInteger) row;
- (BOOL) delegateSelectionShouldChange;
- (NSIndexSet *) _delegateFilteredSelection: (NSIndexSet *) proposed;
- (BOOL) _userSelectRowIndexes: (NSIndexSet *) indexes byExtendingSelection: (BOOL) extend;
- (BOOL) _userSelectRowIndexes: (NSIndexSet *) indexes byExtendingSelection: (BOOL) extend lastRow: (NSInteger) row;
- (void) _setLastSelectedRow: (NSInteger) row;
- (NSInteger) _lastRowFollowing: (NSInteger) row step: (NSInteger) step;
- (void) _toggleSelectionOfRow: (NSInteger) row;
- (void) _moveExtensionFromRow: (NSInteger) selectedRow toRow: (NSInteger) row step: (NSInteger) step;
- (void) _extendSelectionToRow: (NSInteger) row;
- (void) _rememberClickFromRow: (NSInteger) anchor toRow: (NSInteger) end;
- (void) _recycleAllCellViews;
- (void) _sizeColumnToFit: (NSInteger) columnIndex;
- (void) _moveColumn: (NSInteger) columnIndex toColumn: (NSInteger) newIndex notify: (BOOL) notify;
- (void) _noteColumnDidMoveFrom: (NSInteger) oldIndex to: (NSInteger) newIndex;
- (void) _sendActionForClickInHeaderOfColumn: (NSInteger) column clickCount: (NSInteger) clickCount;
- (void) _recycleView: (NSView *) view;
- (void) _recycleCellViewsOutsideRows: (NSRange) rows;
- (NSView *) _cellViewAtColumn: (NSInteger) column row: (NSInteger) row make: (BOOL) make;
- (NSRect) _spacedFrameOfCellAtColumn: (NSInteger) column row: (NSInteger) row;
- (NSRect) _drawingFrameOfCellAtColumn: (NSInteger) column row: (NSInteger) row;
- (void) _setObjectValueOfCellView: (NSView *) view column: (NSTableColumn *) column row: (NSInteger) row;
- (BOOL) _delegateMakesCellViews;
- (NSView *) _delegateCellViewForTableColumn: (NSTableColumn *) column row: (NSInteger) row;
- (NSCell *) _delegateDataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row;
- (NSCell *) _dataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row fromDelegate: (BOOL *) fromDelegate;
- (BOOL) _drawGroupDataCellAtRow: (NSInteger) row;
- (void) _setTextColorOfDataCell: (NSCell *) dataCell selected: (BOOL) selected;
- (void) _willDisplayCell: (NSCell *) cell forTableColumn: (NSTableColumn *) column row: (NSInteger) row;
- (void) _setObjectValueOfDataCell: (NSCell *) cell column: (NSTableColumn *) column row: (NSInteger) row;
- (CGFloat) _widthOfRows;
- (NSTableRowView *) _delegateRowViewForRow: (NSInteger) row;
- (BOOL) _delegateSuppliesRowHeights;
- (CGFloat) _delegateHeightOfRow: (NSInteger) row;
- (void) didAddRowView: (NSTableRowView *) rowView forRow: (NSInteger) row;
- (void) didRemoveRowView: (NSTableRowView *) rowView forRow: (NSInteger) row;
- (NSTableRowView *) _rowViewForRow: (NSInteger) row make: (BOOL) make;
- (NSTableRowView *) _viewsOfRow: (NSInteger) row make: (BOOL) make;
- (void) _viewWillDrawViewsOfRow: (NSInteger) row;
- (void) _layoutViewsOfVisibleRows;
- (void) _removeRowViewsOutsideRows: (NSRange) rows;
- (void) _updateHiddenRowHeights;
- (NSIndexSet *) _rows: (NSIndexSet *) rows movedWithMapping: (NSDictionary *) mapping;
- (BOOL) _typeSelectEvent: (NSEvent *) event;
- (void) _resetTypeSelect;
- (void) _updateToolTipAreas;
- (void) noteSelectionIsChanging;
- (void) noteSelectionDidChange;
- (void) noteColumnDidResizeWithOldWidth: (CGFloat) oldWidth;
- (CGFloat) _spaceTakenByColumn: (NSTableColumn *) column;
- (BOOL) dataSourceCanSetObjectValue;
- (void) dataSourceSetObjectValue: object
                   forTableColumn: (NSTableColumn *) tableColumn
                              row: (NSInteger) row;

@end

@interface NSTableHeaderView (NSTableHeaderViewDefaultHeight)
+ (CGFloat) _defaultHeight;
@end

@interface NSTableView ()
- (BOOL) _selectionIsEmphasized;
- (void) _endEditingOfCell;
- (void) _editCellViewAtColumn: (NSInteger) column row: (NSInteger) row;
- (void) _setSelectedRowIndexes: (NSIndexSet *) value announce: (BOOL) announce;
- (BOOL) _isGroupRow: (NSInteger) row;
- (void) _resizeColumn: (NSTableColumn *) column toWidth: (CGFloat) width;
- (void) _readPersistentTableColumns;
- (void) _restoreColumnsWithSettingsFor: (NSArray *) restored;
- (CGFloat) _indentationInWidthOfColumn: (NSTableColumn *) column;
- (void) _writePersistentTableColumns;
- (NSArray *) _savedSortDescriptors;
- (void) _handSavedSortDescriptorsTo: (id) controller;
- (void) _readPersistentSortDescriptors;
- (void) _writePersistentSortDescriptors;
- (void) _announceRestoredSortDescriptors;
- (void) _resizeColumns: (NSArray *) columns uniformlyBy: (CGFloat) delta;
- (NSInteger) _dropIndicatorRow;
- (BOOL) _dropIndicatorIsOn;
- (BOOL) _dataSourceWritesRows;
- (BOOL) _dataSourceHasPasteboardWriters;
- (id<NSPasteboardWriting>) _pasteboardWriterForRow: (NSInteger) row;
@end

// The saved columns are this implementation's own format; Apple does not document
// its format. A defaults array holds one dictionary per column, in table order.
// Only string identifiers can be saved.
static NSString *savedColumnsKey(NSString *name) {
    return [@"NSTableView Columns " stringByAppendingString: name];
}

static NSString *savedSortKey(NSString *name) {
    return [@"NSTableView Sort Descriptors " stringByAppendingString: name];
}

// The only selectors taken from or put into the defaults, which must not name an arbitrary method
static NSString *comparisonSelector(id selectorName) {
    for (NSString *known in [NSArray arrayWithObjects: @"compare:", @"caseInsensitiveCompare:", @"localizedCompare:",
                                     @"localizedStandardCompare:", @"localizedCaseInsensitiveCompare:", nil])
        if ([known isEqual: selectorName])
            return known;
    return nil;
}

// The saved entries that name a column; the defaults may hold anything.
static NSArray *savedColumns(NSString *name) {
    NSMutableArray *entries = [NSMutableArray array];

    for (id entry in [[NSUserDefaults standardUserDefaults] arrayForKey: savedColumnsKey(name)])
        if ([entry isKindOfClass: [NSDictionary class]] &&
            [[entry objectForKey: @"identifier"] isKindOfClass: [NSString class]])
            [entries addObject: entry];
    return entries;
}

// Removes and returns the first column with the identifier, so that columns sharing one are matched in order.
static NSTableColumn *takeColumn(NSMutableArray *columns, NSString *identifier) {
    NSUInteger i, count = [columns count];

    for (i = 0; i < count; i++) {
        NSTableColumn *column = [columns objectAtIndex: i];

        if ([[column identifier] isEqual: identifier]) {
            [[column retain] autorelease];
            [columns removeObjectAtIndex: i];
            return column;
        }
    }
    return nil;
}
// What happened to a row view since it was last drawn, kept on it
enum {
    rowAsDrawn,
    rowMadeAhead,     // its missing cell views were asked for ahead of drawing
    rowSentWillDraw,  // and the display cycle has sent it -viewWillDraw
    rowCellsReloaded, // its cell views are to be asked for again
};
static char rowStateKey;

static int rowState(NSTableRowView *rowView) {
    return [objc_getAssociatedObject(rowView, &rowStateKey) intValue];
}

static void setRowState(NSTableRowView *rowView, int state) {
    objc_setAssociatedObject(rowView, &rowStateKey, state == rowAsDrawn ? nil : [NSNumber numberWithInt: state],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The display cycle sends a row view made ahead of drawing -viewWillDraw: -drawRow:clipRect: does not send it again
@implementation NSTableRowView (NSTableViewMadeAhead)
- (void) viewWillDraw {
    if (rowState(self) == rowMadeAhead)
        setRowState(self, rowSentWillDraw);
    [super viewWillDraw];
}
@end

@implementation NSTableView

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

// The accessors are in the NSTableViewStyle category below.
@dynamic style;

- (id) _replacementKeyPathForBinding: (id) binding {
    if ([binding isEqual: @"selectionIndexes"])
        return @"selectedRowIndexes";
    return [super _replacementKeyPathForBinding: binding];
}

// Private, but programs that draw a sort indicator of their own ask the table classes for it. Black-box observation on
// Mac OS X 10.14.4: NSTableView and NSOutlineView answer the two sort indicator images of +[NSImage imageNamed:].
+ (NSImage *) _defaultTableHeaderSortImage {
    return [NSImage imageNamed: @"NSAscendingSortIndicator"];
}

+ (NSImage *) _defaultTableHeaderReverseSortImage {
    return [NSImage imageNamed: @"NSDescendingSortIndicator"];
}

+ (Class) _binderClassForBinding: (id) binding {
    if ([binding isEqual: @"content"])
        return [_NSTableViewContentBinder class];
    return [_NSKVOBinder class];
}

- (void) _boundValuesChanged {
    [_tableColumns makeObjectsPerformSelector: @selector(_boundValuesChanged)];
    [self reloadData];
}

- (void) _establishBindingsWithDestinationIfUnbound: (id) destination {
    // this method is called after table column bindings have been established.
    // if the table view doesn't have any bindings at this point, it needs to
    // have its content, sortDescriptors and selectedIndexes bindings
    // established
    // Only an array controller has the objects, the order and the selection to bind to: a column may as well be bound
    // to another object, such as the user defaults controller (Cocoa Bindings, "NSTableColumn").
    if (![destination isKindOfClass: [NSArrayController class]])
        return;
    if ([[self _allUsedBinders] count] == 0) {
        [self bind: @"content"
                   toObject: destination
                withKeyPath: @"arrangedObjects"
                    options: nil];
        [self _handSavedSortDescriptorsTo: destination];
        [self bind: @"sortDescriptors"
                   toObject: destination
                withKeyPath: @"sortDescriptors"
                    options: nil];
        [self bind: @"selectionIndexes"
                   toObject: destination
                withKeyPath: @"selectionIndexes"
                    options: nil];
    }
}

// The keys -initWithCoder: reads; there is no unkeyed form
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    // The row views, which hold the cell views, are made again by the copy; decoded ones would be stray views
    NSMutableArray *subviews = _subviews;
    NSMutableArray *archived = [subviews mutableCopy];
    for (NSView *view in [NS_EXTRA(NSTableView, self)->_rowViews allValues])
        [archived removeObjectIdenticalTo: view];
    _subviews = archived;
    @try {
        [super encodeWithCoder: coder];
    } @finally {
        _subviews = subviews;
        [archived release];
    }

    unsigned flags = NS_EXTRA(NSTableView, self)->_allowsColumnReordering ? 0x80000000 : 0;
    flags |= NS_EXTRA(NSTableView, self)->_allowsColumnResizing ? 0x40000000 : 0;
    flags |= NS_EXTRA(NSTableView, self)->_allowsEmptySelection ? 0x10000000 : 0;
    flags |= NS_EXTRA(NSTableView, self)->_allowsMultipleSelection ? 0x08000000 : 0;
    flags |= NS_EXTRA(NSTableView, self)->_allowsColumnSelection ? 0x04000000 : 0;
    flags |= NS_EXTRA(NSTableView, self)->_alternatingRowBackground ? 0x00800000 : 0;
    [coder encodeInt: flags forKey: @"NSTvFlags"];
    [coder encodeInt: NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle forKey: @"NSColumnAutoresizingStyle"];
    [coder encodeObject: _headerView forKey: @"NSHeaderView"];
    [coder encodeObject: _cornerView forKey: @"NSCornerView"];
    [coder encodeObject: _tableColumns forKey: @"NSTableColumns"];
    [coder encodeObject: _backgroundColor forKey: @"NSBackgroundColor"];
    [coder encodeObject: _gridColor forKey: @"NSGridColor"];
    [coder encodeFloat: _standardRowHeight forKey: @"NSRowHeight"];
    [coder encodeFloat: _intercellSpacing.width forKey: @"NSIntercellSpacingWidth"];
    [coder encodeFloat: _intercellSpacing.height forKey: @"NSIntercellSpacingHeight"];
    [coder encodeInteger: NS_EXTRA(NSTableView, self)->_selectionHighlightStyle
                  forKey: @"NSTableViewSelectionHighlightStyle"];
    [coder encodeInteger: NS_EXTRA(NSTableView, self)->_rowSizeStyle forKey: @"NSTableViewRowSizeStyle"];
    [coder encodeInt: NS_EXTRA(NSTableView, self)->_gridStyleMask forKey: @"NSGridStyleMask"];
    [coder encodeBool: NS_EXTRA(NSTableView, self)->_allowsTypeSelect forKey: @"NSAllowsTypeSelect"];
    [coder encodeInteger: NS_EXTRA(NSTableView, self)->_draggingSourceMaskLocal forKey: @"NSDraggingSourceMaskForLocal"];
    [coder encodeInteger: NS_EXTRA(NSTableView, self)->_draggingSourceMaskNonLocal
                  forKey: @"NSDraggingSourceMaskForNonLocal"];
    if ([NS_EXTRA(NSTableView, self)->_registeredNibs count] != 0)
        [coder encodeObject: NS_EXTRA(NSTableView, self)->_registeredNibs forKey: @"NSTableViewArchivedReusableViewsKey"];
    // The table keeps its own target and action, not the control's
    [coder encodeConditionalObject: [self target] forKey: @"NSControlTarget"];
    if (NS_EXTRA(NSTableView, self)->_action != NULL)
        [coder encodeObject: NSStringFromSelector(NS_EXTRA(NSTableView, self)->_action) forKey: @"NSControlAction"];

    // Our keys, written for what is not the default: how an Apple archive holds these is not known
    if (NS_EXTRA(NSTableView, self)->_rowSizeStyle != NSTableViewRowSizeStyleCustom &&
        NS_EXTRA(NSTableView, self)->_styledRowHeight != _standardRowHeight)
        [coder encodeFloat: NS_EXTRA(NSTableView, self)->_styledRowHeight forKey: @"DarlingStyledRowHeight"];
    if (_doubleAction != NULL)
        [coder encodeObject: NSStringFromSelector(_doubleAction) forKey: @"DarlingDoubleAction"];
    // A comparator block cannot be archived; the orders after one are dropped with it
    NSUInteger ordered = 0;
    for (NSSortDescriptor *descriptor in NS_EXTRA(NSTableView, self)->_sortDescriptors) {
        if ([descriptor selector] == NULL)
            break;
        ordered++;
    }
    if (ordered != 0)
        [coder encodeObject: [NS_EXTRA(NSTableView, self)->_sortDescriptors subarrayWithRange: NSMakeRange(0, ordered)]
                     forKey: @"DarlingSortDescriptors"];
}

// QUIRK: clickedRow and clickedColumn answer the click only while the click is being handled (the action and
// double action messages); the click's end puts both back to -1, and a table that has not been clicked reports -1
// too. Observed on macOS 26.7.3 (black-box, tier 2): the test below was run there and passes. The documentation of
// clickedRow and clickedColumn says they are meaningful in the action and double-action methods and does not say
// what they return afterwards.
// Test: test_clicked_row_and_column_are_reset_after_the_click in tests/appkit-table-click-beside-columns.m.
static void forgetClickedCell(NSTableView *table) {
    NS_EXTRA(NSTableView, table)->_clickedColumn = -1;
    NS_EXTRA(NSTableView, table)->_clickedRow = -1;
}

// The first click of a click sequence sends the action, the second the double action.
static void sendClickAction(NSTableView *table, NSInteger clickCount) {
    if (clickCount < 2)
        [table sendAction: [table action] to: [table target]];
    else if (clickCount == 2)
        [table sendAction: [table doubleAction] to: [table target]];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];
    forgetClickedCell(self);

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned flags = [keyed decodeIntForKey: @"NSTvFlags"];

        NS_EXTRA(NSTableView, self)->_awaitingAwakeFromNib = YES;
        // A nib says whether it is on; without the key it is, the documented default
        NS_EXTRA(NSTableView, self)->_allowsTypeSelect = ![keyed containsValueForKey: @"NSAllowsTypeSelect"] ||
                [keyed decodeBoolForKey: @"NSAllowsTypeSelect"];
        _doubleAction = NSSelectorFromString([keyed decodeObjectForKey: @"DarlingDoubleAction"]);
        NS_EXTRA(NSTableView, self)->_sortDescriptors = [[keyed decodeObjectForKey: @"DarlingSortDescriptors"] copy];

        // -target and -action answer from the table's ivars, not from the control's
        storeWeakOwner(&NS_EXTRA(NSTableView, self)->_target, [keyed decodeObjectForKey: @"NSControlTarget"]);
        NS_EXTRA(NSTableView, self)->_action = NSSelectorFromString([keyed decodeObjectForKey: @"NSControlAction"]);

        _headerView = [[keyed decodeObjectForKey: @"NSHeaderView"] retain];
        [_headerView setTableView: self];
        _cornerView = [[keyed decodeObjectForKey: @"NSCornerView"] retain];
        _tableColumns = [[NSMutableArray alloc]
                initWithArray: [keyed decodeObjectForKey: @"NSTableColumns"]];
        [_tableColumns makeObjectsPerformSelector: @selector(setTableView:)
                                       withObject: self];
        _backgroundColor =
                [[keyed decodeObjectForKey: @"NSBackgroundColor"] retain];
        _gridColor = [[keyed decodeObjectForKey: @"NSGridColor"] retain];
        NS_EXTRA(NSTableView, self)->_rowHeightsCount = 0;
        NS_EXTRA(NSTableView, self)->_rowHeights = NULL;
        _standardRowHeight = [keyed decodeFloatForKey: @"NSRowHeight"];
        NS_EXTRA(NSTableView, self)->_allowsColumnReordering = (flags & 0x80000000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_allowsColumnResizing = (flags & 0x40000000) ? YES : NO;
        if ([keyed containsValueForKey: @"NSColumnAutoresizingStyle"])
            NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle = [keyed decodeIntForKey: @"NSColumnAutoresizingStyle"];
        else
            NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle = (flags & 0x00008000) ? NSTableViewUniformColumnAutoresizingStyle : NSTableViewLastColumnOnlyAutoresizingStyle;
        NS_EXTRA(NSTableView, self)->_allowsMultipleSelection = (flags & 0x08000000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_allowsEmptySelection = (flags & 0x10000000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_allowsColumnSelection = (flags & 0x04000000) ? YES : NO;
        // Interface Builder archives the spacing as two floats; the documented default is {3, 2}.
        _intercellSpacing = NSMakeSize(3.0, 2.0);
        if ([keyed containsValueForKey: @"NSIntercellSpacingWidth"])
            _intercellSpacing.width = [keyed decodeFloatForKey: @"NSIntercellSpacingWidth"];
        if ([keyed containsValueForKey: @"NSIntercellSpacingHeight"])
            _intercellSpacing.height = [keyed decodeFloatForKey: @"NSIntercellSpacingHeight"];
        NS_EXTRA(NSTableView, self)->_selectionHighlightStyle = NSTableViewSelectionHighlightStyleRegular;
        if ([keyed containsValueForKey: @"NSTableViewSelectionHighlightStyle"])
            NS_EXTRA(NSTableView, self)->_selectionHighlightStyle = (NSTableViewSelectionHighlightStyle) [keyed
                    decodeIntegerForKey: @"NSTableViewSelectionHighlightStyle"];
        // An archive without the key predates row size styles: its rows keep NSRowHeight (Custom),
        // not the Default style's metrics.
        if ([keyed containsValueForKey: @"NSTableViewRowSizeStyle"]) {
            NS_EXTRA(NSTableView, self)->_rowSizeStyle =
                    (NSTableViewRowSizeStyle) [keyed decodeIntegerForKey: @"NSTableViewRowSizeStyle"];
            // The nib's NSRowHeight keeps governing the rows; the style's metrics apply once
            // the style or the table style is set at run time.
            NS_EXTRA(NSTableView, self)->_styledRowHeight = _standardRowHeight;
        }
        if ([keyed containsValueForKey: @"DarlingStyledRowHeight"])
            NS_EXTRA(NSTableView, self)->_styledRowHeight = [keyed decodeFloatForKey: @"DarlingStyledRowHeight"];
        NS_EXTRA(NSTableView, self)->_selectedRowIndexes = [[NSIndexSet alloc] init];
        NS_EXTRA(NSTableView, self)->_lastSelectedRow = -1;
        NS_EXTRA(NSTableView, self)->_shiftAnchor = NS_EXTRA(NSTableView, self)->_keyAnchor = -1;
        NS_EXTRA(NSTableView, self)->_selectedColumns = [[NSMutableArray alloc] init];
        NS_EXTRA(NSTableView, self)->_registeredNibs = [[NSMutableDictionary alloc] init];
        // The cell views drawn into a view-based table in Interface Builder
        // are archived as one nib per view identifier, for
        // -makeViewWithIdentifier:owner: to make the views from, as if they
        // had been registered with -registerNib:forIdentifier:.
        // Test: tests/appkit-table-archived-cell-views.m
        id reusableViews = [keyed decodeObjectForKey: @"NSTableViewArchivedReusableViewsKey"];
        if ([reusableViews isKindOfClass: [NSDictionary class]]) {
            for (id identifier in reusableViews) {
                id nib = [reusableViews objectForKey: identifier];

                if ([identifier isKindOfClass: [NSString class]] && [nib isKindOfClass: [NSNib class]])
                    [NS_EXTRA(NSTableView, self)->_registeredNibs setObject: nib forKey: identifier];
            }
        }
        NS_EXTRA(NSTableView, self)->_cellViews = [[NSMutableDictionary alloc] init];
        NS_EXTRA(NSTableView, self)->_rowViews = [[NSMutableDictionary alloc] init];
        NS_EXTRA(NSTableView, self)->_reuseQueues = [[NSMutableDictionary alloc] init];
        _editedColumn = -1;
        _editedRow = -1;
        NS_EXTRA(NSTableView, self)->_numberOfRows = -1;
        NS_EXTRA(NSTableView, self)->_draggingRow = -1;
        NS_EXTRA(NSTableView, self)->_draggingSourceMaskLocal = NSDragOperationEvery;
        NS_EXTRA(NSTableView, self)->_draggingSourceMaskNonLocal = NSDragOperationNone;
        // Nibs archive "every operation" as -1; NSDragOperationEvery is 32 bits wide here.
        if ([keyed containsValueForKey: @"NSDraggingSourceMaskForLocal"])
            NS_EXTRA(NSTableView, self)->_draggingSourceMaskLocal = (NSDragOperation) [keyed
                    decodeIntegerForKey: @"NSDraggingSourceMaskForLocal"] &
                    NSDragOperationEvery;
        if ([keyed containsValueForKey: @"NSDraggingSourceMaskForNonLocal"])
            NS_EXTRA(NSTableView, self)->_draggingSourceMaskNonLocal = (NSDragOperation) [keyed
                    decodeIntegerForKey: @"NSDraggingSourceMaskForNonLocal"] &
                    NSDragOperationEvery;

        // row background and grid attributes for OS X >= 10.3
        NS_EXTRA(NSTableView, self)->_alternatingRowBackground = (flags & 0x00800000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_floatsGroupRows = YES;
        if ([keyed containsValueForKey: @"NSGridStyleMask"])
            NS_EXTRA(NSTableView, self)->_gridStyleMask = (NSTableViewGridLineStyle)[keyed decodeIntForKey: @"NSGridStyleMask"];
        else
            NS_EXTRA(NSTableView, self)->_gridStyleMask = NSTableViewGridNone;
    } else {
        NS_EXTRA(NSTableView, self)->_rowHeightsCount = 0;
        NS_EXTRA(NSTableView, self)->_rowHeights = NULL;
        NS_EXTRA(NSTableView, self)->_selectedRowIndexes = [[NSIndexSet alloc] init];
        NS_EXTRA(NSTableView, self)->_lastSelectedRow = -1;
        NS_EXTRA(NSTableView, self)->_shiftAnchor = NS_EXTRA(NSTableView, self)->_keyAnchor = -1;
        NS_EXTRA(NSTableView, self)->_selectedColumns = [[NSMutableArray alloc] init];
        _editedColumn = -1;
        _editedRow = -1;
        NS_EXTRA(NSTableView, self)->_numberOfRows = -1;
        NS_EXTRA(NSTableView, self)->_draggingRow = -1;
        _intercellSpacing = NSMakeSize(3.0, 2.0);
        _standardRowHeight = 16.0;
        NS_EXTRA(NSTableView, self)->_allowsColumnReordering = YES;
        NS_EXTRA(NSTableView, self)->_allowsTypeSelect = YES;
        NS_EXTRA(NSTableView, self)->_allowsColumnResizing = YES;
        NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;

        id headerView = nil, cornerView = nil, cols = nil;
        id bgColor = nil, gridColor = nil;
        float spacingW = 3.0, spacingH = 2.0, rowH = 16.0;
        SEL action = NULL, doubleAction = NULL;
        int flags = 0;

        // Layout as recorded from Mac archives (one for every class version): header
        // view, corner view, table columns, cell spacing, background and grid colours, row
        // height, action, double action and a flag word, then the delegate, the data
        // source and the target. The flag word holds column reordering in bit 31, column
        // resizing in 30, empty selection in 28, multiple selection in 27, column
        // selection in 26, alternating row backgrounds in 23 and uniform column
        // autoresizing in 15. The grid style and autosave name are not archived.
        [coder decodeValuesOfObjCTypes: "@@@ff@@f::i", &headerView, &cornerView, &cols, &spacingW, &spacingH, &bgColor,
                                        &gridColor, &rowH, &action, &doubleAction, &flags];
        id aDelegate = [coder decodeObject];
        storeWeakOwner(&_dataSource, [coder decodeObject]);
        storeWeakOwner(&NS_EXTRA(NSTableView, self)->_target, [coder decodeObject]);
        [self setDelegate: aDelegate];

        _headerView = headerView;
        [_headerView setTableView: self];
        _cornerView = cornerView;
        if ([cols isKindOfClass: [NSArray class]]) {
            _tableColumns = [cols mutableCopy];
        } else {
            _tableColumns = [[NSMutableArray alloc] init];
        }
        [cols release];
        [_tableColumns makeObjectsPerformSelector: @selector(setTableView:) withObject: self];

        _intercellSpacing = NSMakeSize(spacingW, spacingH);
        _backgroundColor = bgColor;
        _gridColor = gridColor;
        _standardRowHeight = rowH > 0 ? rowH : 16.0;
        NS_EXTRA(NSTableView, self)->_action = action;
        _doubleAction = doubleAction;

        NS_EXTRA(NSTableView, self)->_allowsColumnReordering = (flags & 0x80000000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_allowsColumnResizing = (flags & 0x40000000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle = (flags & 0x00008000) ? NSTableViewUniformColumnAutoresizingStyle : NSTableViewLastColumnOnlyAutoresizingStyle;
        NS_EXTRA(NSTableView, self)->_allowsMultipleSelection = (flags & 0x08000000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_allowsEmptySelection = (flags & 0x10000000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_allowsColumnSelection = (flags & 0x04000000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_alternatingRowBackground = (flags & 0x00800000) ? YES : NO;
        NS_EXTRA(NSTableView, self)->_gridStyleMask = NSTableViewGridNone;
    }
    return self;
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    forgetClickedCell(self);
    NS_EXTRA(NSTableView, self)->_rowHeightsCount = 0;
    NS_EXTRA(NSTableView, self)->_rowHeights = NULL;
    _standardRowHeight = NSTableViewDefaultRowHeight;
    _intercellSpacing = NSMakeSize(3.0, 2.0);
    NS_EXTRA(NSTableView, self)->_selectedRowIndexes = [[NSIndexSet alloc] init];
    NS_EXTRA(NSTableView, self)->_lastSelectedRow = -1;
    NS_EXTRA(NSTableView, self)->_shiftAnchor = NS_EXTRA(NSTableView, self)->_keyAnchor = -1;
    NS_EXTRA(NSTableView, self)->_selectedColumns = [[NSMutableArray alloc] init];
    NS_EXTRA(NSTableView, self)->_registeredNibs = [[NSMutableDictionary alloc] init];
    NS_EXTRA(NSTableView, self)->_cellViews = [[NSMutableDictionary alloc] init];
    NS_EXTRA(NSTableView, self)->_rowViews = [[NSMutableDictionary alloc] init];
        NS_EXTRA(NSTableView, self)->_reuseQueues = [[NSMutableDictionary alloc] init];
    _editedColumn = -1;
    _editedRow = -1;
    NS_EXTRA(NSTableView, self)->_numberOfRows = -1;
    NS_EXTRA(NSTableView, self)->_draggingRow = -1;
    NS_EXTRA(NSTableView, self)->_draggingSourceMaskLocal = NSDragOperationEvery;
    NS_EXTRA(NSTableView, self)->_draggingSourceMaskNonLocal = NSDragOperationNone;

    NS_EXTRA(NSTableView, self)->_allowsColumnReordering = YES;
    NS_EXTRA(NSTableView, self)->_allowsTypeSelect = YES;
    NS_EXTRA(NSTableView, self)->_allowsColumnResizing = YES;
    NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
    NS_EXTRA(NSTableView, self)->_allowsMultipleSelection = NO;
    NS_EXTRA(NSTableView, self)->_allowsEmptySelection = YES;
    NS_EXTRA(NSTableView, self)->_allowsColumnSelection = YES;

    // The default header height is a QUIRK, see +[NSTableHeaderView _defaultHeight].
    _headerView = [[NSTableHeaderView alloc]
            initWithFrame: NSMakeRect(0, 0, [self bounds].size.width, [NSTableHeaderView _defaultHeight])];
    [_headerView setTableView: self];

    _cornerView = [[NSTableCornerView alloc]
            initWithFrame: NSMakeRect(0, 0, _standardRowHeight,
                                      _standardRowHeight)];

    _tableColumns = [[NSMutableArray alloc] init];
    _backgroundColor = [[NSColor controlBackgroundColor] retain];
    _gridColor = [[NSColor gridColor] retain];

    // row background and grid attributes for OS X >= 10.3
    NS_EXTRA(NSTableView, self)->_alternatingRowBackground = NO;
    NS_EXTRA(NSTableView, self)->_gridStyleMask = NSTableViewGridNone;
    NS_EXTRA(NSTableView, self)->_floatsGroupRows = YES;

    return self;
}

- (void) dealloc {
    objc_storeWeak(&_delegate, nil);
    objc_storeWeak(&_dataSource, nil);
    objc_storeWeak(&NS_EXTRA(NSTableView, self)->_target, nil);
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    free(NS_EXTRA(NSTableView, self)->_rowHeights);
    NS_EXTRA(NSTableView, self)->_rowHeights = NULL;
    NS_EXTRA(NSTableView, self)->_rowHeightsCount = 0;
    [_headerView release];
    [_cornerView release];
    // A column the application still holds must not message the freed table
    for (NSTableColumn *column in _tableColumns)
        if ([column tableView] == self)
            [column setTableView: nil];
    [_tableColumns release];
    [_backgroundColor release];
    [_gridColor release];
    [NS_EXTRA(NSTableView, self)->_selectedRowIndexes release];
    [NS_EXTRA(NSTableView, self)->_draggedRows release];
    [NS_EXTRA(NSTableView, self)->_selectedColumns release];
    [NS_EXTRA(NSTableView, self)->_sortDescriptors release];
    [NS_EXTRA(NSTableView, self)->_registeredNibs release];
    [NS_EXTRA(NSTableView, self)->_hiddenRows release];
    [NS_EXTRA(NSTableView, self)->_cellViews release];
    [NS_EXTRA(NSTableView, self)->_rowViews release];
    [NS_EXTRA(NSTableView, self)->_reuseQueues release];
    [NS_EXTRA(NSTableView, self)->_typeSelectString release];
    [NS_EXTRA(NSTableView, self)->_toolTipSignature release];
    [NS_EXTRA(NSTableView, self)->_indicatorImages release];
    [NS_EXTRA(NSTableView, self)->_autosaveName release];
    [NS_EXTRA(NSTableView, self)->_styleData release];
    NS_EXTRA(NSTableView, self)->_styleData = nil;
    NS_EXTRA_FREE(NSTableView, self);
    [super dealloc];
}

// The target, data source and delegate are zeroing weak references, as the public documentation declares them
- target {
    return objc_loadWeak(&NS_EXTRA(NSTableView, self)->_target);
}

- (SEL) action {
    return NS_EXTRA(NSTableView, self)->_action;
}

- (SEL) doubleAction {
    return _doubleAction;
}

- dataSource {
    return objc_loadWeak(&_dataSource);
}

- delegate {
    id diffable = NS_EXTRA(NSTableView, self)->_diffableDelegate;
    return diffable != nil ? [diffable _forwardedTableDelegate] : objc_loadWeak(&_delegate);
}

- (NSTableHeaderView *) headerView {
    return _headerView;
}

// QUIRK: in a scroll view with overlay scrollers a table view has no corner
// view of its own: the default corner view comes back when the scroller style
// changes to legacy, and a corner view the application set is kept. Not
// documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3
// (tier 2), probes mac-probes/aqua-metric-followups.m and -2.m of the research
// notes. Test: appkit-table-default-metrics.m (test_quirk_corner_view_overlay)
- (NSView *) cornerView {
    if ([_cornerView isMemberOfClass: [NSTableCornerView class]] &&
        [[self enclosingScrollView] scrollerStyle] == NSScrollerStyleOverlay)
        return nil;
    return [[_cornerView retain] autorelease];
}

- (CGFloat) rowHeight {
    return _standardRowHeight;
}

- (NSSize) intercellSpacing {
    return _intercellSpacing;
}

- (NSColor *) backgroundColor {
    return _backgroundColor;
}

- (NSColor *) gridColor {
    return _gridColor;
}

- (NSString *) autosaveName {
    return NS_EXTRA(NSTableView, self)->_autosaveName;
}

// deprecated in OS X >= 10.3
// use gridStyleMask instead
- (BOOL) drawsGrid {
    return NS_EXTRA(NSTableView, self)->_gridStyleMask != NSTableViewGridNone;
}

- (NSTableViewSelectionHighlightStyle) selectionHighlightStyle {
    return NS_EXTRA(NSTableView, self)->_selectionHighlightStyle;
}

- (BOOL) usesAutomaticRowHeights {
    return NS_EXTRA(NSTableView, self)->_usesAutomaticRowHeights;
}

- (void) setUsesAutomaticRowHeights: (BOOL) value {
    value = value != NO;
    BOOL old = NS_EXTRA(NSTableView, self)->_usesAutomaticRowHeights;
    NS_EXTRA(NSTableView, self)->_usesAutomaticRowHeights = value;
    if (old != value && NS_EXTRA(NSTableView, self)->_rowHeights != NULL &&
        NS_EXTRA(NSTableView, self)->_rowHeightsCount > 0) {
        NSInteger count = [self numberOfRows];
        if (count > 0)
            [self noteHeightOfRowsWithIndexesChanged:
                          [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, (NSUInteger) count)]];
    }
}

- (BOOL) floatsGroupRows {
    return NS_EXTRA(NSTableView, self)->_floatsGroupRows;
}

- (NSTableViewRowSizeStyle) rowSizeStyle {
    return NS_EXTRA(NSTableView, self)->_rowSizeStyle;
}

// Darling has no sidebar size setting; the system style is a placeholder, NEEDS-REAL-MAC.
- (NSTableViewRowSizeStyle) effectiveRowSizeStyle {
    if (NS_EXTRA(NSTableView, self)->_rowSizeStyle == NSTableViewRowSizeStyleDefault)
        return NSTableViewCurrentRowSizeStyle();
    return NS_EXTRA(NSTableView, self)->_rowSizeStyle;
}

- (BOOL) allowsColumnReordering {
    return NS_EXTRA(NSTableView, self)->_allowsColumnReordering;
}

- (BOOL) allowsColumnResizing {
    return NS_EXTRA(NSTableView, self)->_allowsColumnResizing;
}

// The deprecated flag maps onto the style: YES is uniform autoresizing, NO the
// last-column-only style, and reading it reports YES for the uniform and the
// two sequential styles.
- (BOOL) autoresizesAllColumnsToFit {
    switch (NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle) {
    case NSTableViewUniformColumnAutoresizingStyle:
    case NSTableViewSequentialColumnAutoresizingStyle:
    case NSTableViewReverseSequentialColumnAutoresizingStyle:
        return YES;
    default:
        return NO;
    }
}

- (NSTableViewColumnAutoresizingStyle) columnAutoresizingStyle {
    return NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle;
}

- (void) setColumnAutoresizingStyle: (NSTableViewColumnAutoresizingStyle) style {
    // An out-of-range style is ignored
    if (style > NSTableViewFirstColumnOnlyAutoresizingStyle)
        return;
    NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle = style;
}

- (BOOL) allowsMultipleSelection {
    return NS_EXTRA(NSTableView, self)->_allowsMultipleSelection;
}

- (BOOL) allowsEmptySelection {
    return NS_EXTRA(NSTableView, self)->_allowsEmptySelection;
}

- (BOOL) allowsColumnSelection {
    return NS_EXTRA(NSTableView, self)->_allowsColumnSelection;
}

- (BOOL) allowsTypeSelect {
    return NS_EXTRA(NSTableView, self)->_allowsTypeSelect;
}

- (BOOL) autosaveTableColumns {
    return NS_EXTRA(NSTableView, self)->_autosaveTableColumns;
}

// row background and grid attributes for OS X >= 10.3
- (BOOL) usesAlternatingRowBackgroundColors {
    return NS_EXTRA(NSTableView, self)->_alternatingRowBackground;
}

- (NSTableViewGridLineStyle) gridStyleMask {
    return NS_EXTRA(NSTableView, self)->_gridStyleMask;
}

// The data source must answer numberOfRowsInTableView: unless the table gets
// its rows from a content binding. A data source that does not is reported
// once, when it is set, or, for one a nib sets, on the first -numberOfRows
// after the nib is loaded, by which time the nib's bindings are made.
// Observed on macOS 26.7.3 and Mac OS X 10.14.4 (tests/appkit-table-data-source-check.m).
- (void) _checkDataSource {
    LOAD_DATA_SOURCE;
    NS_EXTRA(NSTableView, self)->_dataSourceCheckPending = NO;
    if (_dataSource == nil || [self _binderForBinding: @"content"] != nil ||
        [_dataSource respondsToSelector: @selector(numberOfRowsInTableView:)])
        return;
    NSLog(@"*** Illegal NSTableView data source (%@).  Must implement "
          @"numberOfRowsInTableView: and tableView:objectValueForTableColumn:row:",
          _dataSource);
}

- (void) awakeFromNib {
    [super awakeFromNib];
    NS_EXTRA(NSTableView, self)->_awaitingAwakeFromNib = NO;
}

- (NSInteger) numberOfRows {
    LOAD_DATA_SOURCE;
    if (NS_EXTRA(NSTableView, self)->_dataSourceCheckPending && !NS_EXTRA(NSTableView, self)->_awaitingAwakeFromNib)
        [self _checkDataSource];

    if (NS_EXTRA(NSTableView, self)->_numberOfRows < 0) {
        id binding = [self _binderForBinding: @"content"];

        if (binding)
            NS_EXTRA(NSTableView, self)->_numberOfRows = [binding numberOfRows];

        if (NS_EXTRA(NSTableView, self)->_numberOfRows < 0) {
            if (_dataSource == nil)
                NS_EXTRA(NSTableView, self)->_numberOfRows = 0;
            else if ([_dataSource respondsToSelector: @selector(numberOfRowsInTableView:)])
                NS_EXTRA(NSTableView, self)->_numberOfRows = [_dataSource numberOfRowsInTableView: self];
            else
                NS_EXTRA(NSTableView, self)->_numberOfRows = 0;
        }
    }

    return NS_EXTRA(NSTableView, self)->_numberOfRows;
}

- (NSUInteger) numberOfColumns {
    return [_tableColumns count];
}

- (NSArray *) tableColumns {
    return _tableColumns;
}

- (NSInteger) columnWithIdentifier: (id) identifier {
    NSEnumerator *tableColumnEnumerator = [_tableColumns objectEnumerator];
    NSTableColumn *column;

    NSInteger idx = 0;
    while ((column = [tableColumnEnumerator nextObject]) != nil) {
        if ([[column identifier] isEqual: identifier])
            return idx;

        idx++;
    }

    return -1;
}

- (NSTableColumn *) tableColumnWithIdentifier: identifier {
    NSEnumerator *tableColumnEnumerator = [_tableColumns objectEnumerator];
    NSTableColumn *column;

    while ((column = [tableColumnEnumerator nextObject]) != nil)
        if ([[column identifier] isEqual: identifier])
            return column;

    return nil;
}

// Source-list row heights follow the macOS 26.7.3 NSTableViewStyleData metrics
// (24 / 28 / 32 pt for Small / Medium / Large); plain tables keep the system
// font line height. Only the laid-out rows follow the style: -rowHeight is not
// tied to it (a table keeps reporting the height that was set, as on macOS).
static CGFloat styledRowHeightForStyle(NSTableViewRowSizeStyle rowSizeStyle,
                                       NSTableViewStyle tableStyle) {
    if (tableStyle == NSTableViewStyleSourceList) {
        switch (rowSizeStyle) {
        case NSTableViewRowSizeStyleSmall:
            return 24.0;
        case NSTableViewRowSizeStyleLarge:
            return 32.0;
        default:
            return 28.0;
        }
    }
    NSControlSize size = rowSizeStyle == NSTableViewRowSizeStyleSmall
                                 ? NSSmallControlSize
                                 : NSRegularControlSize;

    return [[NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: size]]
            defaultLineHeightForFont];
}

- (CGFloat) _effectiveRowHeight {
    return NS_EXTRA(NSTableView, self)->_rowSizeStyle == NSTableViewRowSizeStyleCustom ? _standardRowHeight
                                                          : NS_EXTRA(NSTableView, self)->_styledRowHeight;
}

- (void) _updateLayoutForStyledRowHeightChange {
    LOAD_DELEGATE;
    if (NS_EXTRA(NSTableView, self)->_rowSizeStyle != NSTableViewRowSizeStyleCustom)
        NS_EXTRA(NSTableView, self)->_styledRowHeight =
                styledRowHeightForStyle([self effectiveRowSizeStyle], [self style]);
    if (NS_EXTRA(NSTableView, self)->_rowHeights != NULL &&
        !(_delegate != nil && [_delegate respondsToSelector: @selector(tableView:heightOfRow:)])) {
        CGFloat height = [self _effectiveRowHeight];
        for (NSInteger i = 0; i < NS_EXTRA(NSTableView, self)->_rowHeightsCount; i++)
            NS_EXTRA(NSTableView, self)->_rowHeights[i] = height;
        [self _updateHiddenRowHeights];
    }
    NSInteger numberOfRows = NS_EXTRA(NSTableView, self)->_rowHeights != NULL
            ? NS_EXTRA(NSTableView, self)->_rowHeightsCount
            : NS_EXTRA(NSTableView, self)->_numberOfRows;
    if (numberOfRows > 0 && [_tableColumns count] > 0) {
        NSSize size = [self frame].size;
        size.height = NSMaxY([self rectOfRow: numberOfRows - 1]);
        if ([[self superview] isKindOfClass: [NSClipView class]])
            size.height = MAX(size.height, [[self superview] bounds].size.height);
        [self setFrameSize: size];
    }
    NSMutableDictionary *rowViews = NS_EXTRA(NSTableView, self)->_rowViews;
    for (NSNumber *key in rowViews) {
        NSInteger row = [key integerValue];
        if (row >= 0 && row < numberOfRows)
            [[rowViews objectForKey: key] setFrame: [self rectOfRow: row]];
    }
    [[self enclosingScrollView]
            setVerticalLineScroll: [self _effectiveRowHeight] + _intercellSpacing.height];
    [self setNeedsDisplay: YES];
}

static CGFloat rowHeightAtIndex(NSTableView *self, NSInteger index) {
    if (index >= 0 && index < NS_EXTRA(NSTableView, self)->_rowHeightsCount &&
        NS_EXTRA(NSTableView, self)->_rowHeights != NULL)
        return NS_EXTRA(NSTableView, self)->_rowHeights[index];

    return [self _effectiveRowHeight];
}

// The width a column takes in the table and its header, with its share of the intercell spacing.
// Observed on macOS 26.7.3 (black-box test, pinned by tests/appkit-table-hidden-columns.m): a hidden column takes no width at all, spacing included; the documentation of isHidden says only
// that the column stays in tableColumns and in the count.
- (CGFloat) _spaceTakenByColumn: (NSTableColumn *) column {
    return [column isHidden] ? 0. : [column width] + _intercellSpacing.width;
}

- (NSRect) rectOfRow: (NSInteger) row {
    NSRect rect = _bounds;
    NSInteger i;

    if (row < 0 || row >= [self numberOfRows]) {
        return NSZeroRect;
    }

    rect.origin.x = 0.;
    rect.origin.y = 0.;
    for (i = 0; i < row; i++)
        rect.origin.y += rowHeightAtIndex(self, i) + _intercellSpacing.height;

    rect.size.width = [self _widthOfRows];
    rect.size.height = rowHeightAtIndex(self, row) + _intercellSpacing.height;

    // QUIRK: where all rows are equally high, a hidden row has the rectangle above the next shown row, which is that of the shown
    // row before it. In a table with group rows it has no height. Not documented. Evidence: black-box observation on macOS 10.14.4
    // and 26.7.3 (tier 2); rows with heights of the delegate's are treated like a table with group rows (inference, not
    // observed). Test: tests/appkit-table-hidden-rows.m
    if ([NS_EXTRA(NSTableView, self)->_hiddenRows containsIndex: row]) {
        LOAD_DELEGATE;
        BOOL varying = [_delegate respondsToSelector: @selector(tableView:heightOfRow:)] ||
                       [_delegate respondsToSelector: @selector(outlineView:heightOfRowByItem:)] ||
                       [_delegate respondsToSelector: @selector(tableView:isGroupRow:)] ||
                       [_delegate respondsToSelector: @selector(outlineView:isGroupItem:)];
        rect.size.height = varying ? 0. : [self _effectiveRowHeight] + _intercellSpacing.height;
        rect.origin.y -= rect.size.height;
    }

    return rect;
}

- (NSRect) rectOfColumn: (NSInteger) column {
    NSInteger numberOfRows = [self numberOfRows];
    NSRect rect = _bounds;
    NSInteger i;

    if (column < 0 || column >= [_tableColumns count]) {
        [NSException raise: NSInternalInconsistencyException
                    format: @"rectOfColumn: invalid index %ld (valid {%d, %lu})",
                            (long) column, 0, (unsigned long) [_tableColumns count]];
    }

    // QUIRK: the rectangle of a hidden column is NSZeroRect, wherever the column is in the table: its y and
    // height are 0 as well, not the height of the shown columns; the documentation of isHidden and of
    // rectOfColumn: does not say. Observed on macOS 26.1 (arm64), 5 columns of 50 to 90 points: probe 657.R
    // "hidden=4 ... column 4 -> HIDDEN ; rectOfColumn:={{0,0},{0,0}}" (the same for the hidden columns 0, 2,
    // and 1 and 3), while a shown column gave "rectOfColumn:={{10,0},{65,172}}". The earlier observations (macOS
    // 26.7.3, 10.14.4, probe 657.1) printed x and width only. The header rect of a hidden column keeps the
    // header's height (probe 657.R "headerRectOfColumn:={{0,0},{0,28}}").
    // Test: tests/appkit-table-hidden-columns.m (test_rects_close_the_gap)
    if ([[_tableColumns objectAtIndex: column] isHidden])
        return NSZeroRect;

    rect.origin.x = 0.;
    for (i = 0; i < column; i++)
        rect.origin.x += [self _spaceTakenByColumn: [_tableColumns objectAtIndex: i]];
    rect.origin.y = 0.;

    rect.size.width = [self _spaceTakenByColumn: [_tableColumns objectAtIndex: column]];
    rect.size.height = 0.;
    for (i = 0; i < numberOfRows; i++)
        rect.size.height +=
                rowHeightAtIndex(self, i) + _intercellSpacing.height;
    rect.size.height =
            MAX(rect.size.height, [[self superview] bounds].size.height);

    return rect;
}

- (CGFloat) _widthOfColumns {
    CGFloat width = 0.;
    NSInteger i, count = [_tableColumns count];

    for (i = 0; i < count; i++)
        width += [self _spaceTakenByColumn: [_tableColumns objectAtIndex: i]];
    return width;
}

// Rows span the full table width (at least the shown columns' width), so rects and clicks
// beside narrow columns still hit the row (macOS 26.1 probe P19 Part A).
- (CGFloat) _widthOfRows {
    return MAX([self _widthOfColumns], NSWidth(_bounds));
}

// The rows from the one holding max(top, 0) to the one holding max(bottom - 1 pt, 0), clamped to the last row,
// on the row pitch of rectOfRow: (with the intercell spacing); length 0 if that row comes before the first one.
// None for an empty rect, one left or right of the rows, one ending at or above 0, or one starting past the rows.
// Observed on macOS 26.7.3 (tests/appkit-tableview-rows-in-rect.m, spacing 0 and 3x2): zero-height rects inside a
// row, at a row edge or above the table give {0, 0}; rects left of 0 or from the row width on give {0, 0}.
// A row counts once the rect reaches 1 pt into it (macOS 26.1 probes p13, p15: 0.5 pt excludes, 1.0 pt includes).
- (NSRange) rowsInRect: (NSRect) rect {
    NSInteger numberOfRows = [self numberOfRows];
    NSInteger i, first = -1, last = -1;
    CGFloat top = 0., maxY = rect.origin.y + rect.size.height;
    CGFloat firstY = MAX(rect.origin.y, 0.), lastY = MAX(maxY - 1., 0.);

    if (NSIsEmptyRect(rect) || maxY <= 0. || NSMaxX(rect) <= 0. || rect.origin.x >= [self _widthOfRows])
        return NSMakeRange(0, 0);

    for (i = 0; i < numberOfRows; i++) {
        top += rowHeightAtIndex(self, i) + _intercellSpacing.height;
        if (first < 0 && firstY < top)
            first = i;
        if (last < 0 && lastY < top)
            last = i;
        if (first >= 0 && last >= 0)
            break;
    }

    if (first < 0)
        return NSMakeRange(0, 0); // returns 0,0 if not found, not NSNotFound
    if (last < 0)
        last = numberOfRows - 1;
    return NSMakeRange(first, MAX(last - first + 1, 0));
}

// The columns that the rect touches, as one range: it starts at the first column that is not hidden and ends
// beyond the rect's right edge, and so may hold hidden columns between its ends.
// QUIRK: a rect that reaches past the last shown column gets a range that runs to the last column, hidden
// columns after the last shown one included; the documentation does not mention hidden columns. Observed on
// macOS 26.1 (arm64) with 5 columns, column 4 hidden and the rect covering the table: the range was 0..4
// (probe 657.1 "hidden=4 ... columnsInRect(full)=0..4"; "hidden=0,4 ... =1..4"; "hidden=all but 2 ... =2..4"),
// while a rect ending inside a shown column stopped at it (probe 657.2 "hidden=4 ... x120+150:1..3").
// Test: tests/appkit-table-hidden-columns.m (test_ranges_over_whole_rects)
- (NSRange) columnsInRect: (NSRect) rect {
    NSInteger numberOfColumns = [self numberOfColumns];
    NSInteger i, first = -1, last = -1;
    CGFloat right = 0.;

    for (i = 0; i < numberOfColumns; i++) {
        NSTableColumn *column = [_tableColumns objectAtIndex: i];

        right += [self _spaceTakenByColumn: column];
        if ([column isHidden])
            continue;
        if (first < 0) {
            if (right <= rect.origin.x)
                continue;
            first = i;
        }
        last = i;
        if (right > rect.origin.x + rect.size.width)
            break;
    }

    if (first < 0)
        return NSMakeRange(0, 0); // returns 0,0 if not found, not NSNotFound
    if (i == numberOfColumns)
        last = numberOfColumns - 1;
    return NSMakeRange(first, last - first + 1);
}

- (NSInteger) rowAtPoint: (NSPoint) point {
    NSInteger numberOfRows;
    NSInteger i;
    CGFloat height;

    // macOS: the row rects span the full row width (_widthOfRows), the half-open way as in y (x of the width
    // itself is on no row)
    if (point.y < 0.0 || point.x < 0.0 || point.x >= [self _widthOfRows])
        return -1;

    numberOfRows = [self numberOfRows];
    height = 0.;
    for (i = 0; i < numberOfRows; i++) {
        height += rowHeightAtIndex(self, i) + _intercellSpacing.height;
        if (point.y < height)
            return i;
    }

    return -1;
}

// A page does not end inside a row. Cells that are not views are no subviews, so NSView cannot see them.
- (void) adjustPageHeightNew: (CGFloat *) adjust
                         top: (CGFloat) top
                      bottom: (CGFloat) bottom
                       limit: (CGFloat) limit
{
    const CGFloat tolerance = 0.01;
    CGFloat edge = *adjust;
    // an edge within the tolerance above a row belongs to that row
    NSInteger row = [self rowAtPoint: NSMakePoint(0, edge + tolerance)];

    // the end of the view is not a page break: a row it cuts gets no page of its own
    if (row >= 0 && edge < NSMaxY([self bounds]) - tolerance) {
        CGFloat start = NSMinY([self rectOfRow: row]);

        if (start < edge - tolerance && start >= limit - tolerance && start > top + tolerance)
            *adjust = MAX(start, limit);
    }

    [super adjustPageHeightNew: adjust top: top bottom: bottom limit: limit];
}

- (NSInteger) columnAtPoint: (NSPoint) point {
    NSInteger column = -1;
    NSRange range;

    range = [self columnsInRect: NSMakeRect(point.x, point.y, 0., 0.)];
    if (range.length != 0)
        column = range.location;

    return column;
}

// The rectangle of the column and row, including the intercell spacing.
- (NSRect) _spacedFrameOfCellAtColumn: (NSInteger) column row: (NSInteger) row {
    NSRect frame;
    NSInteger i;

    if (column < 0 || column >= [self numberOfColumns] || row < 0 ||
        row >= [self numberOfRows])
        return NSZeroRect;

    // QUIRK: NSZeroRect for a hidden column, as in -rectOfColumn: (not x 0 and width 0 with the row's y and
    // height). Observed on macOS 26.1 (arm64): probe 657.R "hidden=2 ... column 2 -> HIDDEN ;
    // frameOfCellAtColumn:row:1={{0,0},{0,0}} ; frameOfCellAtColumn:row:0={{0,0},{0,0}}" while the shown
    // cells of the same table gave "row:1={{16,29},{50,24}}".
    if ([[_tableColumns objectAtIndex: column] isHidden])
        return NSZeroRect;

    frame.origin.x = 0.;
    for (i = 0; i < column; i++)
        frame.origin.x += [self _spaceTakenByColumn: [_tableColumns objectAtIndex: i]];

    frame.origin.y = 0.;
    for (i = 0; i < row; i++)
        frame.origin.y += rowHeightAtIndex(self, i) + _intercellSpacing.height;

    frame.size.width = [self _spaceTakenByColumn: [_tableColumns objectAtIndex: column]];
    frame.size.height = rowHeightAtIndex(self, row) + _intercellSpacing.height;

    return frame;
}

// What the cells draw and edit in: the rectangle of the column and row with the spacing, which is how the
// table view drew cells before frameOfCellAtColumn:row: followed the platform's frame, the cell's alone.
- (NSRect) _drawingFrameOfCellAtColumn: (NSInteger) column row: (NSInteger) row {
    return [self _spacedFrameOfCellAtColumn: column row: row];
}

// The frame of the cell without the intercell spacing: the column's width and the row's height, placed
// half the spacing (rounded down) in from the corner of the rectangle of the column and the row.
// Black-box observation of the frame on macOS 10.14.4 and 26.7.3, for the cells of table and outline views
// alike (with the default style on 10.14.4, which is the plain one on later systems).
// Test: tests/appkit-table-cell-frames.m
- (NSRect) frameOfCellAtColumn: (NSInteger) column row: (NSInteger) row {
    NSRect frame = [self _spacedFrameOfCellAtColumn: column row: row];

    if (NSIsEmptyRect(frame) || NSWidth(frame) <= 0)
        return frame; // also the empty frame of a hidden column
    CGFloat insetX = floor(_intercellSpacing.width / 2), insetY = floor(_intercellSpacing.height / 2);

    frame.origin.x += insetX;
    frame.origin.y += insetY;
    frame.size.width -= _intercellSpacing.width;
    frame.size.height -= _intercellSpacing.height;
    return frame;
}

- (void) setTarget: target {
    storeWeakOwner(&NS_EXTRA(NSTableView, self)->_target, target);
}

- (void) setAction: (SEL) action {
    NS_EXTRA(NSTableView, self)->_action = action;
}

- (void) setDoubleAction: (SEL) action {
    _doubleAction = action;
}

- (void) setDataSource: dataSource {
    storeWeakOwner(&_dataSource, dataSource);
    [self _announceRestoredSortDescriptors];
    if (NS_EXTRA(NSTableView, self)->_awaitingAwakeFromNib)
        NS_EXTRA(NSTableView, self)->_dataSourceCheckPending = YES;
    else
        [self _checkDataSource];
    [self tile]; // documented
}

- (void) setDelegate: delegate {
    id diffable = NS_EXTRA(NSTableView, self)->_diffableDelegate;
    if (diffable != nil && delegate != diffable) {
        [diffable _setForwardedTableDelegate: delegate];
        delegate = diffable;
    }
    struct {
        NSString *name;
        SEL selector;
    } notes[] = {{NSTableViewSelectionDidChangeNotification,
                  @selector(tableViewSelectionDidChange:)},
                 {NSTableViewColumnDidMoveNotification,
                  @selector(tableViewColumnDidMove:)},
                 {NSTableViewColumnDidResizeNotification,
                  @selector(tableViewColumnDidResize:)},
                 {NSTableViewSelectionIsChangingNotification,
                  @selector(tableViewSelectionIsChanging:)},
                 {NSControlTextDidBeginEditingNotification,
                  @selector(controlTextDidBeginEditing:)},
                 {NSControlTextDidChangeNotification,
                  @selector(controlTextDidChange:)},
                 {NSControlTextDidEndEditingNotification,
                  @selector(controlTextDidEndEditing:)},
                 {nil, NULL}};
    NSInteger i;

    if (_delegate != nil)
        for (i = 0; notes[i].name != nil; ++i)
            [[NSNotificationCenter defaultCenter] removeObserver: _delegate
                                                            name: notes[i].name
                                                          object: self];

    storeWeakOwner(&_delegate, delegate);
    LOAD_DELEGATE;

    for (i = 0; notes[i].name != nil; ++i)
        if ([_delegate respondsToSelector: notes[i].selector])
            [[NSNotificationCenter defaultCenter] addObserver: _delegate
                                                     selector: notes[i].selector
                                                         name: notes[i].name
                                                       object: self];
}

- (void) setHeaderView: (NSTableHeaderView *) headerView {
    [headerView retain];
    [_headerView release];
    _headerView = headerView;
    [_headerView setTableView: self];
    [[self enclosingScrollView] tile];
}

- (void) setCornerView: (NSView *) view {
    [view retain];
    [_cornerView release];
    _cornerView = view;
    [[self enclosingScrollView] tile];
}

- (void) setRowHeight: (CGFloat) height {
    NSInteger numberOfRows = [self numberOfRows];
    NSInteger i;

    if (height > 0.)
        _standardRowHeight = height;
    else
        // Cocoa doesn't even NSLog() here, instead the table isn't drawn.
        _standardRowHeight = 0.;

    for (i = 0; i < NS_EXTRA(NSTableView, self)->_rowHeightsCount &&
                NS_EXTRA(NSTableView, self)->_rowHeights != NULL; i++)
        NS_EXTRA(NSTableView, self)->_rowHeights[i] = [self _effectiveRowHeight];
    [self _updateHiddenRowHeights];

    [self tile];
    [self invalidateIntrinsicContentSize];
}

- (void) setIntercellSpacing: (NSSize) size {
    _intercellSpacing = size;
    [self _updateHiddenRowHeights];
    [self setNeedsDisplay: YES];
    [self invalidateIntrinsicContentSize];
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color retain];
    [_backgroundColor release];
    _backgroundColor = color;
    [self setNeedsDisplay: YES];
}

- (void) setGridColor: (NSColor *) color {
    color = [color retain];
    [_gridColor release];
    _gridColor = color;
    [self setNeedsDisplay: YES];
}

- (void) setAutosaveName: (NSString *) name {
    // Documented: nil removes the saved state
    if (name == nil && [NS_EXTRA(NSTableView, self)->_autosaveName length] > 0) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

        [defaults removeObjectForKey: savedColumnsKey(NS_EXTRA(NSTableView, self)->_autosaveName)];
        [defaults removeObjectForKey: savedSortKey(NS_EXTRA(NSTableView, self)->_autosaveName)];
    }
    name = [name copy];
    [NS_EXTRA(NSTableView, self)->_autosaveName release];
    NS_EXTRA(NSTableView, self)->_autosaveName = name;
    [self _readPersistentTableColumns];
}

// deprecated in OS X >= 10.3
// use setGridStyleMask instead
- (void) setDrawsGrid: (BOOL) flag {
    if (flag)
        NS_EXTRA(NSTableView, self)->_gridStyleMask = NSTableViewSolidVerticalGridLineMask |
                         NSTableViewSolidHorizontalGridLineMask;
    else
        NS_EXTRA(NSTableView, self)->_gridStyleMask = NSTableViewGridNone;
    [self setNeedsDisplay: YES];
}

- (void) setAllowsColumnReordering: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_allowsColumnReordering = flag;
}

- (void) setAllowsColumnResizing: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_allowsColumnResizing = flag;
}

- (void) setAutoresizesAllColumnsToFit: (BOOL) flag {
    [self setColumnAutoresizingStyle: flag ? NSTableViewUniformColumnAutoresizingStyle : NSTableViewLastColumnOnlyAutoresizingStyle];
}

- (void) setAllowsMultipleSelection: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_allowsMultipleSelection = flag;
}

- (void) setAllowsEmptySelection: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_allowsEmptySelection = flag;
}

- (void) setAllowsColumnSelection: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_allowsColumnSelection = flag;
}

- (void) setAllowsTypeSelect: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_allowsTypeSelect = flag;
    if (!flag)
        [self _resetTypeSelect];
}

- (void) setAutosaveTableColumns: (BOOL) flag {
    BOOL old = NS_EXTRA(NSTableView, self)->_autosaveTableColumns;

    NS_EXTRA(NSTableView, self)->_autosaveTableColumns = flag;
    if (!old && flag)
        [self _readPersistentTableColumns];
}

// row background and grid attributes for OS X >= 10.3
- (void) setUsesAlternatingRowBackgroundColors: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_alternatingRowBackground = flag;
    [self setNeedsDisplay: YES];
}

- (void) setGridStyleMask: (NSTableViewGridLineStyle) gridStyle {
    NS_EXTRA(NSTableView, self)->_gridStyleMask = gridStyle;
    [self setNeedsDisplay: YES];
}

// The row views of a view-based table follow the emphasis state of the table.
- (void) _syncRowViewsEmphasisWithState: (BOOL) emphasized {
    for (NSTableRowView *rowView in [NS_EXTRA(NSTableView, self)->_rowViews allValues])
        [rowView setEmphasized: emphasized];
}

- (void) _syncRowViewsEmphasis {
    [self _syncRowViewsEmphasisWithState: [self _selectionIsEmphasized]];
}

- (void) setSelectionHighlightStyle: (NSTableViewSelectionHighlightStyle) value
{
    NS_EXTRA(NSTableView, self)->_selectionHighlightStyle = value;
    for (NSTableRowView *rowView in [NS_EXTRA(NSTableView, self)->_rowViews allValues])
        [rowView setSelectionHighlightStyle: value];
    [self setNeedsDisplay: YES];
}

- (void) setFloatsGroupRows: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_floatsGroupRows = flag;
}

- (void) setRowSizeStyle: (NSTableViewRowSizeStyle) style {
    NS_EXTRA(NSTableView, self)->_rowSizeStyle = style;
    if (style != NSTableViewRowSizeStyleCustom)
        NS_EXTRA(NSTableView, self)->_styledRowHeight =
                styledRowHeightForStyle([self effectiveRowSizeStyle], [self style]);
    id sd = NS_EXTRA(NSTableView, self)->_styleData;
    if ([sd isKindOfClass: [NSTableViewStyleData class]])
        [(NSTableViewStyleData *) sd setRowSizeStyle: clampedStyleDataRowSize([self effectiveRowSizeStyle])];
    [self tile];
}

// the appkit dox are pretty vague on these two. should they trigger a redraw or
// reloadData? also.. i wonder if remove should use an isEqual method in
// NSTableColumn, or removeObjectIdenticalTo...
- (void) addTableColumn: (NSTableColumn *) column {
    [_tableColumns addObject: column];
    [column setTableView: self];
    [self _restoreColumnsWithSettingsFor: [NSArray arrayWithObject: column]];
    [self reloadData];
    [_headerView setNeedsDisplay: YES];
}

- (void) removeTableColumn: (NSTableColumn *) column {
    [column setTableView: nil];
    [_tableColumns removeObject: column];
    [self reloadData];
    [_headerView setNeedsDisplay: YES];
}

- (void) moveColumn: (NSInteger) columnIndex toColumn: (NSInteger) newIndex {
    [self _moveColumn: columnIndex toColumn: newIndex notify: YES];
}

- (void) _moveColumn: (NSInteger) columnIndex toColumn: (NSInteger) newIndex notify: (BOOL) notify {
    NSInteger count = [_tableColumns count];

    if (columnIndex < 0 || columnIndex >= count || newIndex < 0 || newIndex >= count)
        [NSException raise: NSRangeException
                    format: @"moveColumn:toColumn: index out of range (valid are 0 to %ld)", (long) count - 1];
    if (columnIndex == newIndex)
        return;

    NSTableColumn *column = [[_tableColumns objectAtIndex: columnIndex] retain];

    [_tableColumns removeObjectAtIndex: columnIndex];
    [_tableColumns insertObject: column atIndex: newIndex];
    [column release];

    // The views of a view-based table sit at their columns' positions
    [self _recycleAllCellViews];
    [self setNeedsDisplay: YES];
    [_headerView setNeedsDisplay: YES];
    [self _writePersistentTableColumns];
    if (notify)
        [self _noteColumnDidMoveFrom: columnIndex to: newIndex];
}

- (void) _noteColumnDidMoveFrom: (NSInteger) oldIndex to: (NSInteger) newIndex {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSTableViewColumnDidMoveNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObjectsAndKeys:
                                                  [NSNumber numberWithInteger: oldIndex], @"NSOldColumn",
                                                  [NSNumber numberWithInteger: newIndex], @"NSNewColumn", nil]];
}

- (NSInteger) editedRow {
    return _editedRow;
}

- (NSInteger) editedColumn {
    return _editedColumn;
}

- (id) dataSourceObjectValueForTableColumn: (NSTableColumn *) tableColumn
                                       row: (NSInteger) row
{
    LOAD_DATA_SOURCE;
    if ([self _delegateMakesCellViews])
        return nil;

    if (_dataSource != nil &&
        [_dataSource respondsToSelector: @selector
                     (tableView:objectValueForTableColumn:row:)] == YES)
        return [_dataSource tableView: self
                objectValueForTableColumn: tableColumn
                                      row: row];

    id binder = [tableColumn _binderForBinding: @"value"];
    id vals = [[binder destination]
            valueForKeyPath: [binder valueForKey: @"keyPath"]];
    if (vals != nil) {
        return [vals objectAtIndex: row];
    }
    // Apple AppKit only logs here, so we do the same.
    NSLog(@"data source %@ does not respond to "
          @"tableView:objectValueForTableColumn:row:",
          _dataSource);
    return nil;
}

- (NSRect) _adjustedFrame: (NSRect) frame forCell: (NSCell *) dataCell {
    frame.origin.x += _intercellSpacing.width - 1.;
    frame.origin.y += _intercellSpacing.height;
    frame.size.width -= _intercellSpacing.width;
    frame.size.height -= _intercellSpacing.height;
    if ([dataCell isKindOfClass: [NSTextFieldCell class]])
        frame.size.height--;
    else {
        frame.origin.x--;
        frame.origin.y--;
    }
    if (frame.origin.x < 0.)
        frame.origin.x = 0.;
    if (frame.origin.y < 0.)
        frame.origin.y = 0.;
    if (frame.size.width < 0.)
        frame.size.width = 0.;
    if (frame.size.height < 0.)
        frame.size.height = 0.;

    return frame;
}

- (void) editColumn: (NSInteger) column
                row: (NSInteger) row
          withEvent: (NSEvent *) event
             select: (BOOL) select
{
    NSCell *editingCell;
    NSTableColumn *editingColumn = [_tableColumns objectAtIndex: column];
    NSInteger numberOfRows = [self numberOfRows];

    // light sanity check; invalid columns caught above in objectAtIndex:
    if (row < 0 || row >= numberOfRows)
        [NSException raise: NSInvalidArgumentException
                    format: @"invalid row in %@", NSStringFromSelector(_cmd)];

    if ([self _delegateMakesCellViews]) {
        [self _editCellViewAtColumn: column row: row];
        return;
    }

    if (![editingColumn isEditable])
        return;

    if ([self delegateShouldEditTableColumn: editingColumn row: row] == NO)
        return;

    if ([self dataSourceCanSetObjectValue] == NO &&
        [[editingColumn _binderForBinding: @"value"
                                   create: NO] allowsEditingForRow: row] == NO)
        [NSException raise: NSInternalInconsistencyException
                    format: @"data source does not respond to "
                            @"tableView:setObjectValue:forTableColumn:row: and "
                            @"binding is read-only"];

    // The controls of a window share the field editor. QUIRK: unlike a text field, a table does not begin to edit if the one that is
    // being edited refuses to end. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
    // Test: tests/appkit-field-editor-owner.m
    if (![[self window] _finishEditing])
        return;
    if (row >= [self numberOfRows] || [_tableColumns indexOfObjectIdenticalTo: editingColumn] != (NSUInteger) column)
        return; // who heard of the end has changed the table

    editingCell = [[self preparedCellAtColumn: column row: row] copy];

    [_editingCell release];
    _editingCell = nil;
    _editedColumn = column;
    _editedRow = row;
    NS_EXTRA(NSTableView, self)->_editingFrame = NS_EXTRA(NSTableView, self)->_editingBorder = [self _drawingFrameOfCellAtColumn: column
                                                           row: row];
    NS_EXTRA(NSTableView, self)->_editingFrame = [self _adjustedFrame: NS_EXTRA(NSTableView, self)->_editingFrame forCell: editingCell];
    NS_EXTRA(NSTableView, self)->_editingBorder.origin.x--;
    NS_EXTRA(NSTableView, self)->_editingBorder.origin.y--;
    NS_EXTRA(NSTableView, self)->_editingBorder.size.width++;
    NS_EXTRA(NSTableView, self)->_editingBorder.size.height++;
    if ([editingCell isKindOfClass: [NSTextFieldCell class]]) {
        _editingCell = editingCell;
        NS_EXTRA(NSTableView, self)->_editedTextChanged = NO;

        [_editingCell setDrawsBackground: YES];
        [_editingCell setBackgroundColor: _backgroundColor];

        NSText *editor = [[self window] fieldEditor: YES forObject: self];
        NS_EXTRA(NSControl, self)->_currentEditor =
                [[_editingCell setUpFieldEditorAttributes: editor] retain];
        [NS_EXTRA(NSControl, self)->_currentEditor setDelegate: self];

        if (select == YES)
            [_editingCell selectWithFrame: NS_EXTRA(NSTableView, self)->_editingFrame
                                   inView: self
                                   editor: NS_EXTRA(NSControl, self)->_currentEditor
                                 delegate: self
                                    start: 0
                                   length: [[_editingCell stringValue] length]];
        else
            [_editingCell editWithFrame: NS_EXTRA(NSTableView, self)->_editingFrame
                                 inView: self
                                 editor: NS_EXTRA(NSControl, self)->_currentEditor
                               delegate: self
                                  event: event];

        [self setNeedsDisplay: YES];
    } else
        [editingCell release];
}

static NSTextField *editableFieldIn(NSView *view) {
    if ([view isHidden])
        return nil;
    if ([view isKindOfClass: [NSTextField class]] && [(NSTextField *) view isEditable] && [(NSTextField *) view isEnabled])
        return (NSTextField *) view;
    for (NSView *subview in [view subviews]) {
        NSTextField *field = editableFieldIn(subview);
        if (field != nil)
            return field;
    }
    return nil;
}

// In a view-based table the first text field of the cell view that can be edited is, and the table's editedRow and editedColumn stay -1.
// QUIRK: the textField of an NSTableCellView does not come first, and all of the text is selected without select too. Evidence:
// black-box observation on macOS 10.14.4 and 26.7.3 (tier 2). Test: tests/appkit-field-editor-owner.m
- (void) _editCellViewAtColumn: (NSInteger) column row: (NSInteger) row {
    NSTextField *field = editableFieldIn([self viewAtColumn: column row: row makeIfNecessary: YES]);

    if (field != nil)
        [[self window] makeFirstResponder: field];
}

- (NSInteger) clickedRow {
    return NS_EXTRA(NSTableView, self)->_clickedRow;
}

- (NSInteger) clickedColumn {
    return NS_EXTRA(NSTableView, self)->_clickedColumn;
}

- (NSArray *) sortDescriptors {
    if (!NS_EXTRA(NSTableView, self)->_sortDescriptors)
        NS_EXTRA(NSTableView, self)->_sortDescriptors = [NSArray new];
    return [[NS_EXTRA(NSTableView, self)->_sortDescriptors retain] autorelease];
}

- (void) setSortDescriptors: (NSArray *) value {
    LOAD_DATA_SOURCE;
    if (NS_EXTRA(NSTableView, self)->_sortDescriptors != value) {
        NSArray *old = [NS_EXTRA(NSTableView, self)->_sortDescriptors autorelease];
        NS_EXTRA(NSTableView, self)->_sortDescriptors = [value copy];
        // The data source hears of every change, whether the user clicked a
        // column header or the sort descriptors were set programmatically.
        if ([_dataSource respondsToSelector: @selector(tableView:sortDescriptorsDidChange:)])
            [_dataSource tableView: self sortDescriptorsDidChange: old != nil ? old : [NSArray array]];
    }
}

- (NSIndexSet *) selectedRowIndexes {
    return NS_EXTRA(NSTableView, self)->_selectedRowIndexes;
}

// Use this so that KVO/Bindings notifications work automatically
- (void) _setSelectedRowIndexes: (NSIndexSet *) value {
    [self _setSelectedRowIndexes: value announce: YES];
}

// announce NO is for rows that only moved (an outline view expanding or collapsing items above the selected ones): the
// same items stay selected, so there is no selection change to post.
- (void) _setSelectedRowIndexes: (NSIndexSet *) value announce: (BOOL) announce {
    value = [value copy];
    [NS_EXTRA(NSTableView, self)->_selectedRowIndexes release];
    NS_EXTRA(NSTableView, self)->_selectedRowIndexes = value;

    if ([NS_EXTRA(NSTableView, self)->_selectedRowIndexes count] == 0 &&
        !NS_EXTRA(NSTableView, self)->_allowsEmptySelection &&
        [self numberOfRows] > 0) {
        [NS_EXTRA(NSTableView, self)->_selectedRowIndexes release];
        NS_EXTRA(NSTableView, self)->_selectedRowIndexes = [[NSIndexSet alloc] initWithIndex: 0];
    }

    // From here on this row stays the last one, even if the one before is selected again.
    [self _setLastSelectedRow: [self selectedRow]];

    if ([NS_EXTRA(NSTableView, self)->_selectedRowIndexes count] > 0 && [NS_EXTRA(NSTableView, self)->_selectedColumns count] > 0) {
        // selecting a row deselects the previously selected column
        [NS_EXTRA(NSTableView, self)->_selectedColumns removeAllObjects];
        [self setNeedsDisplay: YES];
        [_headerView setNeedsDisplay: YES];
    }

    for (NSNumber *key in NS_EXTRA(NSTableView, self)->_rowViews)
        [[NS_EXTRA(NSTableView, self)->_rowViews objectForKey: key]
                setSelected: [NS_EXTRA(NSTableView, self)->_selectedRowIndexes containsIndex: [key integerValue]]];

    if (announce)
        [self noteSelectionDidChange];
    else
        [self setNeedsDisplay: YES];
}

// That's the setter for _selectedRowIndexes.
- (void) selectRowIndexes: (NSIndexSet *) indexes
        byExtendingSelection: (BOOL) extend
{
    unsigned index;
    NSIndexSet *newIndexes;
    NSInteger i, last,
    try
        ;
    BOOL changed = NO;

    // Mac OS X doesn't raise an exception if one of the indices
    // is out of range. Instead, the selection is left untouched.
    if ([indexes firstIndex] != NSNotFound &&
        ([indexes firstIndex] < 0 ||
         [indexes lastIndex] >= [self numberOfRows]))
        return;

    if (extend && [indexes count] > 0)
        [self _setLastSelectedRow: [indexes lastIndex]];

    // Selecting a row deselects all columns.
    if ([NS_EXTRA(NSTableView, self)->_selectedColumns count]) {
        [NS_EXTRA(NSTableView, self)->_selectedColumns removeAllObjects];
        [self setNeedsDisplay: YES];
        [_headerView setNeedsDisplay: YES];
        changed = YES;
    }

    if (extend) {
        NSMutableIndexSet *mutableIndexes = [[NSMutableIndexSet alloc]
                initWithIndexSet: NS_EXTRA(NSTableView, self)->_selectedRowIndexes];
        [mutableIndexes addIndexes: indexes];
        newIndexes = [[[NSIndexSet alloc] initWithIndexSet: mutableIndexes]
                autorelease];
        [mutableIndexes release];
    } else
        newIndexes = indexes;

    // Find the changed rows and mark them for redraw.
    i = [NS_EXTRA(NSTableView, self)->_selectedRowIndexes firstIndex];
    if (i == NSNotFound)
        i = [newIndexes firstIndex];
    else {
        try
            = [newIndexes firstIndex];
        if (try != NSNotFound && try < i)
            i =
            try
                ;
    }
    last = [NS_EXTRA(NSTableView, self)->_selectedRowIndexes lastIndex];
    if (last == NSNotFound)
        last = [newIndexes lastIndex];
    else {
        try
            = [newIndexes lastIndex];
        if (try != NSNotFound && try > last)
            last =
            try
                ;
    }
    if (i != NSNotFound) // If i is valid, last is valid as well.
        for (; i <= last; i++)
            if ([NS_EXTRA(NSTableView, self)->_selectedRowIndexes containsIndex: i] !=
                [newIndexes containsIndex: i]) {
                if (_editedRow == i && _editingCell != nil)
                    [self _endEditingOfCell];

                // Once for all rows: a new selection of a long table would take seconds.
                if (!changed)
                    [self setNeedsDisplay: YES];
                changed = YES;
            }

    if (changed)
        [self _setSelectedRowIndexes: newIndexes];
}

// The documentation (https://developer.apple.com/documentation/appkit/nstableview/selectedrow) calls it the last selected row.
// QUIRK: that is the row clicked or added last. It stays while it is selected, also if the program selects other rows with it;
// after a new selection it is the selected row with the highest index. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-table-selected-row.m
- (NSInteger) selectedRow {
    NSIndexSet *selected = NS_EXTRA(NSTableView, self)->_selectedRowIndexes;

    if ([selected count] == 0)
        return -1;
    return [selected containsIndex: NS_EXTRA(NSTableView, self)->_lastSelectedRow] ? NS_EXTRA(NSTableView, self)->_lastSelectedRow : [selected lastIndex];
}

- (void) _setLastSelectedRow: (NSInteger) row {
    NS_EXTRA(NSTableView, self)->_lastSelectedRow = row;
}

- (NSInteger) selectedColumn {
    if ([NS_EXTRA(NSTableView, self)->_selectedColumns count] == 0)
        return -1;

    return [_tableColumns indexOfObject: [NS_EXTRA(NSTableView, self)->_selectedColumns objectAtIndex: 0]];
}

- (NSInteger) numberOfSelectedRows {
    return [NS_EXTRA(NSTableView, self)->_selectedRowIndexes count];
}

- (NSInteger) numberOfSelectedColumns {
    return [NS_EXTRA(NSTableView, self)->_selectedColumns count];
}

- (BOOL) isRowSelected: (NSInteger) row {
    return [NS_EXTRA(NSTableView, self)->_selectedRowIndexes containsIndex: row];
}

- (BOOL) isColumnSelected: (NSInteger) col {
    if (col < 0 || col >= (NSInteger) [_tableColumns count])
        return NO;
    return [NS_EXTRA(NSTableView, self)->_selectedColumns
            containsObject: [_tableColumns objectAtIndex: col]];
}

- (NSEnumerator *) selectedColumnEnumerator {
    return [NS_EXTRA(NSTableView, self)->_selectedColumns objectEnumerator];
}

- (NSIndexSet *) selectedColumnIndexes {
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    NSInteger i, count = [NS_EXTRA(NSTableView, self)->_selectedColumns count];

    for (i = 0; i < count; i++) {
        NSInteger index = [_tableColumns
                indexOfObjectIdenticalTo: [NS_EXTRA(NSTableView, self)->_selectedColumns objectAtIndex: i]];
        [result addIndex: index];
    }

    return result;
}

// Deprecated in Mac OS X 10.3.
- (NSEnumerator *) selectedRowEnumerator {
    NSMutableArray *rows = [NSMutableArray array];
    NSIndexSet *selected = NS_EXTRA(NSTableView, self)->_selectedRowIndexes;
    NSUInteger idx = selected != nil ? [selected firstIndex] : NSNotFound;

    while (idx != NSNotFound) {
        [rows addObject: [NSNumber numberWithInteger: (NSInteger) idx]];
        idx = [selected indexGreaterThanIndex: idx];
    }

    return [rows objectEnumerator];
}

// Deprecated in Mac OS X 10.3.
- (void) selectRow: (NSInteger) row byExtendingSelection: (BOOL) extend {

    if (extend && [[self selectedRowIndexes] count] > 0) {
        NSUInteger startRow = [[self selectedRowIndexes] firstIndex], endRow = row;
        if (startRow > endRow) {
            endRow = startRow;
            startRow = row;
        }
        [self selectRowIndexes: [NSIndexSet
                                        indexSetWithIndexesInRange:
                                                NSMakeRange(startRow,
                                                            endRow - startRow +
                                                                    1)]
                byExtendingSelection: NO];
    } else
        [self selectRowIndexes: [NSIndexSet indexSetWithIndex: row]
                byExtendingSelection: NO];
}

- (void) selectColumn: (NSInteger) column byExtendingSelection: (BOOL) extend {
    [self selectColumnIndexes: [NSIndexSet indexSetWithIndex: column]
         byExtendingSelection: extend];
}

- (void) selectColumnIndexes: (NSIndexSet *) indexes
        byExtendingSelection: (BOOL) extend
{
    // Like selectRowIndexes:, out-of-range indexes leave the selection untouched.
    if ([indexes count] > 0 && [indexes lastIndex] >= [_tableColumns count])
        return;

    // Selecting a column deselects all rows. Not through selectRowIndexes:, which
    // also clears the columns and, without allowsEmptySelection, re-selects row 0.
    if ([NS_EXTRA(NSTableView, self)->_selectedRowIndexes count] > 0) {
        [self willChangeValueForKey: @"selectedRowIndexes"];
        [NS_EXTRA(NSTableView, self)->_selectedRowIndexes release];
        NS_EXTRA(NSTableView, self)->_selectedRowIndexes = [[NSIndexSet alloc] init];
        NS_EXTRA(NSTableView, self)->_lastSelectedRow = -1;
        for (NSTableRowView *rowView in [NS_EXTRA(NSTableView, self)->_rowViews allValues])
            [rowView setSelected: NO];
        [self didChangeValueForKey: @"selectedRowIndexes"];
    }

    if (extend == NO)
        [NS_EXTRA(NSTableView, self)->_selectedColumns removeAllObjects];

    for (NSUInteger i = [indexes firstIndex]; i != NSNotFound;
         i = [indexes indexGreaterThanIndex: i]) {
        NSTableColumn *tableColumn = [_tableColumns objectAtIndex: i];

        if (![NS_EXTRA(NSTableView, self)->_selectedColumns containsObject: tableColumn] &&
            [self delegateShouldSelectTableColumn: tableColumn])
            [NS_EXTRA(NSTableView, self)->_selectedColumns addObject: tableColumn];
    }

    [self noteSelectionDidChange];
    [self setNeedsDisplay: YES];
    [_headerView setNeedsDisplay: YES];
}

// Hidden columns are left out of the set: https://developer.apple.com/documentation/appkit/nstableview/columnindexes(in:)
// says columns that are hidden are not included, unlike the range columnsInRect: gives.
- (NSIndexSet *) columnIndexesInRect: (NSRect) rect {
    NSRange range = [self columnsInRect: rect];
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    NSUInteger i;

    for (i = range.location; i < NSMaxRange(range); i++)
        if (![[_tableColumns objectAtIndex: i] isHidden])
            [result addIndex: i];
    return result;
}

- (void) deselectRow: (NSInteger) row {
    NSIndexSet *selectedRowIndexes = [self selectedRowIndexes];

    if ([selectedRowIndexes containsIndex: row]) {
        NSMutableIndexSet *newSelection =
                [[selectedRowIndexes mutableCopy] autorelease];

        [newSelection removeIndex: row];
        // QUIRK: the nearest selected row before it is the last selected one then, or else the nearest after it. Evidence and
        // test: see -selectedRow.
        if (row == [self selectedRow] && [newSelection count] > 0) {
            NSUInteger nearest = [newSelection indexLessThanIndex: row];
            [self _setLastSelectedRow: nearest != NSNotFound ? nearest : [newSelection firstIndex]];
        }
        [self selectRowIndexes: newSelection byExtendingSelection: NO];
    }
}

- (void) deselectColumn: (NSInteger) column {
    if ([NS_EXTRA(NSTableView, self)->_selectedColumns
                containsObject: [_tableColumns objectAtIndex: column]]) {
        [NS_EXTRA(NSTableView, self)->_selectedColumns removeObject: [_tableColumns objectAtIndex: column]];
        [self setNeedsDisplayInRect: [self rectOfColumn: column]];
        [_headerView setNeedsDisplay: YES];
    }
}

// As a user action it changes nothing where multiple selection is not allowed,
// and it asks the delegate.
- (void) selectAll: sender {
    if (![self allowsMultipleSelection] || [self numberOfRows] == 0 || ![self delegateSelectionShouldChange])
        return;
    [self _userSelectRowIndexes: [NSIndexSet
                                         indexSetWithIndexesInRange:
                                                 NSMakeRange(0, [self numberOfRows])]
           byExtendingSelection: NO
                lastRow: [self numberOfRows] - 1];

    // QUIRK: it counts as an extension to the last row. Evidence and test: see -selectedRow.
    // GUESS: not if the delegate refused that row.
    if (![self isRowSelected: [self numberOfRows] - 1])
        return;
    NSInteger anchor = NS_EXTRA(NSTableView, self)->_shiftAnchor;

    NS_EXTRA(NSTableView, self)->_keyAnchor = [self isRowSelected: anchor] ? anchor : [self selectedRow];
    NS_EXTRA(NSTableView, self)->_keyEnd = NS_EXTRA(NSTableView, self)->_shiftEnd = [self numberOfRows] - 1;
}

- (void) deselectAll: sender {
    [self selectRowIndexes: [NSIndexSet indexSet] byExtendingSelection: NO];
    [NS_EXTRA(NSTableView, self)->_selectedColumns removeAllObjects];
}

- (void) scrollRowToVisible: (NSInteger) index {
    [self scrollRectToVisible: [self rectOfRow: index]];
}

- (void) scrollColumnToVisible: (NSInteger) index {
    [self scrollRectToVisible: [self rectOfColumn: index]];
}

// QUIRK: the table answers these, its scroll view does not. They go to the top or bottom of the document, content insets
// included, and keep the horizontal position and the selection: Tier 2 (black-box), macOS 26,
// tests/appkit-table-scroll-document.m
- (void) _darlingScrollToDocumentY: (CGFloat) y {
    NSClipView *clipView = [[self enclosingScrollView] contentView];

    // The clip view constrains a point beyond the document to its first or last position.
    [clipView scrollToPoint: NSMakePoint([clipView bounds].origin.x, y)];
}

- (void) scrollToBeginningOfDocument: (id) sender {
    [self _darlingScrollToDocumentY: -CGFLOAT_MAX];
}

- (void) scrollToEndOfDocument: (id) sender {
    [self _darlingScrollToDocumentY: CGFLOAT_MAX];
}

// This also resizes the row heights cache size as appropriate.
- (void) noteHeightOfRowsWithIndexesChanged: (NSIndexSet *) indexSet {
    NSInteger numberOfRows = [self numberOfRows];
    NSUInteger first = indexSet != nil ? [indexSet firstIndex] : NSNotFound;
    NSUInteger row;

    // Indexes outside the table are ignored: neither macOS 10.14 nor 26 raises for them.
    if (numberOfRows <= 0) {
        free(NS_EXTRA(NSTableView, self)->_rowHeights);
        NS_EXTRA(NSTableView, self)->_rowHeights = NULL;
        NS_EXTRA(NSTableView, self)->_rowHeightsCount = 0;
        [self invalidateIntrinsicContentSize];
        return;
    }

    if ((size_t) numberOfRows > SIZE_MAX / sizeof(CGFloat))
        [NSException raise: NSMallocException
                    format: @"Row heights allocation overflow for %ld rows.",
                            (long) numberOfRows];

    CGFloat *resized = realloc(NS_EXTRA(NSTableView, self)->_rowHeights,
                               (size_t) numberOfRows * sizeof(CGFloat));
    if (resized == NULL)
        [NSException raise: NSMallocException
                    format: @"Failed to allocate row heights for %ld rows.",
                            (long) numberOfRows];
    NS_EXTRA(NSTableView, self)->_rowHeights = resized;
    // The cache holds one height for every row; rows it did not hold before start at the standard height (the cache
    // count was never raised, so rowHeightAtIndex() ignored the heights the delegate gave).
    for (NSInteger i = NS_EXTRA(NSTableView, self)->_rowHeightsCount; i < numberOfRows; i++)
        NS_EXTRA(NSTableView, self)->_rowHeights[i] = [self _effectiveRowHeight];
    NS_EXTRA(NSTableView, self)->_rowHeightsCount = numberOfRows;

    row = first;
    if ([self _delegateSuppliesRowHeights]) {
        while (row != NSNotFound) {
            if (row < (NSUInteger) numberOfRows) {
                CGFloat h = [self _delegateHeightOfRow: (NSInteger) row];
                if (!isfinite(h) || h <= 0.)
                    h = [self _effectiveRowHeight];

                if (row < (NSUInteger) NS_EXTRA(NSTableView, self)->_rowHeightsCount &&
                    NS_EXTRA(NSTableView, self)->_rowHeights != NULL)
                    NS_EXTRA(NSTableView, self)->_rowHeights[row] = h;
            }
            row = [indexSet indexGreaterThanIndex: row];
        }
    } else {
        while (row != NSNotFound) {
            if (row < (NSUInteger) numberOfRows &&
                row < (NSUInteger) NS_EXTRA(NSTableView, self)->_rowHeightsCount &&
                NS_EXTRA(NSTableView, self)->_rowHeights != NULL)
                NS_EXTRA(NSTableView, self)->_rowHeights[row] = [self _effectiveRowHeight];
            row = [indexSet indexGreaterThanIndex: row];
        }
    }

    [self _updateHiddenRowHeights];

    numberOfRows = [self numberOfRows];
    if (numberOfRows > 0 && [_tableColumns count] > 0) {
        CGFloat newHeight = NSMaxY([self rectOfRow: numberOfRows - 1]);

        if ([[self superview] isKindOfClass: [NSClipView class]])
            newHeight = MAX(newHeight, [[self superview] bounds].size.height);
        if (newHeight != [self frame].size.height)
            [self setFrameSize: NSMakeSize([self frame].size.width, newHeight)];
    }

    for (NSNumber *key in [NS_EXTRA(NSTableView, self)->_rowViews allKeys]) {
        NSInteger r = [key integerValue];

        if (r >= 0 && r < numberOfRows) {
            NSTableRowView *rv = [NS_EXTRA(NSTableView, self)->_rowViews objectForKey: key];
            NSRect rFrame = [self rectOfRow: r];

            if (rv != nil && !NSEqualRects([rv frame], rFrame))
                [rv setFrame: rFrame];
        }
    }
    for (NSNumber *key in [NS_EXTRA(NSTableView, self)->_cellViews allKeys]) {
        unsigned long long raw = [key unsignedLongLongValue];
        NSInteger r = (NSInteger) (raw >> 24);
        NSInteger col = (NSInteger) (raw & 0xFFFFFF);

        if (r >= 0 && r < numberOfRows &&
            (col == 0xFFFFFF || (col >= 0 && col < (NSInteger) [_tableColumns count])))
            [self _cellViewAtColumn: (col == 0xFFFFFF ? 0 : col) row: r make: NO];
    }
    [self setNeedsDisplay: YES];
    [self invalidateIntrinsicContentSize];
}

- (NSDictionary *) registeredNibsByIdentifier {
    return [[NS_EXTRA(NSTableView, self)->_registeredNibs copy] autorelease] ?: [NSDictionary dictionary];
}

- (NSInteger) focusedColumn {
    return NS_EXTRA(NSTableView, self)->_focusedColumnPlusOne - 1;
}

- (void) setFocusedColumn: (NSInteger) column {
    if (column < -1 || column >= [self numberOfColumns])
        column = -1;
    NS_EXTRA(NSTableView, self)->_focusedColumnPlusOne = column + 1;
    [self setNeedsDisplay: YES];
}

- (BOOL) shouldFocusCell: (NSCell *) cell atColumn: (NSInteger) column row: (NSInteger) row {
    return cell != nil && [cell isEnabled] && column >= 0 && column < [self numberOfColumns] &&
        row >= 0 && row < [self numberOfRows] && ![[_tableColumns objectAtIndex: column] isHidden];
}

// The effect of a click of the user on the cell. Observed on macOS 10.14.4 and 26.7.3: it leaves the selection and the focused column
// alone, and a cell that is no button has nothing to do. The program gets the new value of a button after the action.
// Test: tests/appkit-list-collection-apis.m
- (void) performClickOnCellAtColumn: (NSInteger) column row: (NSInteger) row {
    if (column < 0 || column >= [self numberOfColumns] || row < 0 || row >= [self numberOfRows])
        return;
    if ([self _delegateMakesCellViews]) {
        NSView *view = [self viewAtColumn: column row: row makeIfNecessary: YES];
        if ([view isKindOfClass: [NSButton class]])
            [(NSButton *) view performClick: self];
        return;
    }
    NSTableColumn *tableColumn = [_tableColumns objectAtIndex: column];
    NSCell *cell = [self _dataCellForTableColumn: tableColumn row: row fromDelegate: NULL];
    if (![cell isKindOfClass: [NSButtonCell class]] || ![cell isEnabled])
        return;
    NS_EXTRA(NSTableView, self)->_clickedColumn = column;
    NS_EXTRA(NSTableView, self)->_clickedRow = row;
    cell = [[cell retain] autorelease]; // the action may replace it
    [cell setNextState];
    NSNumber *value = [NSNumber numberWithInteger: [cell state]];
    [self sendAction: [cell action] to: [cell target]];
    if (row < [self numberOfRows] && [_tableColumns containsObject: tableColumn])
        [self dataSourceSetObjectValue: value forTableColumn: tableColumn row: row];
    forgetClickedCell(self);
    [self setNeedsDisplay: YES];
}

- (BOOL) textShouldBeginEditing: (NSText *) text {
    id delegate = [self delegate];
    return ![delegate respondsToSelector: @selector(control:textShouldBeginEditing:)] ||
        [delegate control: self textShouldBeginEditing: text];
}

- (BOOL) textShouldEndEditing: (NSText *) text {
    return [self _delegateAcceptsValue: [_editingCell hasValidObjectValue] ? [_editingCell objectValue] : nil andEndOfEditing: text];
}

- (NSCell *) _cellOfFieldEditor {
    return _editingCell != nil ? _editingCell : [super _cellOfFieldEditor];
}

- (void) _storeTextOfFieldEditor: (NSString *) text {
    NS_EXTRA(NSTableView, self)->_editedTextChanged = YES;
    [super _storeTextOfFieldEditor: text];
}

- (NSIndexSet *) hiddenRowIndexes {
    return [[NS_EXTRA(NSTableView, self)->_hiddenRows copy] autorelease] ?: [NSIndexSet indexSet];
}

- (void) _updateHiddenRowHeights {
    NSIndexSet *hidden = NS_EXTRA(NSTableView, self)->_hiddenRows;
    CGFloat *heights = NS_EXTRA(NSTableView, self)->_rowHeights;
    if (hidden == nil || heights == NULL)
        return;
    NSUInteger count = NS_EXTRA(NSTableView, self)->_rowHeightsCount;
    for (NSUInteger row = [hidden firstIndex]; row != NSNotFound && row < count; row = [hidden indexGreaterThanIndex: row])
        heights[row] = -_intercellSpacing.height;
}

// QUIRK: the name of the exception is not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/appkit-table-hidden-rows.m
- (void) _raiseForRowOutsideTable: (NSUInteger) row {
    [NSException raise: @"NSTableViewException"
                format: @"row %lu is outside the table, which has %ld rows", (unsigned long) row, (long) [self numberOfRows]];
}

- (void) hideRowsAtIndexes: (NSIndexSet *) indexes withAnimation: (NSTableViewAnimationOptions) animation {
    if ([indexes count] == 0)
        return;
    if ([indexes lastIndex] >= (NSUInteger) [self numberOfRows])
        [self _raiseForRowOutsideTable: [indexes lastIndex]];
    if (NS_EXTRA(NSTableView, self)->_hiddenRows == nil)
        NS_EXTRA(NSTableView, self)->_hiddenRows = [NSMutableIndexSet new];
    [NS_EXTRA(NSTableView, self)->_hiddenRows addIndexes: indexes];
    NSMutableDictionary *cells = NS_EXTRA(NSTableView, self)->_cellViews;
    for (NSNumber *key in [cells allKeys]) {
        NSInteger row = (NSInteger) ([key unsignedLongLongValue] >> 24);
        if ([indexes containsIndex: row]) {
            [self _recycleView: [cells objectForKey: key]];
            [cells removeObjectForKey: key];
        }
    }
    NSMutableDictionary *views = NS_EXTRA(NSTableView, self)->_rowViews;
    for (NSNumber *key in [views allKeys])
        if ([indexes containsIndex: [key integerValue]]) {
            NSTableRowView *view = [[[views objectForKey: key] retain] autorelease];
            [views removeObjectForKey: key];
            [view removeFromSuperview];
            [self didRemoveRowView: view forRow: -1]; // the row is not shown any more
        }
    // The row height cache packs the remaining rows together. There is no hide animation.
    [self noteHeightOfRowsWithIndexesChanged: indexes];
}

- (void) unhideRowsAtIndexes: (NSIndexSet *) indexes withAnimation: (NSTableViewAnimationOptions) animation {
    if ([indexes count] == 0)
        return;
    if ([indexes lastIndex] >= (NSUInteger) [self numberOfRows])
        [self _raiseForRowOutsideTable: [indexes lastIndex]];
    [NS_EXTRA(NSTableView, self)->_hiddenRows removeIndexes: indexes];
    [self noteHeightOfRowsWithIndexesChanged: indexes];
}

- (void) _installDiffableDataSource: (id) source {
    id old = [self delegate];
    NS_EXTRA(NSTableView, self)->_diffableDelegate = source;
    [source _setForwardedTableDelegate: old];
    [self setDelegate: source];
    [self setDataSource: source];
}

- (void) _uninstallDiffableDataSource: (id) source {
    if (NS_EXTRA(NSTableView, self)->_diffableDelegate == source) {
        id forwarded = [source _forwardedTableDelegate];
        NS_EXTRA(NSTableView, self)->_diffableDelegate = nil;
        [self setDelegate: forwarded];
    }
    if ([self dataSource] == nil || [self dataSource] == source) // the weak reference may be gone already
        [self setDataSource: nil];
}

// mapping has the new row of each row that stays. The views of those rows and the selection move along; the other rows
// give up theirs.
- (void) _applyDiffableRowMapping: (NSDictionary *) mapping reloadedRows: (NSIndexSet *) reloaded {
    // Giving up a view runs code of the program, so the dictionaries have their new contents before that.
    NSMutableDictionary *cells = NS_EXTRA(NSTableView, self)->_cellViews;
    NSMutableDictionary *keptCells = [NSMutableDictionary dictionary];
    NSMutableArray *droppedCells = [NSMutableArray array];
    for (NSNumber *key in cells) {
        unsigned long long packed = [key unsignedLongLongValue];
        NSNumber *after = [mapping objectForKey: [NSNumber numberWithUnsignedLongLong: packed >> 24]];
        NSView *view = [cells objectForKey: key];
        if (after != nil && ![reloaded containsIndex: [after unsignedIntegerValue]]) {
            unsigned long long moved = ([after unsignedLongLongValue] << 24) | (packed & 0xFFFFFF);
            [keptCells setObject: view forKey: [NSNumber numberWithUnsignedLongLong: moved]];
        } else {
            [droppedCells addObject: view];
        }
    }
    [cells setDictionary: keptCells];

    NSMutableDictionary *rows = NS_EXTRA(NSTableView, self)->_rowViews;
    NSMutableDictionary *keptRows = [NSMutableDictionary dictionary];
    NSMutableDictionary *droppedRows = [NSMutableDictionary dictionary];
    for (NSNumber *key in rows) {
        NSNumber *after = [mapping objectForKey: key];
        NSTableRowView *row = [rows objectForKey: key];
        if (after != nil && ![reloaded containsIndex: [after unsignedIntegerValue]])
            [keptRows setObject: row forKey: after];
        else
            [droppedRows setObject: row forKey: key];
    }
    [rows setDictionary: keptRows];

    NSMutableIndexSet *hidden = NS_EXTRA(NSTableView, self)->_hiddenRows;
    if ([hidden count] != 0) {
        NSIndexSet *moved = [self _rows: hidden movedWithMapping: mapping];
        [hidden removeAllIndexes];
        [hidden addIndexes: moved];
    }

    // Rows that were selected and stay are still selected. Observed on macOS 10.14.4 and 26.7.3: the delegate hears of it once when
    // their row numbers are others afterwards. Test: tests/appkit-diffable-data-source.m
    NSIndexSet *before = [self selectedRowIndexes];
    NSIndexSet *selection = [self _rows: before movedWithMapping: mapping];
    BOOL changed = ![selection isEqualToIndexSet: before];
    NSInteger last = NS_EXTRA(NSTableView, self)->_lastSelectedRow;
    NSNumber *lastAfter = last >= 0 ? [mapping objectForKey: [NSNumber numberWithInteger: last]] : nil;

    NS_EXTRA(NSTableView, self)->_numberOfRows = -1;
    if ([before count] != 0) {
        [self _setSelectedRowIndexes: selection announce: NO];
        if (lastAfter != nil && [self isRowSelected: [lastAfter integerValue]])
            [self _setLastSelectedRow: [lastAfter integerValue]];
    }

    for (NSView *view in droppedCells)
        [self _recycleView: view];
    for (NSNumber *key in droppedRows) {
        NSTableRowView *row = [droppedRows objectForKey: key];
        [row removeFromSuperview];
        [self didRemoveRowView: row forRow: [key integerValue]];
    }
    [self noteNumberOfRowsChanged];
    if (changed)
        [self noteSelectionDidChange];
    [self setNeedsDisplay: YES];
}

- (NSIndexSet *) _rows: (NSIndexSet *) rows movedWithMapping: (NSDictionary *) mapping {
    NSMutableIndexSet *moved = [NSMutableIndexSet indexSet];
    for (NSUInteger row = [rows firstIndex]; row != NSNotFound; row = [rows indexGreaterThanIndex: row]) {
        NSNumber *after = [mapping objectForKey: [NSNumber numberWithUnsignedInteger: row]];
        if (after != nil)
            [moved addIndex: [after unsignedIntegerValue]];
    }
    return moved;
}

- (void) beginUpdates {
    NS_EXTRA(NSTableView, self)->_updatesNestingCount++;
}

- (void) endUpdates {
    if (NS_EXTRA(NSTableView, self)->_updatesNestingCount > 0) {
        NS_EXTRA(NSTableView, self)->_updatesNestingCount--;
        if (NS_EXTRA(NSTableView, self)->_updatesNestingCount == 0) {
            [self noteNumberOfRowsChanged];
            [self setNeedsDisplay: YES];
        }
    }
}

// Hidden rows stay hidden when the rows before them come and go.
- (void) insertRowsAtIndexes: (NSIndexSet *) indexes withAnimation: (NSTableViewAnimationOptions) animationOptions {
    NSMutableIndexSet *hidden = NS_EXTRA(NSTableView, self)->_hiddenRows;
    if ([hidden count] != 0)
        for (NSUInteger row = [indexes firstIndex]; row != NSNotFound; row = [indexes indexGreaterThanIndex: row])
            [hidden shiftIndexesStartingAtIndex: row by: 1];
    [self noteNumberOfRowsChanged];
    [self setNeedsDisplay: YES];
}

- (void) removeRowsAtIndexes: (NSIndexSet *) indexes withAnimation: (NSTableViewAnimationOptions) animationOptions {
    NSMutableIndexSet *hidden = NS_EXTRA(NSTableView, self)->_hiddenRows;
    if ([hidden count] != 0)
        for (NSUInteger row = [indexes lastIndex]; row != NSNotFound; row = [indexes indexLessThanIndex: row]) {
            [hidden removeIndex: row];
            [hidden shiftIndexesStartingAtIndex: row + 1 by: -1];
        }
    [self noteNumberOfRowsChanged];
    [self setNeedsDisplay: YES];
}

- (void) moveRowAtIndex: (NSInteger) oldIndex toIndex: (NSInteger) newIndex {
    NSMutableIndexSet *hidden = NS_EXTRA(NSTableView, self)->_hiddenRows;
    if ([hidden count] != 0 && oldIndex >= 0 && newIndex >= 0) {
        BOOL moves = [hidden containsIndex: oldIndex];
        [hidden removeIndex: oldIndex];
        [hidden shiftIndexesStartingAtIndex: oldIndex + 1 by: -1];
        [hidden shiftIndexesStartingAtIndex: newIndex by: 1];
        if (moves)
            [hidden addIndex: newIndex];
    }
    [self noteNumberOfRowsChanged];
    [self setNeedsDisplay: YES];
}

- (void) noteNumberOfRowsChanged {
    NSSize size = [self frame].size;
    NSSize headerSize = [_headerView frame].size;

    NS_EXTRA(NSTableView, self)->_numberOfRows = -1;
    NSInteger numberOfRows = [self numberOfRows];
    NSUInteger rowCount = numberOfRows > 0 ? (NSUInteger) numberOfRows : 0;
    NSMutableIndexSet *hidden = NS_EXTRA(NSTableView, self)->_hiddenRows;
    if ([hidden count] != 0 && [hidden lastIndex] >= rowCount)
        [hidden removeIndexesInRange: NSMakeRange(rowCount, [hidden lastIndex] - rowCount + 1)];

    [self _recycleCellViewsOutsideRows: NSMakeRange(0, rowCount)];

    // There isn't much point in trying to validate the heights of
    // visible rows only, as the often used -rectOfColumn: needs them all.
    [self noteHeightOfRowsWithIndexesChanged:
                    [NSIndexSet
                            indexSetWithIndexesInRange: NSMakeRange(
                                                                0,
                                                                rowCount)]];

    // if there's any editing going on, we'd better stop it.
    if (_editingCell != nil)
        [self _endEditingOfCell];

    if ([_tableColumns count] > 0) {
        size.width = [self _widthOfColumns];
    }
    // The height of the rows, as -rectOfColumn: gives it for a shown column; not read from the rectangle of
    // column 0, which is NSZeroRect when that column is hidden.
    if ([_tableColumns count] > 0)
        size.height = MAX(numberOfRows > 0 ? NSMaxY([self rectOfRow: numberOfRows - 1]) : 0.,
                          [[self superview] bounds].size.height);

    // The table is at least as wide and as tall as its clip view, whatever its columns and rows add up to: observed
    // on macOS 26.7.3, where after -reloadData a table of 4 rows and 296 points of columns in a 400 by 300 point
    // clip view is 400 by 300 points, so that a click beside the columns or below the rows still reaches the table.
    // Test: appkit-table-click-beside-columns.
    if ([[self superview] isKindOfClass: [NSClipView class]]) {
        NSSize clipSize = [[self superview] bounds].size;
        size.width = MAX(size.width, clipSize.width);
        size.height = MAX(size.height, clipSize.height);
    }

    headerSize.width = size.width;

    [self setFrameSize: size];
    [_headerView setFrameSize: headerSize];

    NSMutableIndexSet *selection =
            [[NS_EXTRA(NSTableView, self)->_selectedRowIndexes mutableCopy] autorelease];
    NSUInteger idx;

    while (selection != nil &&
           (idx = [selection lastIndex]) != NSNotFound &&
           (numberOfRows <= 0 || idx >= (NSUInteger) numberOfRows))
        [selection removeIndex: idx];

    /* Do not change the selection if it didnt change. _setSelectedRowIndexes
       posts a notification and doing it unnecessarily can cause performance and
       behavior problems. For example, if there is no selection in a newly
       created tableview and you post the notification indirectly with
       setDataSource:, an application which expects a non-empty selection will
       have problems.

       FIXME: investigate whether _setSelectedRowIndexes: should do this check
       or not.
      */
    // An empty selection regains row 0 once rows appear and empty selection is disallowed, unless columns are selected (macOS).
    if (selection != nil &&
        (![selection isEqualToIndexSet: NS_EXTRA(NSTableView, self)->_selectedRowIndexes] ||
         ([selection count] == 0 && !NS_EXTRA(NSTableView, self)->_allowsEmptySelection && numberOfRows > 0 &&
          [NS_EXTRA(NSTableView, self)->_selectedColumns count] == 0))) {
        // QUIRK: when the last selected row is gone, the first one takes its place. Evidence and test: see -selectedRow.
        if ([selection count] > 0 && ![selection containsIndex: [self selectedRow]])
            [self _setLastSelectedRow: [selection firstIndex]];
        [self _setSelectedRowIndexes: selection];
    }
    [self invalidateIntrinsicContentSize];
}

- (void) reloadData {
    [NS_EXTRA(NSTableView, self)->_hiddenRows removeAllIndexes]; // observed on macOS 10.14.4 and 26.7.3
    [self _recycleAllCellViews];
    [self noteNumberOfRowsChanged];
    [self setNeedsDisplay: YES];
    [_headerView setNeedsDisplay: YES];
}

- (void) reloadDataForRowIndexes: (NSIndexSet *) rowIndexes
                   columnIndexes: (NSIndexSet *) columnIndexes
{
    // View-based tables ask for the views of the reloaded cells again
    NSMutableDictionary *views = NS_EXTRA(NSTableView, self)->_cellViews;

    for (NSNumber *key in [views allKeys]) {
        unsigned long long value = [key unsignedLongLongValue];
        NSInteger row = (NSInteger) (value >> 24);
        NSInteger column = (NSInteger) (value & 0xFFFFFF);

        if (![rowIndexes containsIndex: row])
            continue;
        // A group row's view spans the columns: any reloaded column reloads it
        if (column != 0xFFFFFF && ![columnIndexes containsIndex: column])
            continue;
        [self _recycleView: [views objectForKey: key]];
        [views removeObjectForKey: key];
    }
    for (NSNumber *key in NS_EXTRA(NSTableView, self)->_rowViews)
        if ([rowIndexes containsIndex: [key integerValue]])
            setRowState([NS_EXTRA(NSTableView, self)->_rowViews objectForKey: key], rowCellsReloaded);
    [self setNeedsDisplay: YES];
}

- (void) tile {
    NSRect rect;

    // Laying the table out leaves the column widths alone, whatever the
    // autoresizing style; only a change of the clip view's width, or
    // sizeLastColumnToFit and sizeToFit, resize columns (macOS 10.14.4). The
    // table is at least as wide as its clip view.
    [self noteNumberOfRowsChanged];
    if ([[self superview] isKindOfClass: [NSClipView class]] &&
        NSWidth([self frame]) < NSWidth([[self superview] bounds]))
        [self setFrameSize: NSMakeSize(NSWidth([[self superview] bounds]), NSHeight([self frame]))];
    rect = [_headerView frame];
    rect.size.width = [self frame].size.width;
    [_headerView setFrameSize: rect.size];

    [[self enclosingScrollView]
            setVerticalLineScroll: [self _effectiveRowHeight] +
                                   _intercellSpacing.height];

    [self setNeedsDisplay: YES];
    [_headerView setNeedsDisplay: YES];
}

- (void) sizeLastColumnToFit {
    NSClipView *clipView = (NSClipView *) [self superview];

    if ([clipView isKindOfClass: [NSClipView class]]) {
        NSSize size = [clipView bounds].size;
        NSInteger i, count = [_tableColumns count];
        NSTableColumn *lastColumn = nil;
        CGFloat lastWidth = size.width;

        // Observed on macOS 26.7.3: the column that takes the slack is the last one that is not hidden
        for (i = 0; i < count; ++i) {
            NSTableColumn *column = [_tableColumns objectAtIndex: i];

            if ([column isHidden])
                continue;
            lastWidth -= [self _spaceTakenByColumn: column];
            lastColumn = column;
        }
        if (lastColumn == nil)
            return;

        // What the others leave goes to the last column, which stops at its minimum width.
        lastWidth += [lastColumn width];
        [self _resizeColumn: lastColumn toWidth: MAX(lastWidth, [lastColumn minWidth])];

        [self setNeedsDisplay: YES];
    }
}

// The selection is emphasized (drawn with the alternate selected colours) while the table's
// window is the key window and the table is its first responder; otherwise it is drawn in
// the secondary, grey colours.
- (BOOL) _selectionIsEmphasized {
    NSWindow *window = [self window];
    id responder = [window firstResponder];

    if (![window isKeyWindow] || responder == nil)
        return NO;
    if (responder == self)
        return YES;
    // A field editor of this table (editing a cell) keeps the selection emphasized
    return [responder isKindOfClass: [NSText class]] && [(NSText *) responder delegate] == self;
}

- (NSColor *) _selectionHighlightColor {
    return _NSTableSelectionColor([self selectionHighlightStyle], [self _selectionIsEmphasized]);
}

- (void) _keyStateChanged: (NSNotification *) note {
    [self _syncRowViewsEmphasis];
    [self setNeedsDisplay: YES];
}

// A click makes the table the first responder (NSControl answers with the selectability of its cell, which a table
// does not have).
- (BOOL) needsPanelToBecomeKey {
    return YES;
}

- (BOOL) becomeFirstResponder {
    BOOL accepted = [super becomeFirstResponder];

    if (accepted) {
        // The window has not recorded the new first responder yet.
        [self _syncRowViewsEmphasisWithState: [[self window] isKeyWindow]];
        [self setNeedsDisplay: YES];
    }
    return accepted;
}

// A table gives way to the field editor of the cell it edits. NSControl checks its selected cell while it has an
// editor; a table's editor belongs to the cell being edited (test: appkit-tableview-edit-column.m).
- (BOOL) resignFirstResponder {
    [self setNeedsDisplay: YES];
    if (NS_EXTRA(NSControl, self)->_currentEditor != nil)
        return _editingCell == nil || [_editingCell hasValidObjectValue];

    BOOL resigned = [super resignFirstResponder];

    if (resigned)
        [self _syncRowViewsEmphasisWithState: NO];
    return resigned;
}

- (void) drawHighlightedSelectionForColumn: (NSInteger) column
                                       row: (NSInteger) row
                                    inRect: (NSRect) rect
{
    [[self _selectionHighlightColor] setFill];
    NSRectFill(rect);
}

- (void) highlightSelectionInClipRect: (NSRect) rect {
    NSInteger row, column;
    NSInteger numberOfRows = [self numberOfRows];

    // For view-based tables, per-row selection is drawn in -drawRow:clipRect:
    // using each NSTableRowView's selected/emphasized/selectionHighlightStyle state.
    if ([self _delegateMakesCellViews])
        return;

    if ([self selectionHighlightStyle] == NSTableViewSelectionHighlightStyleNone)
        return;

    // Integral: rowsInRect: skips a sliver under 1 pt, which painting must still cover
    NSRange rows = [self rowsInRect: NSIntegralRect(rect)];
    NSInteger end = MIN(numberOfRows, (NSInteger) NSMaxRange(rows));
    for (column = 0; column < [_tableColumns count]; ++column) {
        if ([[_tableColumns objectAtIndex: column] isHidden])
            continue;
        NSRect colRect = [self rectOfColumn: column];
        for (row = rows.location; row < end; ++row) {
            if ([self isColumnSelected: column] || [self isRowSelected: row]) {
                if (!(row == _editedRow && column == _editedColumn)) {
                    NSRect cellHighlight = NSIntersectionRect(colRect, [self rectOfRow: row]);
                    if (!NSIsEmptyRect(cellHighlight) && NSIntersectsRect(cellHighlight, rect))
                        [self drawHighlightedSelectionForColumn: column
                                                            row: row
                                                         inRect: cellHighlight];
                }
            }
        }
    }
}

// A selected row keeps the normal text colour while its highlight is the grey, secondary one
// (selectedTextColor is the colour of selected text in a text view, not of a selected row).
- (void) _setTextColorOfDataCell: (NSCell *) dataCell selected: (BOOL) selected {
    BOOL emphasized = selected &&
                      [self selectionHighlightStyle] != NSTableViewSelectionHighlightStyleNone &&
                      [self _selectionIsEmphasized];
    [dataCell setBackgroundStyle: emphasized ? NSBackgroundStyleEmphasized : NSBackgroundStyleNormal];
    if (![dataCell respondsToSelector: @selector(setTextColor:)])
        return;
    if (selected) {
        [(NSTextFieldCell *) dataCell
                setDrawsBackground: NO]; // so the selection shows properly,
                                         // dont just set the color so
                                         // custom background works
        [(NSTextFieldCell *) dataCell
                setTextColor: emphasized
                                      ? [NSColor alternateSelectedControlTextColor]
                                      : [NSColor textColor]];
    } else
        [(NSTextFieldCell *) dataCell setTextColor: [NSColor textColor]];
}

- (NSCell *) preparedCellAtColumn: (NSInteger) columnNumber
                              row: (NSInteger) row
{
    if (columnNumber < -1 || columnNumber >= (NSInteger) [_tableColumns count] || row < 0)
        return nil;

    NSTableColumn *column =
            columnNumber >= 0 ? [_tableColumns objectAtIndex: columnNumber] : nil;
    NSCell *dataCell = [self _dataCellForTableColumn: column row: row fromDelegate: NULL];

    if (dataCell == nil)
        return nil;

    [dataCell setControlView: self];
    [self _setObjectValueOfDataCell: dataCell column: column row: row];

    [self _setTextColorOfDataCell: dataCell
                         selected: [self isRowSelected: row] ||
                                   (columnNumber >= 0 && [self isColumnSelected: columnNumber])];

    [column prepareCell: dataCell inRow: row];

    [self _willDisplayCell: dataCell forTableColumn: column row: row];

    return dataCell;
}

- (void) drawRow: (NSInteger) row clipRect: (NSRect) clipRect {
    if ([self _delegateMakesCellViews]) {
        NSRange visibleColumns = [self columnsInRect: clipRect];
        NSInteger drawThisColumn = visibleColumns.location;

        [self _viewWillDrawViewsOfRow: row];

        NSTableRowView *rowView = [self rowViewAtRow: row makeIfNecessary: NO];
        BOOL rowSelected = rowView != nil ? [rowView isSelected] : [self isRowSelected: row];
        NSTableViewSelectionHighlightStyle highlightStyle =
                rowView != nil ? [rowView selectionHighlightStyle] : [self selectionHighlightStyle];
        BOOL customRowSelection = rowView != nil &&
                [rowView methodForSelector: @selector(drawSelectionInRect:)] !=
                [NSTableRowView instanceMethodForSelector: @selector(drawSelectionInRect:)];
        if (rowSelected &&
            highlightStyle != NSTableViewSelectionHighlightStyleNone &&
            !customRowSelection) {
            BOOL emphasized = rowView != nil ? [rowView isEmphasized] : [self _selectionIsEmphasized];
            [_NSTableSelectionColor(highlightStyle, emphasized) setFill];
            NSRectFill([self rectOfRow: row]);
        }

        if ([self _isGroupRow: row]) {
            // A group row is one view over the whole row, asked for without a column
            NSView *groupView = [self _cellViewAtColumn: 0 row: row make: YES];

            if (groupView != nil) {
                [groupView setHidden: NO];
                [groupView displayRectIgnoringOpacity: [groupView bounds]];
            }
            return;
        }

        for (; drawThisColumn < NSMaxRange(visibleColumns); drawThisColumn++) {
            if ([[_tableColumns objectAtIndex: drawThisColumn] isHidden])
                continue;

            NSView *cellView = [self _cellViewAtColumn: drawThisColumn row: row make: YES];

            if (cellView != nil) {
                [cellView setHidden: NO];
                [cellView displayRectIgnoringOpacity: [cellView bounds]];
            }
        }
        return;
    }

    // draw only visible columns.
    NSRange visibleColumns = [self columnsInRect: clipRect];
    NSInteger drawThisColumn = visibleColumns.location;
    NSInteger numberOfRows = [self numberOfRows];

    if (row < 0 || row >= numberOfRows)
        [NSException raise: NSInvalidArgumentException
                    format: @"invalid row in drawRow:clipRect:"];

    if ([self _drawGroupDataCellAtRow: row])
        return;

    for (; drawThisColumn < NSMaxRange(visibleColumns); drawThisColumn++) {
        if ([[_tableColumns objectAtIndex: drawThisColumn] isHidden])
            continue;

        if (row == _editedRow && drawThisColumn == _editedColumn &&
            _editingCell != nil) {
            [_backgroundColor setFill];
            NSRectFill(NS_EXTRA(NSTableView, self)->_editingBorder);
            [_editingCell setControlView: self];
            [_editingCell drawWithFrame: NS_EXTRA(NSTableView, self)->_editingFrame inView: self];
            if ([_editingCell focusRingType] != NSFocusRingTypeNone) {
                [NSGraphicsContext saveGraphicsState];
                NSSetFocusRingStyle(NSFocusRingOnly);
                NSRectFill(NS_EXTRA(NSTableView, self)->_editingBorder);
                [NSGraphicsContext restoreGraphicsState];
            }
        } else {
            NSCell *dataCell = [self preparedCellAtColumn: drawThisColumn
                                                      row: row];
            NSRect cellRect = [self
                    _adjustedFrame: [self _drawingFrameOfCellAtColumn: drawThisColumn
                                                                  row: row]
                           forCell: dataCell];

            [NSGraphicsContext saveGraphicsState];
            NSRectClip(cellRect);
            [dataCell drawWithFrame: cellRect inView: self];
            [NSGraphicsContext restoreGraphicsState];
        }
    }
}

static BOOL tableColorIsOpaque(NSColor *color) {
    if (color == nil)
        return NO;
    NSColor *resolved = [(id)color _resolvedColor];
    return resolved != nil && [resolved type] != NSColorTypePattern &&
           [resolved alphaComponent] >= 1.0;
}

static void fillBackgroundRect(NSColor *color, NSRect rect) {
    if (NSIsEmptyRect(rect))
        return;
    [color setFill];
    if (tableColorIsOpaque(color))
        NSRectFill(rect);
    else
        NSRectFillUsingOperation(rect, NSCompositeSourceOver);
}

- (void) drawBackgroundInClipRect: (NSRect) clipRect {
    NSArray *rowColors = [NSColor controlAlternatingRowBackgroundColors];
    NSInteger colorCount = [rowColors count];

    if (colorCount == 0 || !NS_EXTRA(NSTableView, self)->_alternatingRowBackground) {
        if (_backgroundColor != nil) {
            [_backgroundColor setFill];
            NSRectFillUsingOperation(clipRect, NSCompositeSourceOver);
        }
    } else if (colorCount == 1) {
        fillBackgroundRect([rowColors objectAtIndex: 0], clipRect);
    } else {
        NSInteger numberOfRows = [self numberOfRows];
        // Integral: rowsInRect: skips a sliver under 1 pt, which painting must still cover
        NSRange rangeOfRows = [self rowsInRect: NSIntegralRect(clipRect)];
        NSInteger i;

        for (i = rangeOfRows.location; i < NSMaxRange(rangeOfRows); i++) {
            NSRect rectToFill = [self rectOfRow: i];

            rectToFill.origin.x = clipRect.origin.x;
            rectToFill.size.width = clipRect.size.width;
            fillBackgroundRect([rowColors objectAtIndex: i % colorCount],
                               NSIntersectionRect(rectToFill, clipRect));
        }

        // The stripes carry on below the last row at the height of a row, the colors
        // continuing in sequence with the rows
        CGFloat pitch = numberOfRows > 0 ? [self rectOfRow: 0].size.height
                                         : [self _effectiveRowHeight] + _intercellSpacing.height;
        if (pitch > 0.) {
            CGFloat y = numberOfRows > 0 ? NSMaxY([self rectOfRow: numberOfRows - 1]) : 0.;
            NSInteger index = numberOfRows;

            if (NSMinY(clipRect) > y) {
                NSInteger skipped = (NSInteger) floor((NSMinY(clipRect) - y) / pitch);
                y += skipped * pitch;
                index += skipped;
            }
            for (; y < NSMaxY(clipRect); y += pitch, index++) {
                NSRect rectToFill = NSMakeRect(clipRect.origin.x, y, clipRect.size.width, pitch);

                fillBackgroundRect([rowColors objectAtIndex: index % colorCount],
                                   NSIntersectionRect(rectToFill, clipRect));
            }
        }
    }
}

// That is, draw a line one pixel wide in color gridColor at the
// bottom/right of each row/column, including the last row/column.
// Verified by comparing screen shots on Mac OS X 10.4.10.
- (void) drawGridInClipRect: (NSRect) clipRect {
    NSBezierPath *line = [NSBezierPath bezierPath];
    NSInteger i, n;
    CGFloat x, y;

    [_gridColor setStroke];

    if ((NS_EXTRA(NSTableView, self)->_gridStyleMask & NSTableViewSolidVerticalGridLineMask) ==
        NSTableViewSolidVerticalGridLineMask) {
        NSRange rangeOfColumns = [self columnsInRect: clipRect];
        n = rangeOfColumns.location + rangeOfColumns.length;
        for (i = rangeOfColumns.location; i < n; i++) {
            if ([[_tableColumns objectAtIndex: i] isHidden])
                continue;

            NSRect columnRect = [self rectOfColumn: i];
            x = columnRect.origin.x + columnRect.size.width +
                ((i < n - 1) ? -0.5 : 0.5);
            y = clipRect.origin.y;
            [line moveToPoint: NSMakePoint(x, y)];
            [line lineToPoint: NSMakePoint(x, y + clipRect.size.height)];
        }
    }

    if ((NS_EXTRA(NSTableView, self)->_gridStyleMask & NSTableViewSolidHorizontalGridLineMask) ==
        NSTableViewSolidHorizontalGridLineMask) {
        // Integral: rowsInRect: skips a sliver under 1 pt, which painting must still cover
        NSRange rangeOfRows = [self rowsInRect: NSIntegralRect(clipRect)];
        n = rangeOfRows.location + rangeOfRows.length;
        y = -0.5;
        for (i = rangeOfRows.location; i < n; i++) {
            NSRect rowRect = [self rectOfRow: i];
            x = clipRect.origin.x;
            y = rowRect.origin.y + rowRect.size.height - 0.5;
            [line moveToPoint: NSMakePoint(x, y)];
            [line lineToPoint: NSMakePoint(x + clipRect.size.width, y)];
        }

        if ([self _effectiveRowHeight] > 0.0) {
            while (y < clipRect.size.height) {
                y += [self _effectiveRowHeight] + _intercellSpacing.height;
                [line moveToPoint: NSMakePoint(clipRect.origin.x, y)];
                [line lineToPoint: NSMakePoint(clipRect.origin.x +
                                                       clipRect.size.width,
                                               y)];
            }
        }
    }

    [line stroke];
}

// can't use rectOfRow because empty tableviews will explode!
- (CGFloat) _displayWidthOfColumns {
    NSInteger i, count = [_tableColumns count];
    CGFloat result = 0;

    for (i = 0; i < count; ++i)
        result += [self _spaceTakenByColumn: [_tableColumns objectAtIndex: i]];

    return result;
}

// The columns that take room in the table, in order. Observed on macOS 26.7.3: the autoresizing styles leave the hidden ones alone.
- (NSArray *) _shownTableColumns {
    NSMutableArray *shown = [NSMutableArray arrayWithCapacity: [_tableColumns count]];

    for (NSTableColumn *column in _tableColumns)
        if (![column isHidden])
            [shown addObject: column];
    return shown;
}

// Moves the width the columns miss (or exceed) relative to the clip view onto
// the columns the autoresizing style names. Columns stop at their minimum and
// maximum widths, and what a column cannot absorb passes to the next one.
// The uniform and the sequential styles only resize columns with
// NSTableColumnAutoresizingMask: the mask "allows the table column to resize
// automatically in response to resizing the table view", and the sequential
// styles run over the "auto-resizable" columns (AppKit documentation).
- (void) _autoresizeColumnsToFitClipView {
    NSTableViewColumnAutoresizingStyle style = NS_EXTRA(NSTableView, self)->_columnAutoresizingStyle;
    NSArray *shown = [self _shownTableColumns];

    if (style == NSTableViewUniformColumnAutoresizingStyle || style == NSTableViewSequentialColumnAutoresizingStyle ||
        style == NSTableViewReverseSequentialColumnAutoresizingStyle) {
        NSMutableArray *resizable = [NSMutableArray arrayWithCapacity: [shown count]];

        for (NSTableColumn *column in shown)
            if (([column resizingMask] & NSTableColumnAutoresizingMask) != 0)
                [resizable addObject: column];
        shown = resizable;
    }

    NSInteger count = [shown count];

    if (count == 0 || ![[self superview] isKindOfClass: [NSClipView class]])
        return;

    switch (style) {
    case NSTableViewNoColumnAutoresizing:
        return;

    case NSTableViewLastColumnOnlyAutoresizingStyle:
        [self sizeLastColumnToFit];
        return;

    default:
        break;
    }

    CGFloat delta = [[self superview] bounds].size.width - [self _displayWidthOfColumns];
    NSInteger i;

    if (style == NSTableViewUniformColumnAutoresizingStyle) {
        [self _resizeColumns: shown uniformlyBy: delta];
    } else {
        // Sequential runs from the last column towards the first, the reverse
        // style from the first towards the last, and the first-column style
        // touches the first column only.
        BOOL fromLast = style == NSTableViewSequentialColumnAutoresizingStyle;
        NSInteger visits = style == NSTableViewFirstColumnOnlyAutoresizingStyle ? 1 : count;

        for (i = 0; i < visits && fabs(delta) >= 0.5; ++i) {
            NSTableColumn *column = [shown objectAtIndex: fromLast ? count - 1 - i : i];
            CGFloat before = [column width];

            [self _resizeColumn: column toWidth: before + delta];
            delta -= [column width] - before;
        }
    }
    [self setNeedsDisplay: YES];
}

// Spreads delta over the columns given in whole points. A round gives each column in turn the share delta / count
// rounded to the nearest point (a column takes no more than what is left of delta), the last columns getting
// less, and a column that reaches its minimum or maximum width takes no more in the next rounds; the part it
// could not take is spread the same way over the columns that did take their share, until delta is used up, so
// the widths change by exactly delta as long as some column has room. When the share rounds to nothing the
// points left go one each to the first columns.
// QUIRK: the documentation of NSTableViewUniformColumnAutoresizingStyle gives the equal distribution of the
// space among all columns and nothing about limits or whole points. Evidence: black-box observation on macOS
// 26.7.3 and 10.14.4 (tier 2, x86_64 and i386, mac-probes p790; the contributor's probe on 26.1 gave the same
// structure): five columns of 50, 60, 70, 80 and 240 points (minimum width 20), the clip view 200 narrower:
// 20 20 26 37 197; 203 narrower: 20 20 25 36 196; 100 narrower: 30 40 50 60 220; 307 narrower: 20 20 20 20 113;
// five columns of 50 to 90 (maximum width 100) 103 wider: 75 84 94 100 100, with maximum width 1000:
// 71 81 91 101 109; 53 narrower: 39 49 59 69 81.
// Test: tests/appkit-table-column-autoresizing.m
- (void) _resizeColumns: (NSArray *) columns uniformlyBy: (CGFloat) delta {
    while ([columns count] > 0 && fabs(delta) >= 1) {
        CGFloat sign = delta > 0 ? 1 : -1;
        CGFloat share = round(delta / [columns count]);
        NSMutableArray *remaining = [NSMutableArray arrayWithCapacity: [columns count]];

        if (share == 0)
            share = sign;
        for (NSTableColumn *column in columns) {
            if (fabs(delta) < 1)
                break;

            CGFloat before = [column width];
            CGFloat wanted = before + (fabs(share) < fabs(delta) ? share : delta);

            [self _resizeColumn: column toWidth: wanted];
            delta -= [column width] - before;
            if ([column width] == wanted)
                [remaining addObject: column];
        }
        columns = remaining;
    }
}

// QUIRK: when the clip view changes width, the autoresizing style resizes the
// columns only in these cases; everything else leaves the widths alone, which
// is why a table whose scroll view starts out narrow does not collapse:
//  - the clip view shrinks below the columns, which fitted (or left space in)
//    the old width. Columns that already overflowed the old width stay as they
//    are, however narrow the clip view gets;
//  - the clip view grows, and the columns exactly filled the old width, or the
//    columns were fitted to the clip view before (even if a width was changed
//    by hand afterwards), or they overflowed the old width and fit the new
//    one. Columns that left space at the old width keep their widths while the
//    clip view grows, until one of the cases above fitted them once.
// Not documented. Evidence: black-box observation on macOS 10.14.4 (tier 2),
// probes mac-probes/aqua-metric-followups.m and -2.m of the research notes
// for the space-left case; a probe of scroll view widths for the overflow and
// refit cases: a 100-point column in a scroll view 0, 12, 210 and 600 points
// wide stays 100, 100, then becomes 207 and 597; three 130-point columns in a
// scroll view 200, 210 and 150 points wide stay 130, and the last becomes 231
// at 500 points. macOS 26.7.3 also widens columns that leave space and keeps
// extra margins; we follow 10.14.
// Test: appkit-table-default-metrics.m (test_quirk_autoresizing_with_space_left)
// and appkit-table-column-regrow.m
- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    NSSize size = [self frame].size;
    CGFloat newWidth = [[self superview] bounds].size.width;
    CGFloat columnsWidth = [self _displayWidthOfColumns];
    BOOL overflowsNew = columnsWidth > newWidth + 0.5;
    BOOL overflowsOld = columnsWidth > oldSize.width + 0.5;
    BOOL filled = fabs(columnsWidth - oldSize.width) < 0.5 || NS_EXTRA(NSTableView, self)->_columnsFitClip;

    if (size.width < newWidth) {
        size.width = newWidth;
        [self setFrameSize: size];
    }

    if ((newWidth < oldSize.width && overflowsNew && !overflowsOld) ||
        (newWidth > oldSize.width && (filled || (overflowsOld && !overflowsNew)))) {
        [self _autoresizeColumnsToFitClipView];
        NS_EXTRA(NSTableView, self)->_columnsFitClip = YES;
    }
    [self tile];
}

// The table extends at least over the visible height of its clip view, so that
// the alternating row backgrounds continue below the last row. The scroll view has
// laid out its clip view by the time the table reaches a window.
- (void) viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [[NSNotificationCenter defaultCenter] removeObserver: self
                                                    name: NSWindowDidBecomeKeyNotification
                                                  object: nil];
    [[NSNotificationCenter defaultCenter] removeObserver: self
                                                    name: NSWindowDidResignKeyNotification
                                                  object: nil];
    if ([self window] != nil) {
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_keyStateChanged:)
                                                     name: NSWindowDidBecomeKeyNotification
                                                   object: [self window]];
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_keyStateChanged:)
                                                     name: NSWindowDidResignKeyNotification
                                                   object: [self window]];
    }
    if ([self window] != nil && [[self superview] isKindOfClass: [NSClipView class]])
        [self noteNumberOfRowsChanged];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isOpaque {
    if (NS_EXTRA(NSTableView, self)->_alternatingRowBackground) {
        NSArray *rowColors = [NSColor controlAlternatingRowBackgroundColors];
        NSUInteger count = [rowColors count];
        if (count > 0) {
            if (count > 1) {
                NSInteger numberOfRows = [self numberOfRows];
                CGFloat pitch = numberOfRows > 0 ? [self rectOfRow: 0].size.height
                                                 : [self _effectiveRowHeight] + _intercellSpacing.height;
                if (pitch <= 0.)
                    return NO;
            }
            for (NSColor *color in rowColors) {
                if (!tableColorIsOpaque(color))
                    return NO;
            }
            return YES;
        }
    }
    return tableColorIsOpaque(_backgroundColor);
}

- (BOOL) delegateShouldSelectTableColumn: (NSTableColumn *) tableColumn {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:
                                               shouldSelectTableColumn:)])
        return [_delegate tableView: self shouldSelectTableColumn: tableColumn];

    return YES;
}

- (BOOL) delegateShouldSelectRow: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:shouldSelectRow:)])
        return [_delegate tableView: self shouldSelectRow: row];

    return YES;
}

- (void) dataSourceSetObjectValue: object
                   forTableColumn: (NSTableColumn *) tableColumn
                              row: (NSInteger) row
{
    LOAD_DATA_SOURCE;
    if ([_dataSource respondsToSelector: @selector
                     (tableView:setObjectValue:forTableColumn:row:)])
        [_dataSource tableView: self
                setObjectValue: object
                forTableColumn: tableColumn
                           row: row];
}

- (BOOL) abortEditing {
    BOOL aborted = [super abortEditing];

    [_editingCell release];
    _editingCell = nil;
    [self setNeedsDisplayInRect: NSInsetRect(NS_EXTRA(NSTableView, self)->_editingBorder, -1, -1)];
    NS_EXTRA(NSTableView, self)->_editingFrame = NSMakeRect(-1, -1, -1, -1);
    _editedRow = -1;
    _editedColumn = -1;
    return aborted;
}

// The value of the cell goes to the data source after the end of editing was announced, and only if the text was changed.
// QUIRK: Tab goes on to the next column of the row that can be edited, Backtab to the one before; past the last one and after Return the
// table has the focus. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2). Test: tests/appkit-field-editor-owner.m
- (void) textDidEndEditing: (NSNotification *) note {
    if ([note object] != NS_EXTRA(NSControl, self)->_currentEditor)
        return;

    NSText *editor = [[[note object] retain] autorelease];
    NSInteger movement = [[[note userInfo] objectForKey: @"NSTextMovement"] integerValue];
    NSCell *cell = [[_editingCell retain] autorelease];
    NSTableColumn *column = nil;
    NSInteger row = _editedRow, editedColumn = _editedColumn;
    BOOL changed = NS_EXTRA(NSTableView, self)->_editedTextChanged || ![[editor string] isEqual: [cell stringValue]];

    if (_editedColumn >= 0 && _editedColumn < (NSInteger) [_tableColumns count])
        column = [[[_tableColumns objectAtIndex: _editedColumn] retain] autorelease];
    [[self retain] autorelease];
    if (changed)
        [cell endEditing: editor];
    [self _announceEndOfEditing: note];

    if (changed && column != nil && row >= 0 && row < [self numberOfRows]) {
        if ([self dataSourceCanSetObjectValue])
            [self dataSourceSetObjectValue: [cell objectValue] forTableColumn: column row: row];
        else
            [[column _binderForBinding: @"value" create: NO] applyFromCell: cell inRow: row];
    }

    [self _releaseEditor: editor];
    NSWindow *window = [self window];
    if ((movement != NSReturnTextMovement && movement != NSTabTextMovement && movement != NSBacktabTextMovement) ||
        [window firstResponder] != window)
        return;
    [window makeFirstResponder: self];
    if (movement == NSReturnTextMovement || row < 0 || row >= [self numberOfRows])
        return;
    NSInteger step = movement == NSTabTextMovement ? 1 : -1;
    for (NSInteger next = editedColumn + step; next >= 0 && next < (NSInteger) [_tableColumns count] && _editingCell == nil; next += step) {
        NSTableColumn *candidate = [_tableColumns objectAtIndex: next];
        if ([candidate isEditable] && ![candidate isHidden])
            [self editColumn: next row: row withEvent: nil select: YES];
    }
}

// Commits and ends the current cell edit when the rows change, whatever the delegate answers.
- (void) _endEditingOfCell {
    [[self window] endEditingFor: self];
    if (_editingCell != nil)
        [self abortEditing];
}

- (BOOL) delegateShouldEditTableColumn: (NSTableColumn *) tableColumn
                                   row: (NSInteger) row
{
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:
                                               shouldEditTableColumn:row:)])
        return [_delegate tableView: self
                shouldEditTableColumn: tableColumn
                                  row: row];

    return YES;
}

- (void) updateCell: (NSCell *) sender {
    // blank
}

- (void) updateCellInside: (NSCell *) cell {
    // blank
}

- (void) drawRect: (NSRect) clipRect {
    LOAD_DELEGATE;
    NSRange visibleRows;
    NSInteger drawThisRow, numberOfRows = [self numberOfRows];

    [self drawBackgroundInClipRect: clipRect];

    if (numberOfRows > 0) {
        [self highlightSelectionInClipRect: clipRect];

        // Integral: rowsInRect: skips a sliver under 1 pt, which painting must still cover
        visibleRows = [self rowsInRect: NSIntegralRect(clipRect)];
        if (visibleRows.length > 0) {
            drawThisRow = visibleRows.location;

            // FIX: Always drawing entire rows is inefficient.
            //      Should draw visible cells, only.
            NSIndexSet *hidden = NS_EXTRA(NSTableView, self)->_hiddenRows;
            for (; drawThisRow < NSMaxRange(visibleRows) && drawThisRow < numberOfRows; drawThisRow++)
                if (![hidden containsIndex: drawThisRow])
                    [self drawRow: drawThisRow clipRect: clipRect];
        }
    }

    if ([self _delegateMakesCellViews]) {
        // Views of rows that are no longer visible leave the table for the reuse queue
        [self _recycleCellViewsOutsideRows: [self rowsInRect: NSIntegralRect([self visibleRect])]];
    } else if ([_delegate respondsToSelector: @selector(tableView:toolTipForCell:rect:tableColumn:row:mouseLocation:)]) {
        [self _updateToolTipAreas];
    }

    if ([self drawsGrid])
        [self drawGridInClipRect: clipRect];

    NSInteger dropRow = [self _dropIndicatorRow];
    if (NS_EXTRA(NSTableView, self)->_draggingTargetShown && [self _dropIndicatorIsOn]) {
        // GUESS: the highlight of a drop on a row, or on the whole table (row -1), is an outline
        NSRect target = dropRow < 0 ? [self visibleRect]
                      : NSIntersectionRect([self rectOfRow: dropRow], [self visibleRect]);
        [[NSColor blackColor] setStroke];
        [NSBezierPath strokeRect: NSInsetRect(target, 1.0, 1.0)];
    } else if (NS_EXTRA(NSTableView, self)->_draggingTargetShown && dropRow >= 0) {
        NSRect rowRect;
        [[NSColor blackColor] setStroke];
        if ([self numberOfRows] == 0)
            [NSBezierPath
                    strokeLineFromPoint: NSMakePoint(0, 0)
                                toPoint: NSMakePoint([self bounds].size.width,
                                                     0)];
        else {
            if (dropRow == [self numberOfRows]) {
                rowRect = NSIntersectionRect([self rectOfRow: dropRow - 1],
                                             [self visibleRect]);
                [NSBezierPath
                        strokeLineFromPoint: NSMakePoint(
                                                     0, rowRect.origin.y +
                                                                rowRect.size
                                                                        .height)
                                    toPoint: NSMakePoint(
                                                     rowRect.size.width,
                                                     rowRect.origin.y +
                                                             rowRect.size
                                                                     .height)];
            } else {
                rowRect = NSIntersectionRect([self rectOfRow: dropRow],
                                             [self visibleRect]);
                [NSBezierPath
                        strokeLineFromPoint: NSMakePoint(0, rowRect.origin.y)
                                    toPoint: NSMakePoint(rowRect.size.width,
                                                         rowRect.origin.y)];
            }
        }
    }
}

// Selection changes the user makes (clicks, arrow keys, type select) go through
// the delegate. tableView:selectionIndexesForProposedSelection: takes
// precedence; without it tableView:shouldSelectRow: is asked for each proposed
// row. Programmatic changes (selectRowIndexes:byExtendingSelection:) are not
// subject to the delegate.
- (NSIndexSet *) _delegateFilteredSelection: (NSIndexSet *) proposed {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:selectionIndexesForProposedSelection:)]) {
        NSIndexSet *result = [_delegate tableView: self selectionIndexesForProposedSelection: proposed];

        return result != nil ? result : [NSIndexSet indexSet];
    }

    // NSOutlineView overrides delegateShouldSelectRow: to ask about the item
    NSMutableIndexSet *allowed = [[proposed mutableCopy] autorelease];

    for (NSUInteger row = [proposed firstIndex]; row != NSNotFound; row = [proposed indexGreaterThanIndex: row]) {
        if (![self delegateShouldSelectRow: row])
            [allowed removeIndex: row];
    }
    return allowed;
}

- (void) _rememberClickFromRow: (NSInteger) anchor toRow: (NSInteger) end {
    NS_EXTRA(NSTableView, self)->_shiftAnchor = anchor;
    NS_EXTRA(NSTableView, self)->_shiftEnd = end;
    NS_EXTRA(NSTableView, self)->_keyAnchor = anchor;
    NS_EXTRA(NSTableView, self)->_keyEnd = end;
}

// QUIRK: a click with the Command key adds a row to the selection or takes it out, also with the Shift key. Without multiple
// selection it selects the row, or empties the selection if that is allowed. The Option key makes no difference. Not
// documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-table-modifier-clicks.m
- (void) _toggleSelectionOfRow: (NSInteger) row {
    if (![self isRowSelected: row]) {
        [self _userSelectRowIndexes: [NSIndexSet indexSetWithIndex: row] byExtendingSelection: [self allowsMultipleSelection] lastRow: row];
        if ([self isRowSelected: row])
            [self _rememberClickFromRow: row toRow: row];
    } else if ([self allowsEmptySelection] || [self numberOfSelectedRows] > 1) {
        NSMutableIndexSet *remaining = [[[self selectedRowIndexes] mutableCopy] autorelease];

        [remaining removeIndex: row];
        [self _userSelectRowIndexes: remaining byExtendingSelection: NO];

        // QUIRK: the next Shift-click starts at the selected row after this one, and replaces the rows that follow that one
        // directly. After the last selected row it is the one before. Evidence and test as above.
        NSIndexSet *current = [self selectedRowIndexes];
        if ([current count] && ![current containsIndex: row]) {
            NSUInteger anchor = [current indexGreaterThanIndex: row];
            if (anchor == NSNotFound)
                anchor = [current lastIndex];
            NSUInteger end = anchor;
            while ([current containsIndex: end + 1])
                end++;
            [self _rememberClickFromRow: anchor toRow: end];
        }
    }
}

// QUIRK: a click with the Shift key selects the rows between the last row clicked without it (see -_toggleSelectionOfRow: for a
// row taken out) and this one, as long as that row is selected. Otherwise it starts at the selected row with the highest index,
// or at the first row of the table, and the selected rows directly before that row count as an extension. They replace the rows
// of the extension before; other selected rows stay. An extension that reaches selected rows takes in all that follow directly,
// but a click on a row that was selected already deselects those. The start stays a row number when an outline view expands or
// collapses items. Evidence and test as above. More sequences: tests/appkit-table-selected-row.m
- (void) _extendSelectionToRow: (NSInteger) row {
    NSIndexSet *current = [self selectedRowIndexes];
    BOOL wasSelected = [current containsIndex: row];
    NSInteger anchor = [current count] > 0 ? [current lastIndex] : 0;
    NSInteger end = [self _lastRowFollowing: anchor step: -1];

    if ([current containsIndex: NS_EXTRA(NSTableView, self)->_shiftAnchor]) {
        anchor = NS_EXTRA(NSTableView, self)->_shiftAnchor;
        end = NS_EXTRA(NSTableView, self)->_shiftEnd;
    }

    NSInteger step = row > anchor ? 1 : row < anchor ? -1 : 0;
    NSMutableIndexSet *rows = [[current mutableCopy] autorelease];

    [rows removeIndexesInRange: NSMakeRange(MIN(anchor, end), ABS(anchor - end) + 1)];
    if (wasSelected && step != 0)
        for (NSInteger next = row + step; next >= 0 && [rows containsIndex: next]; next += step)
            [rows removeIndex: next];
    [rows addIndexesInRange: NSMakeRange(MIN(anchor, row), ABS(anchor - row) + 1)];
    [self _userSelectRowIndexes: rows byExtendingSelection: NO lastRow: row];

    // If the delegate refused the row, this is still where the next Shift-click starts, but not the arrow keys.
    NS_EXTRA(NSTableView, self)->_shiftAnchor = anchor;
    NS_EXTRA(NSTableView, self)->_shiftEnd = wasSelected ? row : [self _lastRowFollowing: row step: step];
    if ([self isRowSelected: row]) {
        NS_EXTRA(NSTableView, self)->_keyAnchor = anchor;
        NS_EXTRA(NSTableView, self)->_keyEnd = NS_EXTRA(NSTableView, self)->_shiftEnd;
    }
}

// The end of the selected rows that follow row directly in the direction of step.
- (NSInteger) _lastRowFollowing: (NSInteger) row step: (NSInteger) step {
    NSIndexSet *selected = [self selectedRowIndexes];

    while (step != 0 && row + step >= 0 && [selected containsIndex: row + step])
        row += step;
    return row;
}

- (BOOL) _userSelectRowIndexes: (NSIndexSet *) indexes byExtendingSelection: (BOOL) extend {
    return [self _userSelectRowIndexes: indexes byExtendingSelection: extend lastRow: -1];
}

// row is the last selected one afterwards, unless the delegate refuses it.
- (BOOL) _userSelectRowIndexes: (NSIndexSet *) indexes byExtendingSelection: (BOOL) extend lastRow: (NSInteger) row {
    NSIndexSet *current = NS_EXTRA(NSTableView, self)->_selectedRowIndexes;
    NSMutableIndexSet *proposed = [[indexes mutableCopy] autorelease];

    if (extend)
        [proposed addIndexes: current];

    NSIndexSet *result = [self _delegateFilteredSelection: proposed];

    // A proposal the delegate rejected completely leaves the selection as it is
    if ([result count] == 0 && [proposed count] > 0)
        return NO;
    if (row >= 0 && [result containsIndex: row])
        [self _setLastSelectedRow: row];
    if ([result isEqualToIndexSet: current])
        return NO;
    [self selectRowIndexes: result byExtendingSelection: NO];
    return YES;
}

- (BOOL) delegateSelectionShouldChange {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector
                   (selectionShouldChangeInTableView:)])
        return [_delegate selectionShouldChangeInTableView: self];

    return YES;
}

- (void) noteSelectionIsChanging {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSTableViewSelectionIsChangingNotification
                          object: self];
}

- (void) noteSelectionDidChange {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSTableViewSelectionDidChangeNotification
                          object: self];
}

- (void) _noteColumn: (NSTableColumn *) column didResizeFromWidth: (CGFloat) oldWidth {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSTableViewColumnDidResizeNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObjectsAndKeys:
                                                  [NSNumber numberWithFloat: oldWidth], @"NSOldWidth",
                                                  column, @"NSTableColumn", nil]];
}

- (void) noteColumnDidResizeWithOldWidth: (CGFloat) oldWidth {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSTableViewColumnDidResizeNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObjectsAndKeys:
                                                  [NSNumber numberWithFloat:
                                                                    oldWidth],
                                                  @"NSOldWidth", nil]];
}

- (BOOL) dataSourceCanSetObjectValue {
    LOAD_DATA_SOURCE;
    return [_dataSource respondsToSelector: @selector
                        (tableView:setObjectValue:forTableColumn:row:)];
}

- (void) mouseDown: (NSEvent *) event {
    NSPoint location = [self convertPoint: [event locationInWindow]
                                 fromView: nil];
    NSInteger numberOfRows = [self numberOfRows];

    NS_EXTRA(NSTableView, self)->_clickedColumn = [self columnAtPoint: location];
    NS_EXTRA(NSTableView, self)->_clickedRow = [self rowAtPoint: location];

    if (NS_EXTRA(NSTableView, self)->_clickedRow < 0) { // click beyond the end of the table
        // QUIRK: a click below the last row still sends the action (the double action on a double click), and
        // clickedColumn is -1 in it as well as clickedRow, even over column 0. The clickedRow documentation says
        // -1 for a click where no rows are, and the clickedColumn documentation says -1 only where the point is not
        // occupied by a column; the observed clickedColumn == -1 over column 0 contradicts that page, and the
        // action send is not documented.
        // Observed on macOS 26.1 (build 25B78) arm64 (probe 659, "below the last row, inside column 0"):
        // `action(clickedRow=-1,clickedColumn=-1,selectedRow=-1)`, then on click count 2
        // `doubleAction(clickedRow=-1,clickedColumn=-1,selectedRow=-1)`.
        // Test: test_a_click_below_the_rows_sends_the_action in tests/appkit-table-click-beside-columns.m
        // Both are reset first so that the delegate's selection and editing notifications below see -1 and -1 too.
        forgetClickedCell(self);
        if (_editingCell != nil)
            [self _endEditingOfCell];
        [self selectRowIndexes: [NSIndexSet indexSet] byExtendingSelection: NO];
        [NS_EXTRA(NSTableView, self)->_selectedColumns removeAllObjects];

        sendClickAction(self, [event clickCount]);
        forgetClickedCell(self);
        return;
    }

    // Where no column lies the documented clickedColumn is -1, which names no column object. The nil column
    // and its nil cell make the lookups below no-ops and leave nothing to track or edit.
    NSInteger clickedColumn = NS_EXTRA(NSTableView, self)->_clickedColumn;
    NSTableColumn *clickedColumnObject = clickedColumn >= 0 ? [_tableColumns objectAtIndex: clickedColumn] : nil;

    NSCell *clickedCell = clickedColumnObject != nil ? [self _dataCellForTableColumn: clickedColumnObject row: NS_EXTRA(NSTableView, self)->_clickedRow fromDelegate: NULL] : nil;

    [clickedCell setControlView: self];

    // Button cells track the mouse by default; the delegate can change that for any cell
    BOOL tracksCell = [clickedCell isKindOfClass: [NSButtonCell class]];

    LOAD_DELEGATE;
    if (clickedColumnObject != nil &&
        [_delegate respondsToSelector: @selector(tableView:shouldTrackCell:forTableColumn:row:)])
        tracksCell = [_delegate tableView: self
                          shouldTrackCell: clickedCell
                           forTableColumn: clickedColumnObject
                                      row: NS_EXTRA(NSTableView, self)->_clickedRow];

    // The delegate's YES only takes effect for button cells: on macOS (26.7.3 and 10.14.4,
    // black-box test appkit-table-delegate-selection) a click on a text cell still selects the
    // row when the delegate answers YES, so the click does not turn into a cell tracking
    // session that leaves the selection alone.
    if (![clickedCell isKindOfClass: [NSButtonCell class]])
        tracksCell = NO;

    if (tracksCell) {
        [clickedCell
                setObjectValue:
                        [self dataSourceObjectValueForTableColumn:
                                        clickedColumnObject
                                                              row: NS_EXTRA(NSTableView, self)->_clickedRow]];

        if ([clickedCell trackMouse: event
                             inRect: [self frameOfCellAtColumn: NS_EXTRA(NSTableView, self)->_clickedColumn
                                                           row: NS_EXTRA(NSTableView, self)->_clickedRow]
                             ofView: self
                       untilMouseUp: YES]) {
            if ([clickedCell isKindOfClass: [NSButtonCell class]])
                [clickedCell setNextState];
            id value = nil;
            if ([clickedCell isKindOfClass: [NSPopUpButtonCell class]]) {
                value = [NSNumber
                        numberWithInt: [(NSPopUpButtonCell *) clickedCell
                                               indexOfSelectedItem]];
            } else if ([clickedCell isKindOfClass: [NSButtonCell class]]) {
                value = [NSNumber numberWithInt: [clickedCell state]];
            } else {
                value = [clickedCell objectValue];
            }
            [self dataSourceSetObjectValue: value
                            forTableColumn: clickedColumnObject
                                       row: NS_EXTRA(NSTableView, self)->_clickedRow];
            [self sendAction: [clickedCell action] to: [clickedCell target]];
        }

        [self setNeedsDisplay: YES];

        forgetClickedCell(self);
        return;
    }

    // NSLog(@"click in col %d row %d", _clickedColumn, _clickedRow);
    // single click behavior
    if ([event clickCount] < 2) {
        if ([self delegateSelectionShouldChange] ==
            NO) { // provide delegate opportunity
            forgetClickedCell(self);
            return;
        }

        if ([event modifierFlags] & NSCommandKeyMask) {
            [self _toggleSelectionOfRow: NS_EXTRA(NSTableView, self)->_clickedRow];
        } else if (([event modifierFlags] & NSShiftKeyMask) && [self allowsMultipleSelection]) {
            [self _extendSelectionToRow: NS_EXTRA(NSTableView, self)->_clickedRow];
        } else { // normal selection, allow for dragging
            BOOL dragging = NO;
            NSEvent *down = event;
            if ([self _dataSourceWritesRows]) {
                NSPoint currentPoint;
                do {
                    event = [_window
                            nextEventMatchingMask: NSLeftMouseUpMask |
                                                   NSLeftMouseDraggedMask
                                        untilDate: [NSDate distantFuture]
                                           inMode: NSEventTrackingRunLoopMode
                                          dequeue: NO];
                    if ([event type] == NSLeftMouseDragged)
                        event = [_window
                                nextEventMatchingMask: NSLeftMouseUpMask |
                                                       NSLeftMouseDraggedMask];
                    else
                        break;
                    currentPoint = [self convertPoint: [event locationInWindow]
                                             fromView: nil];
                    if (fabs(location.x - currentPoint.x) > 5 ||
                        fabs(location.y - currentPoint.y) > 5) {
                        dragging = YES;
                        break;
                    }
                } while ([event type] != NSLeftMouseUp);
            }
            if (dragging) {
                NSIndexSet *rowIndexes = [self selectedRowIndexes];
                if ([rowIndexes containsIndex: NS_EXTRA(NSTableView, self)->_clickedRow] == NO)
                    rowIndexes = [NSIndexSet indexSetWithIndex: NS_EXTRA(NSTableView, self)->_clickedRow];

                NSPasteboard *pasteboard =
                        [NSPasteboard pasteboardWithName: NSDragPboard];
                LOAD_DATA_SOURCE;
                if (!([self _dataSourceHasPasteboardWriters] || [self _dataSourceWritesRows]) ||
                    ![self canDragRowsWithIndexes: rowIndexes atPoint: location]) {
                    dragging = NO;
                } else if ([self _dataSourceHasPasteboardWriters]) {
                    // The rows' writers are the dragging session's items; a row without one stays out
                    NSMutableArray *items = [NSMutableArray array];
                    NSMutableIndexSet *dragged = [NSMutableIndexSet indexSet];
                    NSUInteger row = [rowIndexes firstIndex];
                    for (; row != NSNotFound; row = [rowIndexes indexGreaterThanIndex: row]) {
                        id<NSPasteboardWriting> writer = [self _pasteboardWriterForRow: row];
                        if (writer == nil)
                            continue;
                        NSDraggingItem *item = [[[NSDraggingItem alloc] initWithPasteboardWriter: writer] autorelease];
                        [item setDraggingFrame: [self rectOfRow: row] contents: nil];
                        [items addObject: item];
                        [dragged addIndex: row];
                    }
                    if ([items count] == 0)
                        dragging = NO;
                    else {
                        [NS_EXTRA(NSTableView, self)->_draggedRows release];
                        NS_EXTRA(NSTableView, self)->_draggedRows = [dragged copy];
                        [self beginDraggingSessionWithItems: items event: down source: self];
                    }
                } else if ([_dataSource tableView: self
                            writeRowsWithIndexes: rowIndexes
                                    toPasteboard: pasteboard] == NO)
                    dragging = NO;
                else {
                    NSPoint offset = NSZeroPoint;
                    NSImage *image = [self dragImageForRowsWithIndexes: rowIndexes tableColumns: _tableColumns event: event offset: &offset];
                    if (image == nil)
                        image = [[[NSImage alloc] initWithSize: NSMakeSize(0, 0)] autorelease];
                    [self dragImage: image
                                    at: NSDraggingImageOriginInFlippedView(
                                                [self convertPoint: [event locationInWindow] fromView: nil], [image size], offset)
                                offset: NSMakeSize(0, 0)
                                 event: event
                            pasteboard: pasteboard
                                source: self
                             slideBack: YES];
                }
            }

            if (dragging == NO) {
                // normal selection, allow for dragging
                NSInteger firstClickedRow = NS_EXTRA(NSTableView, self)->_clickedRow;

                [self _userSelectRowIndexes: [NSIndexSet
                                                     indexSetWithIndex: NS_EXTRA(NSTableView, self)->_clickedRow]
                        byExtendingSelection: NO
                                     lastRow: firstClickedRow];
                [self _rememberClickFromRow: firstClickedRow toRow: firstClickedRow];
                if ([self allowsMultipleSelection] == YES) {
                    do {
                        NSPoint point;
                        NSInteger row;

                        event = [_window
                                nextEventMatchingMask: NSLeftMouseUpMask |
                                                       NSLeftMouseDraggedMask];
                        point = [self convertPoint: [event locationInWindow]
                                          fromView: nil];

                        row = [self rowAtPoint: point];
                        if (row != -1) {
                            // we need to smooth out the selection granularity.
                            // on my slow system, the mouse moves too quickly
                            // for the NSEvents to show up for each row..
                            NSInteger startRow, endRow;

                            if (firstClickedRow > row) {
                                endRow = firstClickedRow;
                                startRow = row;
                            } else {
                                startRow = firstClickedRow;
                                endRow = row;
                            }

                            [self _userSelectRowIndexes:
                                          [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(startRow, endRow - startRow + 1)]
                                    byExtendingSelection: NO
                                                 lastRow: row];
                            [self _rememberClickFromRow: firstClickedRow toRow: row];
                        }

                        [self noteSelectionIsChanging];
                    } while ([event type] != NSLeftMouseUp);
                }
            }
        }

        [self sendAction: [self action] to: [self target]];
    } else if ([event clickCount] == 2) {
        // nb this logic was backwards previously

        BOOL interpretedAsEdit = NO;
        // The documentation of doubleAction (https://developer.apple.com/documentation/appkit/nstableview/doubleaction)
        // says a double click on a cell sends the double action, and that a table without one begins editing the cell.
        // QUIRK: with one set, a double click on an editable cell starts no edit; the documentation does not say
        // whether the cell is edited as well. Observed on macOS 26.1 (build 25B78) arm64 with an editable column and a data source
        // that implements setObjectValue: (probe 659, "editable columns; inside column 0, row 1 (control); click count
        // 2": `action(clickedRow=1,clickedColumn=0,selectedRow=1)` then
        // `doubleAction(clickedRow=1,clickedColumn=0,selectedRow=1)`, `editedRow=-1` at 0.1 s and at 0.5 s).
        // Test: test_double_click_with_a_double_action_starts_no_edit in tests/appkit-table-click-beside-columns.m
        if ([clickedColumnObject isEditable] && [self doubleAction] == NULL) {
            id binder = [clickedColumnObject _binderForBinding: @"value"
                                                        create: NO];
            if ([self dataSourceCanSetObjectValue] ||
                [binder allowsEditingForRow: NS_EXTRA(NSTableView, self)->_clickedRow]) {
                if (NS_EXTRA(NSTableView, self)->_clickedColumn != -1 && NS_EXTRA(NSTableView, self)->_clickedRow != -1) {
                    if ([self delegateShouldEditTableColumn: clickedColumnObject
                                                        row: NS_EXTRA(NSTableView, self)->_clickedRow]) {
                        interpretedAsEdit = YES;
                        [self editColumn: [self clickedColumn]
                                      row: NS_EXTRA(NSTableView, self)->_clickedRow
                                withEvent: event
                                   select: YES];
                    }
                }
            }
        }
        if (!interpretedAsEdit)
            [self sendAction: [self doubleAction] to: [self target]];
    }
    forgetClickedCell(self);
}

// A click on a column header that was not a column drag or a divider grab. The click is in no row, and the
// action and double action read the column.
- (void) _sendActionForClickInHeaderOfColumn: (NSInteger) column clickCount: (NSInteger) clickCount {
    NS_EXTRA(NSTableView, self)->_clickedColumn = column;
    NS_EXTRA(NSTableView, self)->_clickedRow = -1;
    sendClickAction(self, clickCount);
    forgetClickedCell(self);
}

// The width a column needs for its header and the contents of its cells.
- (CGFloat) _naturalWidthOfColumn: (NSTableColumn *) column {
    NSInteger i, numberOfRows = [self numberOfRows];
    CGFloat minWidth = 0.0, width;

    for (i = 0; i < numberOfRows; ++i) {
        NSCell *dataCell = [self _dataCellForTableColumn: column row: i fromDelegate: NULL];

        [dataCell setControlView: self];
        [dataCell setObjectValue:
                          [self dataSourceObjectValueForTableColumn: column
                                                                row: i]];

        width = [[dataCell attributedStringValue] size].width;
        if (width > minWidth)
            minWidth = width;
    }
    width = [[[column headerCell] attributedStringValue] size].width;
    if (width > minWidth)
        minWidth = width;
    return minWidth;
}

// Double-clicking the divider after a column: the delegate may name the width.
- (void) _sizeColumnToFit: (NSInteger) columnIndex {
    LOAD_DELEGATE;
    NSTableColumn *column = [_tableColumns objectAtIndex: columnIndex];
    CGFloat oldWidth = [column width], width;

    if ([_delegate respondsToSelector: @selector(tableView:sizeToFitWidthOfColumn:)])
        width = [_delegate tableView: self sizeToFitWidthOfColumn: columnIndex];
    else if ([self _delegateMakesCellViews])
        width = oldWidth; // views have no cell to measure
    else
        width = [self _naturalWidthOfColumn: column];

    [column setWidth: width];
    [self tile];
    [self _noteColumn: column didResizeFromWidth: oldWidth];
}

- (void) _tightenUpColumn: (NSTableColumn *) column {
    [column setMinWidth: [self _naturalWidthOfColumn: column]];
}

// Resizes the columns by the same amount so that they fit the clip view's
// width, as AppKit documents (macOS 10.14.4 gives the points left over to the
// first columns).
- (void) sizeToFit {
    if ([[self superview] isKindOfClass: [NSClipView class]])
        [self _resizeColumns: [self _shownTableColumns]
                 uniformlyBy: [[self superview] bounds].size.width - [self _displayWidthOfColumns]];
    [self tile];
}

// For subclasses: every drag is allowed here, as documented.
- (BOOL) canDragRowsWithIndexes: (NSIndexSet *) indexes atPoint: (NSPoint) point {
    return YES;
}

- (NSImage *) dragImageForRows: (NSArray *) rows event: (NSEvent *) event dragImageOffset: (NSPoint *) offset {
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    for (NSNumber *row in rows)
        if ([row integerValue] >= 0)
            [indexes addIndex: [row unsignedIntegerValue]];
    return [self dragImageForRowsWithIndexes: indexes tableColumns: [self tableColumns] event: event offset: offset];
}

- (NSImage *) dragImageForRowsWithIndexes: (NSIndexSet *) rows tableColumns: (NSArray *) columns
                                   event: (NSEvent *) event offset: (NSPoint *) offset {
    if (offset != NULL)
        *offset = NSZeroPoint;
    NSMutableArray *images = [NSMutableArray array];
    NSMutableArray *frames = [NSMutableArray array];
    NSRect extent = NSZeroRect;
    NSInteger count = [self numberOfRows];
    for (NSUInteger row = [rows firstIndex]; row != NSNotFound && row < (NSUInteger) count;
         row = [rows indexGreaterThanIndex: row]) {
        NSRect frame = NSZeroRect;
        if ([NS_EXTRA(NSTableView, self)->_hiddenRows containsIndex: row])
            continue;
        if ([columns count] == 0)
            frame = [self rectOfRow: row];
        else
            for (NSTableColumn *column in columns) {
                NSUInteger index = [_tableColumns indexOfObjectIdenticalTo: column];
                if (index != NSNotFound)
                    frame = NSUnionRect(frame, [self frameOfCellAtColumn: index row: row]);
            }
        NSImage *image = NSDraggingImageOfViewRect(self, frame);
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
    for (NSUInteger index = 0; index < [images count]; index++) {
        NSRect frame = [[frames objectAtIndex: index] rectValue];
        frame.origin = NSMakePoint(NSMinX(frame) - NSMinX(extent), NSMaxY(extent) - NSMaxY(frame));
        [[images objectAtIndex: index] drawInRect: frame fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1];
    }
    [image unlockFocus];
    if (offset != NULL && event != nil) {
        NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
        // measured upwards, in spite of the flipped view: observed on macOS 10.14.4 and 26.7.3
        *offset = NSMakePoint(NSMidX(extent) - point.x, point.y - NSMidY(extent));
    }
    return image;
}

- (void) setDraggingSourceOperationMask: (NSDragOperation) mask
                               forLocal: (BOOL) isLocal
{
    if (isLocal)
        NS_EXTRA(NSTableView, self)->_draggingSourceMaskLocal = mask;
    else
        NS_EXTRA(NSTableView, self)->_draggingSourceMaskNonLocal = mask;
}

- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL) isLocal {
    return isLocal ? NS_EXTRA(NSTableView, self)->_draggingSourceMaskLocal : NS_EXTRA(NSTableView, self)->_draggingSourceMaskNonLocal;
}

#pragma mark Dragging source

// The data source can give the rows to drag: as pasteboard writers, which come first, or onto a pasteboard
- (BOOL) _dataSourceHasPasteboardWriters {
    LOAD_DATA_SOURCE;
    return [_dataSource respondsToSelector: @selector(tableView:pasteboardWriterForRow:)];
}

- (BOOL) _dataSourceWritesRows {
    LOAD_DATA_SOURCE;
    return [self _dataSourceHasPasteboardWriters] ||
           [_dataSource respondsToSelector: @selector(tableView:writeRowsWithIndexes:toPasteboard:)];
}

- (id<NSPasteboardWriting>) _pasteboardWriterForRow: (NSInteger) row {
    LOAD_DATA_SOURCE;
    return [_dataSource tableView: self pasteboardWriterForRow: row];
}

- (NSDragOperation) draggingSession: (NSDraggingSession *) session
    sourceOperationMaskForDraggingContext: (NSDraggingContext) context
{
    return [self draggingSourceOperationMaskForLocal: context == NSDraggingContextWithinApplication];
}

- (void) draggingSession: (NSDraggingSession *) session willBeginAtPoint: (NSPoint) screenPoint {
    LOAD_DATA_SOURCE;
    NSIndexSet *rows = NS_EXTRA(NSTableView, self)->_draggedRows ?: [NSIndexSet indexSet];
    if ([_dataSource respondsToSelector: @selector(tableView:draggingSession:willBeginAtPoint:forRowIndexes:)])
        [_dataSource tableView: self draggingSession: session willBeginAtPoint: screenPoint forRowIndexes: rows];
}

- (void) draggingSession: (NSDraggingSession *) session
            endedAtPoint: (NSPoint) screenPoint
               operation: (NSDragOperation) operation
{
    LOAD_DATA_SOURCE;
    if ([_dataSource respondsToSelector: @selector(tableView:draggingSession:endedAtPoint:operation:)])
        [_dataSource tableView: self draggingSession: session endedAtPoint: screenPoint operation: operation];
    [NS_EXTRA(NSTableView, self)->_draggedRows release];
    NS_EXTRA(NSTableView, self)->_draggedRows = nil;
}

#pragma mark Drop target

- (NSInteger) _getDraggedRowForPoint: (NSPoint) dragPoint {
    NSInteger draggedRow = [self rowAtPoint: dragPoint];
    if (-1 == draggedRow) {
        if (dragPoint.y >= [self rectOfRow: [self numberOfRows] - 1].origin.y) {
            draggedRow = [self numberOfRows];
        }
    }
    return draggedRow;
}

- (NSInteger) _getDraggedRow: (id<NSDraggingInfo>) info {
    return [self _getDraggedRowForPoint: [self convertPoint: [info draggingLocation]
                                                   fromView: nil]];
}

- (void) setDropRow: (NSInteger) row dropOperation: (NSTableViewDropOperation) operation {
    NS_EXTRA(NSTableView, self)->_draggingRow = row;
    NS_EXTRA(NSTableView, self)->_draggingOperation = operation;
}

// The table proposes the drop under the pointer: on the row when the pointer is in the middle of it, above
// the row or above the next one when it is near the top or bottom edge, above the end of the table when the
// pointer is below the last row. The data source may retarget it with -setDropRow:dropOperation: from
// validateDrop. The target left in the table afterwards is what acceptDrop receives.
// Observed by black-box test on macOS 26.7.3 and 10.14.4 (pointer at 2%, 10%, 25%, 40%..75%, 90% and 98% of a
// row's height: above, above, on, on, on, next row above, next row above); the edge zones are of a fifth of the
// row's height here, the observed boundaries lie between 10% and 25% and between 75% and 90%.
// Test: appkit-table-set-drop-row.m, appkit-tableview-drag.m
- (void) _proposeDropForPoint: (NSPoint) point {
    NSInteger row = [self rowAtPoint: point];
    NSTableViewDropOperation operation = NSTableViewDropAbove;

    if (row < 0) {
        row = [self _getDraggedRowForPoint: point];
    } else {
        NSRect rect = [self rectOfRow: row];
        CGFloat fraction = NSHeight(rect) > 0 ? (point.y - NSMinY(rect)) / NSHeight(rect) : 0.5;

        if (![self isFlipped])
            fraction = 1.0 - fraction;
        if (fraction > 0.8)
            row++;
        else if (fraction >= 0.2)
            operation = NSTableViewDropOn;
    }
    [self setDropRow: row dropOperation: operation];
}

// The data source's side of a drop. NSOutlineView overrides these to ask its data source about items.
- (BOOL) _dataSourceValidatesDrops {
    LOAD_DATA_SOURCE;
    return [_dataSource respondsToSelector: @selector(tableView:validateDrop:proposedRow:proposedDropOperation:)];
}

- (NSDragOperation) _dataSourceValidateDrop: (id<NSDraggingInfo>) info {
    LOAD_DATA_SOURCE;
    return [_dataSource tableView: self
                     validateDrop: info
                      proposedRow: NS_EXTRA(NSTableView, self)->_draggingRow
            proposedDropOperation: NS_EXTRA(NSTableView, self)->_draggingOperation];
}

- (BOOL) _dataSourceAcceptDrop: (id<NSDraggingInfo>) info {
    LOAD_DATA_SOURCE;
    if (![_dataSource respondsToSelector: @selector(tableView:acceptDrop:row:dropOperation:)])
        return NO;
    return [_dataSource tableView: self
                       acceptDrop: info
                              row: NS_EXTRA(NSTableView, self)->_draggingRow
                    dropOperation: NS_EXTRA(NSTableView, self)->_draggingOperation];
}

// A drop forced on a table whose data source validates no drops
- (BOOL) _dataSourceAcceptUnvalidatedDrop: (id<NSDraggingInfo>) info {
    LOAD_DATA_SOURCE;
    // QUIRK: a drop that reaches a table whose data source implements no validateDrop (the drag itself
    // was refused, so this is only a drop forced on the table) still goes to acceptDrop, with the
    // target row -2 and NSTableViewDropOn; a data source without acceptDrop is not asked.
    // Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2), identical on both.
    // Test: appkit-table-set-drop-row.m, test_quirk_drop_without_validate_drop
    if (![_dataSource respondsToSelector: @selector(tableView:acceptDrop:row:dropOperation:)])
        return NO;
    return [_dataSource tableView: self acceptDrop: info row: -2 dropOperation: NSTableViewDropOn];
}

// The row the drop feedback goes with (-1: the whole table), and whether the drop is on it rather than above it
- (NSInteger) _dropIndicatorRow {
    return NS_EXTRA(NSTableView, self)->_draggingRow;
}

- (BOOL) _dropIndicatorIsOn {
    return NS_EXTRA(NSTableView, self)->_draggingOperation == NSTableViewDropOn;
}

- (void) _showDropTarget: (BOOL) shown {
    NS_EXTRA(NSTableView, self)->_draggingTargetShown = shown;
    [self display];
}

- (NSDragOperation) _validateDraggedRow: (id<NSDraggingInfo>) info {
    NSDragOperation result = NSDragOperationNone;

    [self _proposeDropForPoint: [self convertPoint: [info draggingLocation] fromView: nil]];

    // A data source without validateDrop refuses the drag (nothing is proposed to it).
    if ([self _dataSourceValidatesDrops])
        result = [self _dataSourceValidateDrop: info];

    NS_EXTRA(NSTableView, self)->_draggingTargetKnown = result != NSDragOperationNone;
    [self _showDropTarget: result != NSDragOperationNone];
    return result;
}

- (BOOL) _draggingPasteboardHasDraggedType: (id<NSDraggingInfo>) sender {
    for (NSString *type in [self _draggedTypes])
        if ([[[sender draggingPasteboard] types] containsObject: type])
            return YES;
    return NO;
}

- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) sender {
    if ([self _draggingPasteboardHasDraggedType: sender])
        return [self _validateDraggedRow: sender];
    return NSDragOperationNone;
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) sender {
    if ([self _draggingPasteboardHasDraggedType: sender])
        return [self _validateDraggedRow: sender];
    return NSDragOperationNone;
}

- (void) draggingExited: (id<NSDraggingInfo>) sender {
    NS_EXTRA(NSTableView, self)->_draggingTargetKnown = NO;
    [self _showDropTarget: NO];
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>) sender {
    [self _showDropTarget: NO];
    return YES;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    if (![self _dataSourceValidatesDrops]) {
        NS_EXTRA(NSTableView, self)->_draggingTargetKnown = NO;
        return [self _dataSourceAcceptUnvalidatedDrop: sender];
    }

    if (!NS_EXTRA(NSTableView, self)->_draggingTargetKnown) {
        // Dropped without a preceding validation: validate now; the outline this draws is cleared again at once
        BOOL refused = [self _validateDraggedRow: sender] == NSDragOperationNone;

        [self _showDropTarget: NO];
        if (refused)
            return NO;
    }

    NS_EXTRA(NSTableView, self)->_draggingTargetKnown = NO;
    return [self _dataSourceAcceptDrop: sender];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ %p tableColumns: %@>",
                                       [self class], self, _tableColumns];
}

// QUIRK: the arrow keys start at -selectedRow, wherever the other selected rows are, and at the first or last row of the table if
// none is selected. With the Shift key they extend the selection by a row, from where the last extension started if -selectedRow
// is in it. They step over rows the delegate refuses. An extension that adds a row goes on to the end of the selected rows that
// follow it directly; on a row that was selected already it stops there. Not documented.
// Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-table-selected-row.m
- (void) _moveUp: (BOOL) up extend: (BOOL) extend {
    // The delegate may change the selection.
    NSIndexSet *selected = [[NS_EXTRA(NSTableView, self)->_selectedRowIndexes retain] autorelease];
    NSInteger numberOfRows = [self numberOfRows];
    NSInteger selectedRow = [self selectedRow], step = up ? -1 : 1;
    NSInteger rowToSelect = selectedRow >= 0 ? selectedRow + step : up ? numberOfRows - 1 : 0;

    if (extend && selectedRow >= 0 && [self allowsMultipleSelection]) {
        if (![self delegateSelectionShouldChange])
            return;
        while (rowToSelect >= 0 && rowToSelect < numberOfRows &&
               [[self _delegateFilteredSelection: [NSIndexSet indexSetWithIndex: rowToSelect]] count] == 0)
            rowToSelect += step;
        if (rowToSelect >= 0 && rowToSelect < numberOfRows)
            [self _moveExtensionFromRow: selectedRow toRow: rowToSelect step: step];
        return;
    }
    rowToSelect = MAX(MIN(rowToSelect, numberOfRows - 1), 0);

    // Rows the delegate refuses are stepped over when moving without extending, and so are hidden rows
    while (rowToSelect >= 0 && rowToSelect < numberOfRows) {
        if ([NS_EXTRA(NSTableView, self)->_hiddenRows containsIndex: rowToSelect]) {
            rowToSelect += step;
            continue;
        }

        NSIndexSet *proposed = [NSIndexSet indexSetWithIndex: rowToSelect];

        if (![self delegateSelectionShouldChange])
            return;

        NSIndexSet *result = [self _delegateFilteredSelection: proposed];

        if ([result count] == 0) {
            rowToSelect += up ? -1 : 1;
            continue;
        }
        if ([result containsIndex: rowToSelect])
            [self _setLastSelectedRow: rowToSelect];
        if (![result isEqualToIndexSet: selected])
            [self selectRowIndexes: result byExtendingSelection: NO];
        [self scrollRowToVisible: rowToSelect];
        break;
    }
}

- (void) _moveExtensionFromRow: (NSInteger) selectedRow toRow: (NSInteger) row step: (NSInteger) step {
    NSIndexSet *selected = [self selectedRowIndexes];
    NSInteger anchor = NS_EXTRA(NSTableView, self)->_keyAnchor, end = NS_EXTRA(NSTableView, self)->_keyEnd;

    if (![selected containsIndex: anchor] || selectedRow < MIN(anchor, end) || selectedRow > MAX(anchor, end))
        anchor = end = selectedRow;
    if ((row - anchor) * step > 0 && ![selected containsIndex: row])
        row = [self _lastRowFollowing: row step: step];

    NSMutableIndexSet *rows = [[selected mutableCopy] autorelease];

    [rows removeIndexesInRange: NSMakeRange(MIN(anchor, end), ABS(anchor - end) + 1)];
    [rows addIndexesInRange: NSMakeRange(MIN(anchor, row), ABS(anchor - row) + 1)];
    [self _userSelectRowIndexes: rows byExtendingSelection: NO lastRow: row];
    if (![self isRowSelected: row])
        return; // GUESS: a refused extension is not remembered
    NS_EXTRA(NSTableView, self)->_keyAnchor = anchor;
    NS_EXTRA(NSTableView, self)->_keyEnd = NS_EXTRA(NSTableView, self)->_shiftEnd = row;
    [self scrollRowToVisible: row];
}

- (void) _resetTypeSelect {
    [NS_EXTRA(NSTableView, self)->_typeSelectString release];
    NS_EXTRA(NSTableView, self)->_typeSelectString = nil;
}

- (NSString *) _typeSelectStringForColumn: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:typeSelectStringForTableColumn:row:)])
        return [_delegate tableView: self typeSelectStringForTableColumn: column row: row];

    id value = [self dataSourceObjectValueForTableColumn: column row: row];

    if ([value isKindOfClass: [NSAttributedString class]])
        return [value string];
    return [value isKindOfClass: [NSString class]] ? value : nil;
}

- (BOOL) _shouldTypeSelectForEvent: (NSEvent *) event withCurrentSearchString: (NSString *) search {
    LOAD_DELEGATE;
    return ![_delegate respondsToSelector: @selector(tableView:shouldTypeSelectForEvent:withCurrentSearchString:)] ||
        [_delegate tableView: self shouldTypeSelectForEvent: event withCurrentSearchString: search];
}

- (NSInteger) _typeSelectMatchFromRow: (NSInteger) startRow toRow: (NSInteger) endRow forString: (NSString *) search {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:nextTypeSelectMatchFromRow:toRow:forString:)])
        return [_delegate tableView: self nextTypeSelectMatchFromRow: startRow toRow: endRow forString: search];

    // Include the starting row and wrap so that every visible row can match.
    NSInteger numberOfRows = [self numberOfRows];
    CFLocaleRef locale = CFLocaleCopyCurrent();
    CFStringRef folded = NSTypeSelectCopyFoldedString((CFStringRef) search, locale);
    NSInteger match = -1;
    for (NSInteger i = 0; i < numberOfRows && match < 0; i++) {
        NSInteger row = (startRow + i) % numberOfRows;
        if ([[self _delegateFilteredSelection: [NSIndexSet indexSetWithIndex: row]] count] == 0)
            continue;
        for (NSTableColumn *column in _tableColumns) {
            NSString *text = [self _typeSelectStringForColumn: column row: row];
            if (NSTypeSelectHasPrefix((CFStringRef) text, folded, locale)) {
                match = row;
                break;
            }
        }
    }
    CFRelease(folded);
    CFRelease(locale);
    return match;
}

- (BOOL) _typeSelectEvent: (NSEvent *) event {
    NSInteger numberOfRows = [self numberOfRows];
    if (![self allowsTypeSelect] || _editingCell != nil || numberOfRows == 0)
        return NO;
    NSString *characters = NSTypeSelectCharactersForEvent(event);
    if (characters == nil)
        return NO;

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (!NSTypeSelectCanContinue(NS_EXTRA(NSTableView, self)->_typeSelectTime, now))
        [self _resetTypeSelect];
    NSString *current = [[NS_EXTRA(NSTableView, self)->_typeSelectString retain] autorelease];

    if (![self _shouldTypeSelectForEvent: event withCurrentSearchString: current])
        return NO;

    NSString *search = NSTypeSelectExtend(current, characters);
    NSInteger selectedRow = [self selectedRow];
    NSInteger startRow = 0, endRow = 0;

    if (selectedRow >= 0) {
        // A search that goes on starts at the selected row; a new one after it
        startRow = current != nil ? selectedRow : (selectedRow + 1) % numberOfRows;
        endRow = current != nil ? 0 : selectedRow;
    }

    NSInteger match = [self _typeSelectMatchFromRow: startRow toRow: endRow forString: search];
    if (match >= 0 && match < numberOfRows) {
        [self _resetTypeSelect];
        NS_EXTRA(NSTableView, self)->_typeSelectString = [search copy];
        if ([self delegateSelectionShouldChange]) {
            if ([self _userSelectRowIndexes: [NSIndexSet indexSetWithIndex: match] byExtendingSelection: NO lastRow: match] ||
                [self isRowSelected: match])
                [self scrollRowToVisible: match];
        }
    }
    // A search that finds nothing keeps the text that last matched
    NS_EXTRA(NSTableView, self)->_typeSelectTime = now;
    // QUIRK: a key that finds no row is not used up: it goes on up the responder chain, also in the middle of a search.
    // Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2); Mac OS X 10.14.4 not observed.
    // Test: tests/appkit-table-type-select-passes-keys.m
    return match >= 0 && match < numberOfRows;
}

- (void) keyDown: (NSEvent *) event {
    if ([self _typeSelectEvent: event])
        return;

    NSString *characters = [event charactersIgnoringModifiers];

    if ([characters length] == 1) {
        unichar key = [characters characterAtIndex: 0];

        if (key == NSUpArrowFunctionKey || key == NSDownArrowFunctionKey) {
            [self interpretKeyEvents: [NSArray arrayWithObject: event]];
            return;
        }
    }
    [super keyDown: event];
}

// Cell tool tips: the delegate names the text for the cell under the pointer.
// Every visible cell of a cell-based table gets a tool tip area, which is
// rebuilt when the visible cells change.
- (void) _updateToolTipAreas {
    NSRect visible = NSIntegralRect([self visibleRect]);
    NSRange rows = [self rowsInRect: visible], columns = [self columnsInRect: visible];
    CGFloat widths = 0;

    for (NSTableColumn *column in _tableColumns)
        widths += [column isHidden] ? 0 : [column width];

    NSString *signature = [NSString stringWithFormat: @"%@ %@ %ld %lu %g", NSStringFromRange(rows), NSStringFromRange(columns),
                                                      (long) [self numberOfRows], (unsigned long) [_tableColumns count], widths];

    if ([signature isEqualToString: NS_EXTRA(NSTableView, self)->_toolTipSignature])
        return;
    [NS_EXTRA(NSTableView, self)->_toolTipSignature release];
    NS_EXTRA(NSTableView, self)->_toolTipSignature = [signature copy];

    [self removeAllToolTips];
    for (NSInteger row = rows.location; row < (NSInteger) NSMaxRange(rows); row++)
        for (NSInteger column = columns.location; column < (NSInteger) NSMaxRange(columns); column++)
            [self addToolTipRect: [self frameOfCellAtColumn: column row: row] owner: self userData: NULL];
}

- (NSString *) view: (NSView *) view stringForToolTip: (NSToolTipTag) tag point: (NSPoint) point userData: (void *) data {
    LOAD_DELEGATE;
    NSInteger row = [self rowAtPoint: point], column = [self columnAtPoint: point];

    if (view != self || row < 0 || column < 0 ||
        ![_delegate respondsToSelector: @selector(tableView:toolTipForCell:rect:tableColumn:row:mouseLocation:)] ||
        [self _delegateMakesCellViews])
        return nil;

    NSRect rect = [self frameOfCellAtColumn: column row: row];
    NSTableColumn *tableColumn = [_tableColumns objectAtIndex: column];

    return [_delegate tableView: self
                 toolTipForCell: [self preparedCellAtColumn: column row: row]
                           rect: &rect
                    tableColumn: tableColumn
                            row: row
                  mouseLocation: point];
}

- (void) moveUp: sender {
    [self _moveUp: YES extend: NO];
}

- (void) moveUpAndModifySelection: sender {
    [self _moveUp: YES extend: YES];
}

- (void) moveDown: sender {
    [self _moveUp: NO extend: NO];
}

- (void) moveDownAndModifySelection: sender {
    [self _moveUp: NO extend: YES];
}

- (void) _resizeColumn: (NSTableColumn *) column toWidth: (CGFloat) width {
    NS_EXTRA(NSTableView, self)->_columnSavingSuspensions++;
    [column setWidth: width];
    NS_EXTRA(NSTableView, self)->_columnSavingSuspensions--;
}

- (void) _writePersistentTableColumns {
    NSString *name = NS_EXTRA(NSTableView, self)->_autosaveName;

    if (!NS_EXTRA(NSTableView, self)->_autosaveTableColumns || [name length] == 0 ||
        NS_EXTRA(NSTableView, self)->_columnSavingSuspensions > 0)
        return;

    NSMutableArray *entries = [NSMutableArray array];
    NSMutableArray *unsaved = [NSMutableArray arrayWithArray: _tableColumns];

    for (NSTableColumn *column in _tableColumns)
        if ([[column identifier] isKindOfClass: [NSString class]])
            [entries addObject: [NSDictionary
                    dictionaryWithObjectsAndKeys: [column identifier], @"identifier",
                                                  [NSNumber numberWithDouble:
                                                          MAX([column width] - [self _indentationInWidthOfColumn: column],
                                                              [column minWidth])], @"width",
                                                  [NSNumber numberWithBool: [column isHidden]], @"hidden", nil]];

    // A column that is not in the table now (not added yet, or removed) keeps its entry and place
    NSArray *old = savedColumns(name);
    NSUInteger i, count = [old count];

    for (i = 0; i < count; i++) {
        NSDictionary *entry = [old objectAtIndex: i];

        if (takeColumn(unsaved, [entry objectForKey: @"identifier"]) == nil)
            [entries insertObject: entry atIndex: MIN(i, [entries count])];
    }

    if ([entries count] > 0)
        [[NSUserDefaults standardUserDefaults] setObject: entries forKey: savedColumnsKey(name)];
}

// An outline view widens its outline column for the expanded levels, which is not saved
- (CGFloat) _indentationInWidthOfColumn: (NSTableColumn *) column {
    return 0;
}

- (void) _readPersistentTableColumns {
    [self _restoreColumnsWithSettingsFor: _tableColumns];
    [self _readPersistentSortDescriptors];
}

// Called for a click on a column header only: a program's own setSortDescriptors: saves nothing, so that the
// order it sets at start, or the empty one of a controller being bound, does not replace the user's
- (void) _writePersistentSortDescriptors {
    NSString *name = NS_EXTRA(NSTableView, self)->_autosaveName;

    if (!NS_EXTRA(NSTableView, self)->_autosaveTableColumns || [name length] == 0)
        return;

    NSMutableArray *entries = [NSMutableArray array];

    // A comparator block has no selector. The orders after one that cannot be saved are dropped with it.
    for (NSSortDescriptor *descriptor in NS_EXTRA(NSTableView, self)->_sortDescriptors) {
        SEL selector = [descriptor selector];
        NSString *known = selector != NULL ? comparisonSelector(NSStringFromSelector(selector)) : nil;

        if (known == nil || [descriptor key] == nil)
            break;
        [entries addObject: [NSDictionary
                dictionaryWithObjectsAndKeys: [descriptor key], @"key",
                                              [NSNumber numberWithBool: [descriptor ascending]], @"ascending",
                                              known, @"selector", nil]];
    }
    if ([entries count] > 0)
        [[NSUserDefaults standardUserDefaults] setObject: entries forKey: savedSortKey(name)];
    else
        [[NSUserDefaults standardUserDefaults] removeObjectForKey: savedSortKey(name)];
}

- (NSArray *) _savedSortDescriptors {
    NSString *name = NS_EXTRA(NSTableView, self)->_autosaveName;

    if (!NS_EXTRA(NSTableView, self)->_autosaveTableColumns || [name length] == 0)
        return nil;

    NSMutableArray *descriptors = [NSMutableArray array];

    for (id entry in [[NSUserDefaults standardUserDefaults] arrayForKey: savedSortKey(name)]) {
        if (![entry isKindOfClass: [NSDictionary class]])
            break;

        id key = [entry objectForKey: @"key"];
        id ascending = [entry objectForKey: @"ascending"];
        NSString *selector = comparisonSelector([entry objectForKey: @"selector"]);

        if (![key isKindOfClass: [NSString class]] || ![ascending isKindOfClass: [NSNumber class]] || selector == nil)
            break;
        [descriptors addObject: [NSSortDescriptor sortDescriptorWithKey: key
                                                              ascending: [ascending boolValue]
                                                               selector: NSSelectorFromString(selector)]];
    }
    return descriptors;
}

- (void) _readPersistentSortDescriptors {
    NSArray *descriptors = [self _savedSortDescriptors];

    if ([descriptors count] == 0)
        return;
    NS_EXTRA(NSTableView, self)->_restoredSortUnannounced = [self dataSource] == nil;
    [self setSortDescriptors: descriptors];
    [_headerView setNeedsDisplay: YES];
}

// The first bind copies the controller's order to the table, so a controller without one gets the saved order first
- (void) _handSavedSortDescriptorsTo: (id) controller {
    NSArray *descriptors = [self _savedSortDescriptors];

    if ([descriptors count] > 0 && [[controller sortDescriptors] count] == 0)
        [controller setSortDescriptors: descriptors];
}

// An application sorts its rows when it hears of the sort order, so a data source set after the restore hears of it too
- (void) _announceRestoredSortDescriptors {
    id dataSource = [self dataSource];

    if (!NS_EXTRA(NSTableView, self)->_restoredSortUnannounced || dataSource == nil)
        return;
    NS_EXTRA(NSTableView, self)->_restoredSortUnannounced = NO;
    if ([dataSource respondsToSelector: @selector(tableView:sortDescriptorsDidChange:)])
        [dataSource tableView: self sortDescriptorsDidChange: [NSArray array]];
    if ([self isKindOfClass: [NSOutlineView class]] &&
        [dataSource respondsToSelector: @selector(outlineView:sortDescriptorsDidChange:)])
        [dataSource outlineView: (NSOutlineView *) self sortDescriptorsDidChange: [NSArray array]];
}

// Puts the columns in the saved order, and gives the saved width and hidden state to the ones in restored
- (void) _restoreColumnsWithSettingsFor: (NSArray *) restored {
    NSString *name = NS_EXTRA(NSTableView, self)->_autosaveName;

    if (!NS_EXTRA(NSTableView, self)->_autosaveTableColumns || [name length] == 0)
        return;

    NSMutableArray *unmatched = [NSMutableArray arrayWithArray: _tableColumns];
    NSMutableArray *matched = [NSMutableArray array];

    NS_EXTRA(NSTableView, self)->_columnSavingSuspensions++;
    for (NSDictionary *entry in savedColumns(name)) {
        NSTableColumn *column = takeColumn(unmatched, [entry objectForKey: @"identifier"]);
        id width = [entry objectForKey: @"width"];
        id hidden = [entry objectForKey: @"hidden"];

        if (column == nil)
            continue;
        [matched addObject: column];
        if ([restored indexOfObjectIdenticalTo: column] == NSNotFound)
            continue;
        // The bounds also reject NaN; -setWidth: applies the column's own limits
        if ([width isKindOfClass: [NSNumber class]] && [width doubleValue] > 0 && [width doubleValue] <= 100000)
            [column setWidth: [width doubleValue] + [self _indentationInWidthOfColumn: column]];
        if ([hidden isKindOfClass: [NSNumber class]])
            [column setHidden: [hidden boolValue]];
    }

    // The saved columns take their saved order in the places they occupy; the others stay where they are
    NSMutableArray *order = [NSMutableArray arrayWithArray: _tableColumns];
    NSUInteger i, next = 0, count = [order count];

    for (i = 0; i < count; i++)
        if ([unmatched indexOfObjectIdenticalTo: [order objectAtIndex: i]] == NSNotFound)
            [order replaceObjectAtIndex: i withObject: [matched objectAtIndex: next++]];
    for (i = 0; i < count; i++)
        [self _moveColumn: [_tableColumns indexOfObjectIdenticalTo: [order objectAtIndex: i]] toColumn: i notify: NO];
    NS_EXTRA(NSTableView, self)->_columnSavingSuspensions--;

    if ([matched count] > 0)
        [self tile];
}

- (void) registerNib: (NSNib *) nib forIdentifier: (NSString *) identifier {
    if (identifier == nil)
        return;
    if (nib != nil)
        [NS_EXTRA(NSTableView, self)->_registeredNibs setObject: nib forKey: identifier];
    else
        [NS_EXTRA(NSTableView, self)->_registeredNibs removeObjectForKey: identifier];
}

- (NSTableColumn *) highlightedTableColumn {
    return NS_EXTRA(NSTableView, self)->_highlightedTableColumn;
}

- (void) setHighlightedTableColumn: (NSTableColumn *) column {
    NS_EXTRA(NSTableView, self)->_highlightedTableColumn = column;
    [_headerView setNeedsDisplay: YES];
}

- (BOOL) verticalMotionCanBeginDrag {
    return !NS_EXTRA(NSTableView, self)->_verticalMotionCannotBeginDrag;
}

- (void) setVerticalMotionCanBeginDrag: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_verticalMotionCannotBeginDrag = !flag;
}

- (BOOL) rowActionsVisible {
    return NS_EXTRA(NSTableView, self)->_rowActionsVisible;
}

- (void) setRowActionsVisible: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_rowActionsVisible = flag;
}

- (BOOL) usesStaticContents {
    return NS_EXTRA(NSTableView, self)->_usesStaticContents;
}

- (void) setUsesStaticContents: (BOOL) flag {
    NS_EXTRA(NSTableView, self)->_usesStaticContents = flag;
}

- (NSTableViewDraggingDestinationFeedbackStyle) draggingDestinationFeedbackStyle {
    return NS_EXTRA(NSTableView, self)->_draggingDestinationFeedbackStyle;
}

- (void) setDraggingDestinationFeedbackStyle: (NSTableViewDraggingDestinationFeedbackStyle) style {
    NS_EXTRA(NSTableView, self)->_draggingDestinationFeedbackStyle = style;
}

// The style in effect: an automatic style resolves the way -style reports it.
- (NSTableViewStyle) effectiveStyle {
    return [self style];
}

// The indicator image is kept per column for the header to show.
- (void) setIndicatorImage: (NSImage *) image inTableColumn: (NSTableColumn *) tableColumn {
    NSValue *key = [NSValue valueWithNonretainedObject: tableColumn];

    if (NS_EXTRA(NSTableView, self)->_indicatorImages == nil)
        NS_EXTRA(NSTableView, self)->_indicatorImages = [[NSMutableDictionary alloc] init];
    if (image != nil)
        [NS_EXTRA(NSTableView, self)->_indicatorImages setObject: image forKey: key];
    else
        [NS_EXTRA(NSTableView, self)->_indicatorImages removeObjectForKey: key];
    [_headerView setNeedsDisplay: YES];
}

- (NSImage *) indicatorImageInTableColumn: (NSTableColumn *) tableColumn {
    return [NS_EXTRA(NSTableView, self)->_indicatorImages objectForKey: [NSValue valueWithNonretainedObject: tableColumn]];
}

// The row (column) of the cell a view belongs to: the view is looked up by
// climbing to the table's direct subview and finding what its frame centre lies in.
- (NSInteger) _cellIndexForView: (NSView *) view row: (BOOL) wantRow {
    // A cell view, or a view in one, is found by its key; a row view by its row
    for (NSView *ancestor = view; ancestor != nil && ancestor != self; ancestor = [ancestor superview]) {
        NSNumber *key = [[NS_EXTRA(NSTableView, self)->_cellViews allKeysForObject: ancestor] firstObject];

        if (key != nil) {
            unsigned long long value = [key unsignedLongLongValue];
            NSInteger column = (NSInteger) (value & 0xFFFFFF);

            if (wantRow)
                return (NSInteger) (value >> 24);
            return column == 0xFFFFFF ? -1 : column;
        }
        key = [[NS_EXTRA(NSTableView, self)->_rowViews allKeysForObject: ancestor] firstObject];
        if (key != nil)
            return wantRow ? [key integerValue] : -1;
    }

    while (view != nil && [view superview] != self)
        view = [view superview];
    if (view == nil)
        return -1;

    NSRect frame = [view frame];
    NSPoint centre = NSMakePoint(NSMidX(frame), NSMidY(frame));

    return wantRow ? [self rowAtPoint: centre] : [self columnAtPoint: centre];
}

- (NSInteger) rowForView: (NSView *) view {
    return [self _cellIndexForView: view row: YES];
}

- (NSInteger) columnForView: (NSView *) view {
    return [self _cellIndexForView: view row: NO];
}

// Group rows come from the delegate (tableView:isGroupRow:) and span all columns.
- (BOOL) _isGroupRow: (NSInteger) row {
    LOAD_DELEGATE;
    return [_delegate respondsToSelector: @selector(tableView:isGroupRow:)] &&
           [_delegate tableView: self isGroupRow: row];
}

// The key of a view in _cellViews: its row and column, a group row's view
// (which has no column) using the all-ones column.
static NSNumber *CellViewKey(NSInteger row, NSInteger column, BOOL group) {
    unsigned long long value = ((unsigned long long) row << 24) | (group ? 0xFFFFFF : ((unsigned long long) column & 0xFFFFFF));

    return [NSNumber numberWithUnsignedLongLong: value];
}

// More than this many waiting views per identifier are let go: a delegate that
// never asks for reused views would otherwise grow the queue on every reload.
#define NSTableViewReuseQueueLimit 128

// Takes a view out of the table. A view with an identifier waits for
// makeViewWithIdentifier:owner: to hand it out again.
- (void) _recycleView: (NSView *) view {
    NSString *identifier = [view identifier];

    [[view retain] autorelease];
    [view removeFromSuperview];
    if (identifier == nil)
        return;

    NSMutableArray *queue = [NS_EXTRA(NSTableView, self)->_reuseQueues objectForKey: identifier];

    if (queue == nil) {
        queue = [NSMutableArray array];
        [NS_EXTRA(NSTableView, self)->_reuseQueues setObject: queue forKey: identifier];
    }
    if ([queue count] < NSTableViewReuseQueueLimit && ![queue containsObject: view])
        [queue addObject: view];
}

- (void) _recycleAllCellViews {
    NSMutableDictionary *views = NS_EXTRA(NSTableView, self)->_cellViews;

    for (NSNumber *key in [views allKeys])
        [self _recycleView: [views objectForKey: key]];
    [views removeAllObjects];
    [self _removeRowViewsOutsideRows: NSMakeRange(0, 0)];
}

- (void) _recycleCellViewsOutsideRows: (NSRange) rows {
    NSMutableDictionary *views = NS_EXTRA(NSTableView, self)->_cellViews;

    for (NSNumber *key in [views allKeys]) {
        NSInteger row = (NSInteger) ([key unsignedLongLongValue] >> 24);

        if (!NSLocationInRange(row, rows)) {
            [self _recycleView: [views objectForKey: key]];
            [views removeObjectForKey: key];
        }
    }
    [self _removeRowViewsOutsideRows: rows];
}

// Row views of rows no longer shown leave the table; the delegate is told.
- (void) _removeRowViewsOutsideRows: (NSRange) rows {
    NSMutableDictionary *rowViews = NS_EXTRA(NSTableView, self)->_rowViews;

    for (NSNumber *key in [rowViews allKeys]) {
        NSInteger row = [key integerValue];

        if (NSLocationInRange(row, rows))
            continue;
        NSTableRowView *rowView = [[[rowViews objectForKey: key] retain] autorelease];

        [rowViews removeObjectForKey: key];
        [rowView removeFromSuperview];
        [self didRemoveRowView: rowView forRow: row];
    }
}

- (NSTableRowView *) _delegateRowViewForRow: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:rowViewForRow:)])
        return [_delegate tableView: self rowViewForRow: row];
    return nil;
}

- (BOOL) _delegateSuppliesRowHeights {
    LOAD_DELEGATE;
    return ![self usesAutomaticRowHeights] && _delegate != nil &&
           [_delegate respondsToSelector: @selector(tableView:heightOfRow:)];
}

- (CGFloat) _delegateHeightOfRow: (NSInteger) row {
    LOAD_DELEGATE;
    return [_delegate tableView: self heightOfRow: row];
}

- (void) didAddRowView: (NSTableRowView *) rowView forRow: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:didAddRowView:forRow:)])
        [_delegate tableView: self didAddRowView: rowView forRow: row];
}

- (void) didRemoveRowView: (NSTableRowView *) rowView forRow: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:didRemoveRowView:forRow:)])
        [_delegate tableView: self didRemoveRowView: rowView forRow: row];
}

// The view of a row of a view-based table, a subview of the table holding the
// row's cell views. A new one comes from the delegate (a plain NSTableRowView
// when it gives none); its cell views are made and placed in it before the
// delegate is told it was added.
- (NSTableRowView *) _rowViewForRow: (NSInteger) row make: (BOOL) make {
    NSNumber *key = [NSNumber numberWithInteger: row];
    NSTableRowView *rowView = [NS_EXTRA(NSTableView, self)->_rowViews objectForKey: key];
    NSRect frame = [self rectOfRow: row];

    if (rowView != nil) {
        if (!NSEqualRects([rowView frame], frame))
            [rowView setFrame: frame];
        if ([rowView superview] != self)
            [self addSubview: rowView];
        return rowView;
    }
    if (!make)
        return nil;

    rowView = [self _delegateRowViewForRow: row];
    BOOL delegateProvided = (rowView != nil);
    if (rowView == nil)
        rowView = [[[NSTableRowView alloc] initWithFrame: frame] autorelease];
    [rowView setFrame: frame];
    [rowView setGroupRowStyle: [self _isGroupRow: row]];
    if (!delegateProvided || [rowView selectionHighlightStyle] == NSTableViewSelectionHighlightStyleRegular)
        [rowView setSelectionHighlightStyle: [self selectionHighlightStyle]];
    [rowView setEmphasized: [self _selectionIsEmphasized]];
    [rowView setSelected: [self isRowSelected: row]];
    [NS_EXTRA(NSTableView, self)->_rowViews setObject: rowView forKey: key];
    [self addSubview: rowView];

    if ([self _isGroupRow: row]) {
        [self _cellViewAtColumn: 0 row: row make: YES];
    } else {
        NSInteger column, count = [_tableColumns count];

        for (column = 0; column < count; column++)
            if (![[_tableColumns objectAtIndex: column] isHidden])
                [self _cellViewAtColumn: column row: row make: YES];
    }
    [self didAddRowView: rowView forRow: row];
    return rowView;
}

// A view the table just put in its row view is drawn again with the content its delegate gave it: this view and the
// ones in it, a reused one included (it kept what it was last drawn with), need display, so that they are sent
// -viewWillDraw, the display cycle's hook for placing content, before they are drawn.
static void markSubtreeNeedsDisplay(NSView *view) {
    [view setNeedsDisplay: YES];
    for (NSView *subview in [view subviews])
        markSubtreeNeedsDisplay(subview);
}

// The row view of a row, with its cell views in place; make asks for the ones the row is missing
- (NSTableRowView *) _viewsOfRow: (NSInteger) row make: (BOOL) make {
    NSTableRowView *rowView = [self _rowViewForRow: row make: YES];
    BOOL group = [self _isGroupRow: row];

    for (NSInteger column = 0; column < (group ? 1 : (NSInteger) [_tableColumns count]); column++)
        if (group || ![[_tableColumns objectAtIndex: column] isHidden])
            [self _cellViewAtColumn: column row: row make: make];
    return rowView;
}

// NSView documents that in response to a display method the view recurses down the view hierarchy sending -viewWillDraw
// to the views involved, and that a subclass can use it to move or resize views ("or take other actions that can best be
// deferred until they are required for drawing"). A cell view that places its label there, from the frame it was made
// with, has to be sent it before its first drawing. -drawRow:clipRect: makes the views a row is still missing (-display
// and -cacheDisplayInRect:toBitmapImageRep: send no -viewWillDraw) and sends the row view -viewWillDraw when it needs
// display; it passes it on to the cell views.
// Test: tests/appkit-outline-view-label-subview.m
- (void) _viewWillDrawViewsOfRow: (NSInteger) row {
    NSTableRowView *made = [NS_EXTRA(NSTableView, self)->_rowViews objectForKey: [NSNumber numberWithInteger: row]];
    int state = made != nil ? rowState(made) : rowAsDrawn;
    // not asked again for a cell view the delegate just answered nil for
    NSTableRowView *rowView = [self _viewsOfRow: row make: state == rowAsDrawn || state == rowCellsReloaded];

    setRowState(rowView, rowAsDrawn);
    if (state != rowSentWillDraw && [rowView needsDisplay])
        [rowView viewWillDraw];
}

static BOOL subtreeNeedsLayout(NSView *view) {
    if ([view needsLayout])
        return YES;
    for (NSView *subview in [view subviews])
        if (subtreeNeedsLayout(subview))
            return YES;
    return NO;
}

// Whether a row has a view to make, resize or lay out. It is asked at every redraw, so it does not take the row's
// rectangle, which costs a walk over the rows above.
- (BOOL) _rowNeedsLayout: (NSInteger) row {
    // not through -_rowViewForRow:make:, which walks the rows and resizes the view
    NSTableRowView *rowView = [NS_EXTRA(NSTableView, self)->_rowViews objectForKey: [NSNumber numberWithInteger: row]];

    // A cell view the delegate answers nil for is not missing: only a reload makes a row ask again
    return rowView == nil || rowState(rowView) == rowCellsReloaded ||
           NSHeight([rowView frame]) != rowHeightAtIndex(self, row) + _intercellSpacing.height ||
           NSWidth([rowView frame]) != [self _widthOfRows] || subtreeNeedsLayout(rowView);
}

// The window's layout pass is over when the table draws, so the rows it shows are made and laid out before that, from
// -viewWillDraw (the clip view's too, as a scroll marks only that one): -drawRect: then sees what a cell view's -layout
// changed (row heights, a reload). That can leave rows to do, so this repeats, a bounded number of times for a -layout
// that changes the table every time.
// Test: tests/appkit-table-cell-layout-before-drawing.m
- (void) _layoutViewsOfVisibleRows {
    static const int kMaxPasses = 4;

    if (![self _delegateMakesCellViews])
        return;
    for (int pass = 0; pass < kMaxPasses; pass++) {
        NSRange rows = [self rowsInRect: NSIntegralRect([self visibleRect])];
        BOOL worked = NO;

        for (NSUInteger row = rows.location; row < NSMaxRange(rows) && (NSInteger) row < [self numberOfRows]; row++) {
            if ([NS_EXTRA(NSTableView, self)->_hiddenRows containsIndex: row] || ![self _rowNeedsLayout: row])
                continue;
            NSTableRowView *old = [NS_EXTRA(NSTableView, self)->_rowViews
                    objectForKey: [NSNumber numberWithUnsignedInteger: row]];
            // a new row view asks for its cell views as it is made
            BOOL ask = old != nil && (rowState(old) == rowAsDrawn || rowState(old) == rowCellsReloaded);
            // retained: an application's -layout may reload the table, which lets go of the row view
            NSTableRowView *rowView = [[[self _viewsOfRow: row make: ask] retain] autorelease];

            setRowState(rowView, rowMadeAhead);
            [rowView layoutSubtreeIfNeeded];
            worked = YES;
        }
        if (!worked)
            break;
    }
}

- (void) viewWillDraw {
    [self _layoutViewsOfVisibleRows];
    [super viewWillDraw];
}

// The view shown at a cell. It is asked of the delegate once, when the cell
// becomes visible or is reloaded, and kept in the table until then.
- (NSView *) _cellViewAtColumn: (NSInteger) column row: (NSInteger) row make: (BOOL) make {
    BOOL group = [self _isGroupRow: row];
    NSNumber *key = CellViewKey(row, column, group);
    NSView *view = [NS_EXTRA(NSTableView, self)->_cellViews objectForKey: key];
    NSTableRowView *rowView = [self _rowViewForRow: row make: make];

    // Making the row view made its cell views
    if (view == nil)
        view = [NS_EXTRA(NSTableView, self)->_cellViews objectForKey: key];
    // The frame is set once, in the coordinates of the view's superview: setting the table's
    // coordinates first and the row view's after would report two frame changes (and move a
    // layer-backed view through the table's coordinates) on every drawing pass.
    BOOL madeView = NO;

    if (view == nil && make) {
        view = group ? [self _delegateCellViewForTableColumn: nil row: row]
                     : [self _delegateCellViewForTableColumn: [_tableColumns objectAtIndex: column] row: row];
        madeView = view != nil;
    }
    if (view != nil) {
        NSRect frame = [self frameOfCellAtColumn: column row: row];

        if (group) {
            // A group row's view spans the whole row, less the spacing above and below it
            frame = [self rectOfRow: row];
            frame.origin.y += floor(_intercellSpacing.height / 2);
            frame.size.height -= _intercellSpacing.height;
        }

        if (rowView != nil) {
            // The row view holds the cell views, in its own coordinates
            NSRect rowRect = [rowView frame];

            frame.origin.x -= NSMinX(rowRect);
            frame.origin.y -= NSMinY(rowRect);
        }
        if (!NSEqualRects([view frame], frame))
            [view setFrame: frame];
        if (madeView) {
            [NS_EXTRA(NSTableView, self)->_cellViews setObject: view forKey: key];
            markSubtreeNeedsDisplay(view);
            [rowView setNeedsDisplay: YES];
            [self _setObjectValueOfCellView: view
                                     column: group ? nil : [_tableColumns objectAtIndex: column]
                                        row: row];
        }
        if (rowView != nil) {
            if ([view superview] != rowView)
                [rowView addSubview: view];
        } else if ([view superview] != self)
            [self addSubview: view];
    }
    return view;
}

// Whether the table is view-based: its delegate makes the cell views, or it
// uses archived/registered cell-view nibs with a content binding (Cocoa
// bindings view-based NSTableView). An outline view asks its delegate with
// the outline view methods instead.
- (BOOL) _delegateMakesCellViews {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:viewForTableColumn:row:)])
        return YES;
    return [NS_EXTRA(NSTableView, self)->_registeredNibs count] > 0 &&
           [self _binderForBinding: @"content"] != nil;
}

- (NSView *) _delegateCellViewForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:viewForTableColumn:row:)])
        return [_delegate tableView: self viewForTableColumn: column row: row];
    NSString *identifier = [column identifier];
    if (identifier != nil)
        return [self makeViewWithIdentifier: identifier owner: _delegate ?: self];
    return nil;
}

// A cell-based table draws, edits and measures the cell the delegate gives for a column and row
// (tableView:dataCellForTableColumn:row:), else the column's data cell. Documented in NSTableViewDelegate.
// Test: tests/appkit-table-delegate-data-cell.m
- (NSCell *) _delegateDataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DELEGATE;
    if (![_delegate respondsToSelector: @selector(tableView:dataCellForTableColumn:row:)])
        return nil;
    return [_delegate tableView: self dataCellForTableColumn: column row: row];
}

- (NSCell *) _dataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row fromDelegate: (BOOL *) fromDelegate {
    NSCell *cell = [self _delegateDataCellForTableColumn: column row: row];

    if (fromDelegate != NULL)
        *fromDelegate = cell != nil;
    return cell != nil ? cell : [column dataCellForRow: row];
}

// A cell-based table draws a row by first asking its delegate for a cell that fills the whole row, a group cell:
// tableView:dataCellForTableColumn:row: with no column. A delegate that gives no cell is asked once for each
// column, as _dataCellForTableColumn:row:fromDelegate: does. Documented in NSTableViewDelegate, which also says the
// data source and the delegate's other methods then get the nil column. Black-box observation on macOS 26.1 (a probe
// of the public API; tests/appkit-table-group-data-cell.m): every row is asked, with or without tableView:isGroupRow:, before any
// of its columns; the data source is asked for the value with the nil column, then willDisplayCell is sent with it;
// the cell is drawn in the union of the frames of the row's cells (frameOfCellAtColumn:row: of the shown
// columns, so an outline view's indentation is in it). Editing a group cell is not supported.
- (BOOL) _drawGroupDataCellAtRow: (NSInteger) row {
    NSCell *cell = [self _delegateDataCellForTableColumn: nil row: row];

    if (cell == nil)
        return NO;

    [cell setControlView: self];
    [self _setObjectValueOfDataCell: cell column: nil row: row];
    [self _setTextColorOfDataCell: cell selected: [self isRowSelected: row]];
    [self _willDisplayCell: cell forTableColumn: nil row: row];

    NSRect frame = NSZeroRect;
    BOOL haveFrame = NO;
    NSInteger column, count = [_tableColumns count];

    // The frame of a column's cell without the intercell spacing around it, as the column occupies the row (the
    // rectangle of the column, with an outline view's indentation taken from the cell frame). macOS 10.14.4 draws
    // the group cell across these, from the first column's edge to the last one's; macOS 26.7.3 draws it in the
    // cell frames themselves, which differs by the spacing (0 to 10 points, the default is 3) at both ends.
    // Where they differ Mojave's wider frame is used (tier 2, black-box probe with spacings 0, 3 and 10).
    NSSize spacing = [self intercellSpacing];

    for (column = 0; column < count; column++) {
        NSRect cellFrame = [self frameOfCellAtColumn: column row: row];

        if (NSIsEmptyRect(cellFrame))
            continue; // a hidden column
        cellFrame.origin.x -= floor(spacing.width / 2);
        cellFrame.size.width += spacing.width;
        frame = haveFrame ? NSUnionRect(frame, cellFrame) : cellFrame;
        haveFrame = YES;
    }
    if (!haveFrame)
        return YES;

    [NSGraphicsContext saveGraphicsState];
    NSRectClip(frame);
    [cell drawWithFrame: frame inView: self];
    [NSGraphicsContext restoreGraphicsState];
    return YES;
}

- (void) _willDisplayCell: (NSCell *) cell forTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(tableView:willDisplayCell:forTableColumn:row:)])
        [_delegate tableView: self willDisplayCell: cell forTableColumn: column row: row];
}

// Gives a cell, the delegate's or the column's, the value for its row; with no value method and no bound value that
// is nil, so the cell is emptied (observed on macOS 26.7.3 and Mac OS X 10.14.4 for both kinds of cell).
- (void) _setObjectValueOfDataCell: (NSCell *) cell column: (NSTableColumn *) column row: (NSInteger) row {
    id value = [self dataSourceObjectValueForTableColumn: column row: row];

    [cell setObjectValue: value];
}

// A view-based table gives a new cell view the object value the data source
// has for its cell, after the delegate made the view (a group row's view gets
// the value for no column), when the view takes one (NSTableCellView does) and
// the data source implements tableView:objectValueForTableColumn:row:.
// Bindings in the cell view, such as a text field bound to objectValue, show
// that value. Documented for NSTableViewDataSource; the order and the nil
// column of a group row are black-box observations on macOS 10.14.4 and
// 26.7.3. Test: tests/appkit-table-cell-view-object-value.m
- (void) _setObjectValueOfCellView: (NSView *) view column: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DATA_SOURCE;
    if (![view respondsToSelector: @selector(setObjectValue:)])
        return;
    if ([_dataSource respondsToSelector: @selector(tableView:objectValueForTableColumn:row:)]) {
        [(id) view setObjectValue: [_dataSource tableView: self objectValueForTableColumn: column row: row]];
        return;
    }
    id binder = [self _binderForBinding: @"content"];
    if (binder != nil) {
        id content = [[binder destination] valueForKeyPath: [binder valueForKey: @"keyPath"]];
        if ([content isKindOfClass: [NSArray class]] && row >= 0 && row < (NSInteger) [content count])
            [(id) view setObjectValue: [content objectAtIndex: row]];
    }
}

- (NSView *) viewAtColumn: (NSInteger) column row: (NSInteger) row makeIfNecessary: (BOOL) makeIfNecessary {
    if (![self _delegateMakesCellViews])
        return nil;

    // Bad indexes raise as on macOS: a row beyond the table is an NSTableViewException, a
    // column beyond the columns an NSInternalInconsistencyException. A negative column
    // gives nil here (macOS returns a view for -1, apparently the row's own).
    if (row < 0 || row >= [self numberOfRows])
        [NSException raise: @"NSTableViewException"
                    format: @"Row index %ld out of row range (numberOfRows: %ld) for %@", (long) row, (long) [self numberOfRows], self];
    if (column >= (NSInteger) [_tableColumns count])
        [NSException raise: NSInternalInconsistencyException
                    format: @"Invalid parameter not satisfying: column >= 0 && column < _columnCount"];
    if (column < 0)
        return nil;

    // A group row has its view in the first column only
    if (column != 0 && [self _isGroupRow: row])
        return nil;
    return [self _cellViewAtColumn: column row: row make: makeIfNecessary];
}

// The view of a row of a view-based table: the one shown, else (makeIfNecessary)
// a new one with its cell views. A row beyond the table raises, as on macOS
// 10.14.4 and 26.7.3. Test: tests/appkit-table-row-views.m
- (NSTableRowView *) rowViewAtRow: (NSInteger) row makeIfNecessary: (BOOL) makeIfNecessary {
    if (row < 0 || row >= [self numberOfRows])
        [NSException raise: @"NSTableViewException"
                    format: @"Row index %ld out of row range (numberOfRows: %ld) for %@", (long) row, (long) [self numberOfRows], self];
    if (![self _delegateMakesCellViews])
        return nil;
    return [self _rowViewForRow: row make: makeIfNecessary];
}

#if __BLOCKS__
- (void) enumerateAvailableRowViewsUsingBlock: (void (NS_NOESCAPE ^)(__kindof NSTableRowView *rowView, NSInteger row)) handler {
    NSMutableDictionary *rowViews = NS_EXTRA(NSTableView, self)->_rowViews;
    NSArray *keys = [[rowViews allKeys] sortedArrayUsingSelector: @selector(compare:)];

    for (NSNumber *key in keys) {
        NSTableRowView *rowView = [rowViews objectForKey: key];

        if (rowView != nil)
            handler(rowView, [key integerValue]);
    }
}
#endif /* __BLOCKS__ */

// Hands out a view for the identifier: one that left the table earlier, else
// one made from the nib registered for the identifier, else nil. The caller
// owns the placement; the table keeps track of the view once it is returned
// from tableView:viewForTableColumn:row:. A view that is handed out again is sent
// prepareForReuse, as the documentation of NSView says (test: tests/appkit-table-view-reuse.m).
// QUIRK: it is sent here, as the view is handed out, and not when the view leaves the table. Not documented. Evidence:
// black-box observation on macOS 26.7.3 and 10.14.4 (tier 2). Test: tests/appkit-table-view-reuse.m
- (NSView *) makeViewWithIdentifier: (NSString *) identifier owner: (id) owner {
    if (identifier == nil)
        return nil;

    NSMutableArray *queue = [NS_EXTRA(NSTableView, self)->_reuseQueues objectForKey: identifier];

    if ([queue count] > 0) {
        NSView *view = [[[queue lastObject] retain] autorelease];

        [queue removeLastObject];
        [view prepareForReuse];
        return view;
    }

    NSNib *nib = [NS_EXTRA(NSTableView, self)->_registeredNibs objectForKey: identifier];
    NSArray *topLevelObjects = nil;

    if (nib == nil || ![nib instantiateWithOwner: owner topLevelObjects: &topLevelObjects])
        return nil;

    for (id object in topLevelObjects) {
        if ([object isKindOfClass: [NSView class]]) {
            if ([object identifier] == nil)
                [object setIdentifier: identifier];
            return object;
        }
    }
    return nil;
}

@end

@implementation NSTableView (NSTableViewSwiftUISupport)

static NSTableViewEffectiveStyle tableEffectiveStyleForStyle(NSTableViewStyle style) {
    switch (style) {
    case NSTableViewStyleFullWidth:
        return NSTableViewEffectiveStyleFullWidth;
    case NSTableViewStyleInset:
        return NSTableViewEffectiveStyleInset;
    case NSTableViewStyleSourceList:
        return NSTableViewEffectiveStyleSourceList;
    case NSTableViewStylePlain:
    case NSTableViewStyleAutomatic:
    default:
        return NSTableViewEffectiveStylePlain;
    }
}

// QUIRK: -_totalHeightOfTableView and -_styleData are sent by SwiftUI's outline list view (an NSOutlineView
// subclass) to size itself, but are in no public header. The names are from runtime observation and the
// meanings are inferred: the height of all rows and an NSTableViewStyleData record tracking the table's style.
// Test: tests/appkit-table-view-total-height.m, tests/appkit-table-view-style-data-accessor.m
- (CGFloat) _totalHeightOfTableView {
    CGFloat height = 0.;
    NSInteger rows = [self numberOfRows];

    for (NSInteger i = 0; i < rows; i++)
        height += rowHeightAtIndex(self, i) + _intercellSpacing.height;
    return height;
}

- (NSSize) intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, [self _totalHeightOfTableView]);
}

- (id) _styleData {
    if (NS_EXTRA(NSTableView, self)->_styleData == nil) {
        NS_EXTRA(NSTableView, self)->_styleData = [[NSTableViewStyleData alloc]
                initWithEffectiveStyle: tableEffectiveStyleForStyle([self effectiveStyle])
                          rowSizeStyle: clampedStyleDataRowSize([self effectiveRowSizeStyle])];
    }
    return NS_EXTRA(NSTableView, self)->_styleData;
}

- (void) _setStyleData: (id) styleData {
    if (NS_EXTRA(NSTableView, self)->_styleData == styleData)
        return;
    [styleData retain];
    [NS_EXTRA(NSTableView, self)->_styleData release];
    NS_EXTRA(NSTableView, self)->_styleData = styleData;
}

@end

@implementation NSTableView (Bindings)

@end

@implementation NSTableView (NSTableViewStyle)

// Cocotron draws rows in the plain style only, so the style is stored to
// round-trip the value and drive styled row heights without calling
// -reloadData or querying numberOfRows (which can make a bound
// NSArrayController re-apply selection before rows are rebuilt).
- (NSTableViewStyle) style {
    return NS_EXTRA(NSTableView, self)->_style == NSTableViewStyleAutomatic ? NSTableViewStylePlain : NS_EXTRA(NSTableView, self)->_style;
}

- (void) setStyle: (NSTableViewStyle) style {
    NSTableViewStyle oldStyle = [self style];
    NS_EXTRA(NSTableView, self)->_style = style;
    if (oldStyle != [self style] &&
        NS_EXTRA(NSTableView, self)->_rowSizeStyle != NSTableViewRowSizeStyleCustom) {
        [self _updateLayoutForStyledRowHeightChange];
    }
    id sd = NS_EXTRA(NSTableView, self)->_styleData;
    if ([sd isKindOfClass: [NSTableViewStyleData class]])
        [(NSTableViewStyleData *) sd setEffectiveStyle: tableEffectiveStyleForStyle([self effectiveStyle])];
}

// Private AppKit: the insets a table view style adds around its rows. Cocotron
// has only the plain style.
- (NSEdgeInsets) _styleContentInsets {
    return NSEdgeInsetsMake(0, 0, 0, 0);
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSTableViewCurrentRowSelectionUserInfoKey = @"NSTableViewCurrentRowSelectionUserInfoKey";
NSString *const NSTableViewPreviousRowSelectionUserInfoKey = @"NSTableViewPreviousRowSelectionUserInfoKey";
