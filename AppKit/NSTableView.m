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

#import "NSTableView+ViewBased.h"
#import <objc/runtime.h>
#import "NSKeyValueBinding/NSKVOBinder.h"
#import "NSKeyValueBinding/NSMultipleValueBinder.h"
#import <AppKit/AppKit.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTableCornerView.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSUserDefaults.h>

NSString *const NSTableViewSelectionIsChangingNotification =
        @"NSTableViewSelectionIsChangingNotification";
NSString *const NSTableViewSelectionDidChangeNotification =
        @"NSTableViewSelectionDidChangeNotification";
NSString *const NSTableViewColumnDidMoveNotification =
        @"NSTableViewColumnDidMoveNotification";
NSString *const NSTableViewColumnDidResizeNotification =
        @"NSTableViewColumnDidResizeNotification";

NSString *const NSTableViewRowViewKey = @"NSTableViewRowViewKey";

const CGFloat NSTableViewDefaultRowHeight = 16.0f;

@interface NSTableView (NSTableView_notifications)

- (BOOL) delegateShouldSelectTableColumn: (NSTableColumn *) tableColumn;
- (BOOL) delegateShouldSelectRow: (NSInteger) row;
- (BOOL) delegateShouldEditTableColumn: (NSTableColumn *) tableColumn
                                   row: (NSInteger) row;
- (BOOL) delegateSelectionShouldChange;
- (void) noteSelectionIsChanging;
- (void) noteSelectionDidChange;
- (void) noteColumnDidResizeWithOldWidth: (CGFloat) oldWidth;
- (BOOL) dataSourceCanSetObjectValue;
- (void) dataSourceSetObjectValue: object
                   forTableColumn: (NSTableColumn *) tableColumn
                              row: (NSInteger) row;

@end

@implementation NSTableView

- (id) _replacementKeyPathForBinding: (id) binding {
    if ([binding isEqual: @"selectionIndexes"])
        return @"selectedRowIndexes";
    return [super _replacementKeyPathForBinding: binding];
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
    if ([[self _allUsedBinders] count] == 0) {
        [self bind: @"content"
                   toObject: destination
                withKeyPath: @"arrangedObjects"
                    options: nil];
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

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if (![coder allowsKeyedCoding]) {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSTableView"];
        return;
    }

    unsigned flags = 0;
    flags |= _allowsColumnReordering ? 0x80000000 : 0;
    flags |= _allowsColumnResizing ? 0x40000000 : 0;
    flags |= _allowsMultipleSelection ? 0x08000000 : 0;
    flags |= _allowsEmptySelection ? 0x10000000 : 0;
    flags |= _allowsColumnSelection ? 0x04000000 : 0;
    flags |= _alternatingRowBackground ? 0x00800000 : 0;
    flags |= _autoresizesAllColumnsToFit ? 0x00008000 : 0;

    [coder encodeObject: _headerView forKey: @"NSHeaderView"];
    [coder encodeObject: _cornerView forKey: @"NSCornerView"];
    [coder encodeObject: _tableColumns forKey: @"NSTableColumns"];
    [coder encodeObject: _backgroundColor forKey: @"NSBackgroundColor"];
    [coder encodeObject: _gridColor forKey: @"NSGridColor"];
    [coder encodeObject: _target forKey: @"NSTarget"];
    [coder encodeObject: (_action != NULL ? NSStringFromSelector(_action) : nil)
                 forKey: @"NSAction"];
    [coder encodeObject: (_doubleAction != NULL
                                 ? NSStringFromSelector(_doubleAction)
                                 : nil)
                 forKey: @"NSDoubleAction"];
    [coder encodeFloat: _standardRowHeight forKey: @"NSRowHeight"];
    [coder encodeSize: _intercellSpacing forKey: @"NSIntercellSpacing"];
    [coder encodeInt: (int) flags forKey: @"NSTvFlags"];
    [coder encodeInt: (int) _gridStyleMask forKey: @"NSGridStyleMask"];
    [coder encodeInt: (int) _selectionHighlightStyle
              forKey: @"NSSelectionHighlightStyle"];
    [coder encodeInteger: _columnAutoresizingStyle
                   forKey: @"NSColumnAutoresizingStyle"];
    [coder encodeInteger: _rowSizeStyle forKey: @"NSRowSizeStyle"];
    [coder encodeInteger: _draggingDestinationFeedbackStyle
                   forKey: @"NSDraggingDestinationFeedbackStyle"];
    [coder encodeBool: _floatsGroupRows forKey: @"NSFloatsGroupRows"];
    [coder encodeBool: _usesAutomaticRowHeights
               forKey: @"NSUsesAutomaticRowHeights"];
    [coder encodeObject: _autosaveName forKey: @"NSAutosaveName"];
    [coder encodeBool: _autosaveTableColumns
               forKey: @"NSAutosaveTableColumns"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned flags = [keyed decodeIntForKey: @"NSTvFlags"];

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
        _target = [keyed decodeObjectForKey: @"NSTarget"];
        _action = NSSelectorFromString(
                [keyed decodeObjectForKey: @"NSAction"]);
        _doubleAction = NSSelectorFromString(
                [keyed decodeObjectForKey: @"NSDoubleAction"]);
        _rowHeightsCount = 0;
        _rowHeights = NULL;
        _standardRowHeight = [keyed decodeFloatForKey: @"NSRowHeight"];
        _allowsColumnReordering = (flags & 0x80000000) ? YES : NO;
        _allowsColumnResizing = (flags & 0x40000000) ? YES : NO;
        _autoresizesAllColumnsToFit = (flags & 0x00008000) ? YES : NO;
        _allowsMultipleSelection = (flags & 0x08000000) ? YES : NO;
        _allowsEmptySelection = (flags & 0x10000000) ? YES : NO;
        _allowsColumnSelection = (flags & 0x04000000) ? YES : NO;
        _intercellSpacing = NSMakeSize(3.0, 2.0);
        _selectedRowIndexes = [[NSIndexSet alloc] init];
        _selectedColumns = [[NSMutableArray alloc] init];
        _editedColumn = -1;
        _editedRow = -1;
        _numberOfRows = -1;
        _draggingRow = -1;
        _retargetedDropRow = -1;
        _columnAutoresizingStyle = _autoresizesAllColumnsToFit
                                           ? NSTableViewUniformColumnAutoresizingStyle
                                           : NSTableViewLastColumnOnlyAutoresizingStyle;
        _draggingSourceMaskLocal = NSDragOperationCopy;
        _draggingSourceMaskRemote = NSDragOperationCopy;

        // row background and grid attributes for OS X >= 10.3
        _alternatingRowBackground = (flags & 0x00800000) ? YES : NO;
        if ([keyed containsValueForKey: @"NSGridStyleMask"])
            _gridStyleMask = [keyed decodeIntForKey: @"NSGridStyleMask"];
        else
            _gridStyleMask = NSTableViewGridNone;
        if ([keyed containsValueForKey: @"NSIntercellSpacing"])
            _intercellSpacing = [keyed decodeSizeForKey: @"NSIntercellSpacing"];
        if ([keyed containsValueForKey: @"NSSelectionHighlightStyle"])
            _selectionHighlightStyle = (NSTableViewSelectionHighlightStyle)
                    [keyed decodeIntForKey: @"NSSelectionHighlightStyle"];
        else if ([keyed containsValueForKey:
                                @"NSTableViewSelectionHighlightStyle"])
            _selectionHighlightStyle = (NSTableViewSelectionHighlightStyle)
                    [keyed decodeIntForKey:
                                    @"NSTableViewSelectionHighlightStyle"];
        if ([keyed containsValueForKey: @"NSColumnAutoresizingStyle"])
            _columnAutoresizingStyle = (NSTableViewColumnAutoresizingStyle)
                    [keyed decodeIntegerForKey: @"NSColumnAutoresizingStyle"];
        if ([keyed containsValueForKey: @"NSRowSizeStyle"])
            _rowSizeStyle = (NSTableViewRowSizeStyle)
                    [keyed decodeIntegerForKey: @"NSRowSizeStyle"];
        if ([keyed containsValueForKey: @"NSDraggingDestinationFeedbackStyle"])
            _draggingDestinationFeedbackStyle =
                    (NSTableViewDraggingDestinationFeedbackStyle)
                            [keyed decodeIntegerForKey:
                                              @"NSDraggingDestinationFeedbackStyle"];
        _floatsGroupRows = [keyed decodeBoolForKey: @"NSFloatsGroupRows"];
        _usesAutomaticRowHeights =
                [keyed decodeBoolForKey: @"NSUsesAutomaticRowHeights"];
        _autosaveName = [[keyed decodeObjectForKey: @"NSAutosaveName"] copy];
        _autosaveTableColumns =
                [keyed decodeBoolForKey: @"NSAutosaveTableColumns"];
        if (_autosaveTableColumns && [_autosaveName length] > 0)
            [self _readPersistentTableColumns];
    } else {
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            [self class], sel_getName(_cmd), coder];
    }
    return self;
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    _rowHeightsCount = 0;
    _rowHeights = NULL;
    _standardRowHeight = NSTableViewDefaultRowHeight;
    _intercellSpacing = NSMakeSize(3.0, 2.0);
    _selectedRowIndexes = [[NSIndexSet alloc] init];
    _selectedColumns = [[NSMutableArray alloc] init];
    _editedColumn = -1;
    _editedRow = -1;
    _numberOfRows = -1;
    _draggingRow = -1;
    _retargetedDropRow = -1;
    _columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
    _draggingSourceMaskLocal = NSDragOperationCopy;
    _draggingSourceMaskRemote = NSDragOperationCopy;

    _allowsColumnReordering = YES;
    _allowsColumnResizing = YES;
    _autoresizesAllColumnsToFit =
            NO; // the default isn't actually given in the spec, but this seems
                // more like default behavior
    _allowsMultipleSelection = NO;
    _allowsEmptySelection = YES;
    _allowsColumnSelection = YES;

    _headerView = [[NSTableHeaderView alloc]
            initWithFrame: NSMakeRect(0, 0, [self bounds].size.width,
                                      _standardRowHeight +
                                              _intercellSpacing.height)];
    [_headerView setTableView: self];

    _cornerView = [[NSTableCornerView alloc]
            initWithFrame: NSMakeRect(0, 0, _standardRowHeight,
                                      _standardRowHeight)];

    _tableColumns = [[NSMutableArray alloc] init];
    _backgroundColor = [[NSColor controlBackgroundColor] retain];
    _gridColor = [[NSColor gridColor] retain];

    // row background and grid attributes for OS X >= 10.3
    _alternatingRowBackground = NO;
    _gridStyleMask = NSTableViewGridNone;

    return self;
}

- (void) dealloc {
    NSZoneFree(NULL, _rowHeights);
    [_headerView release];
    [_cornerView release];
    [_tableColumns release];
    [_backgroundColor release];
    [_gridColor release];
    [_selectedRowIndexes release];
    [_selectedColumns release];
    [_sortDescriptors release];
    [_autosaveName release];
    [_registeredNibs release];
    [super dealloc];
}

- target {
    return _target;
}

- (SEL) action {
    return _action;
}

- (SEL) doubleAction {
    return _doubleAction;
}

- dataSource {
    return _dataSource;
}

- delegate {
    return _delegate;
}

- (NSView *) headerView {
    return _headerView;
}

- (NSView *) cornerView {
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
    return _autosaveName;
}

// deprecated in OS X >= 10.3
// use gridStyleMask instead
- (BOOL) drawsGrid {
    return _gridStyleMask != NSTableViewGridNone;
}

- (NSTableViewSelectionHighlightStyle) selectionHighlightStyle {
    return _selectionHighlightStyle;
}

- (BOOL) allowsColumnReordering {
    return _allowsColumnReordering;
}

- (BOOL) allowsColumnResizing {
    return _allowsColumnResizing;
}

- (BOOL) autoresizesAllColumnsToFit {
    return _autoresizesAllColumnsToFit;
}

- (BOOL) allowsMultipleSelection {
    return _allowsMultipleSelection;
}

- (BOOL) allowsEmptySelection {
    return _allowsEmptySelection;
}

- (BOOL) allowsColumnSelection {
    return _allowsColumnSelection;
}

- (BOOL) autosaveTableColumns {
    return _autosaveTableColumns;
}

// row background and grid attributes for OS X >= 10.3
- (BOOL) usesAlternatingRowBackgroundColors {
    return _alternatingRowBackground;
}

- (unsigned int) gridStyleMask {
    return _gridStyleMask;
}

- (NSInteger) numberOfRows {

    if (_numberOfRows < 0) {
        id binding = [self _binderForBinding: @"content"];

        if (binding)
            _numberOfRows = [binding numberOfRows];

        if (_numberOfRows < 0) {
            if (_dataSource == nil)
                _numberOfRows = 0;
            else {
                if ([_dataSource respondsToSelector: @selector
                                 (numberOfRowsInTableView:)] == YES)
                    _numberOfRows = [_dataSource numberOfRowsInTableView: self];
                else {
                    // Apple AppKit only logs here, so we do the same.
                    NSLog(@"data source %@ does not respond to "
                          @"numberOfRowsInTableView:",
                          _dataSource);
                    _numberOfRows = 0;
                }
            }
        }
    }

    return _numberOfRows;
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

static CGFloat rowHeightAtIndex(NSTableView *self, NSInteger index) {
    if (index < self->_rowHeightsCount)
        return self->_rowHeights[index];

    return self->_standardRowHeight;
}

- (NSRect) rectOfRow: (NSInteger) row {
    NSRect rect = _bounds;
    NSInteger i, count;

    if (row < 0 || row >= [self numberOfRows]) {
        return NSZeroRect;
    }

    rect.origin.x = 0.;
    rect.origin.y = 0.;
    for (i = 0; i < row; i++)
        rect.origin.y += rowHeightAtIndex(self, i) + _intercellSpacing.height;

    rect.size.width = 0.;
    count = [_tableColumns count];
    for (i = 0; i < count; i++)
        rect.size.width += [[_tableColumns objectAtIndex: i] width] +
                           _intercellSpacing.width;
    rect.size.height = rowHeightAtIndex(self, row) + _intercellSpacing.height;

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

    rect.origin.x = 0.;
    for (i = 0; i < column; i++)
        rect.origin.x += [[_tableColumns objectAtIndex: i] width] +
                         _intercellSpacing.width;
    rect.origin.y = 0.;

    rect.size.width = [[_tableColumns objectAtIndex: column] width] +
                      _intercellSpacing.width;
    rect.size.height = 0.;
    for (i = 0; i < numberOfRows; i++)
        rect.size.height +=
                rowHeightAtIndex(self, i) + _intercellSpacing.height;
    rect.size.height =
            MAX(rect.size.height, [[self superview] bounds].size.height);

    return rect;
}

- (NSRange) rowsInRect: (NSRect) rect {
    NSRange range = NSMakeRange(0, 0);
    NSInteger numberOfRows = [self numberOfRows];
    NSInteger i;
    CGFloat height = 0.;

    for (i = 0; i < numberOfRows; i++) {
        if (height + rowHeightAtIndex(self, i) + _intercellSpacing.height >
            rect.origin.y)
            break;
        else
            height += rowHeightAtIndex(self, i) + _intercellSpacing.height;
    }
    if (i < numberOfRows) {
        range.location = i;

        for (; i < numberOfRows; i++) {
            if (height > rect.origin.y + rect.size.height)
                break;
            else
                height += rowHeightAtIndex(self, i) + _intercellSpacing.height;
        }
        if (i < numberOfRows)
            range.length = i - range.location + 1;
        else
            range.length = numberOfRows - range.location;
    }

    return range; // returns 0,0 if not found, not NSNotFound
}

- (NSRange) columnsInRect: (NSRect) rect {
    NSRange range = NSMakeRange(0, 0);
    NSInteger numberOfColumns = [self numberOfColumns];
    NSInteger i;
    CGFloat width = 0.;

    for (i = 0; i < numberOfColumns; i++) {
        width += [[_tableColumns objectAtIndex: i] width] +
                 _intercellSpacing.width;

        if (width > rect.origin.x)
            break;
    }
    if (i < numberOfColumns) {
        range.location = i;

        // width is the right edge of column i now; add the following columns
        // while they start inside the rect. (This used to count column i
        // twice, so the last column of a table never got drawn.)
        for (i = i + 1; i < numberOfColumns; i++) {
            if (width >= rect.origin.x + rect.size.width)
                break;

            width += [[_tableColumns objectAtIndex: i] width] +
                     _intercellSpacing.width;
        }
        range.length = i - range.location;
    }

    return range; // returns 0,0 if not found, not NSNotFound
}

- (NSInteger) rowAtPoint: (NSPoint) point {
    NSInteger row = -1;
    NSRange range;

    range = [self rowsInRect: NSMakeRect(point.x, point.y, 0., 0.)];
    if (range.length != 0)
        row = range.location;

    return row;
}

- (NSInteger) columnAtPoint: (NSPoint) point {
    NSInteger column = -1;
    NSRange range;

    range = [self columnsInRect: NSMakeRect(point.x, point.y, 0., 0.)];
    if (range.length != 0)
        column = range.location;

    return column;
}

- (NSRect) frameOfCellAtColumn: (NSInteger) column row: (NSInteger) row {
    NSRect frame;
    NSInteger i;

    if (column < 0 || column > [self numberOfColumns] || row < 0 ||
        row > [self numberOfRows])
        return NSZeroRect;

    frame.origin.x = 0.;
    for (i = 0; i < column; i++)
        frame.origin.x += [[_tableColumns objectAtIndex: i] width] +
                          _intercellSpacing.width;

    frame.origin.y = 0.;
    for (i = 0; i < row; i++)
        frame.origin.y += rowHeightAtIndex(self, i) + _intercellSpacing.height;

    frame.size.width = [[_tableColumns objectAtIndex: column] width] +
                       _intercellSpacing.width;
    frame.size.height = rowHeightAtIndex(self, row) + _intercellSpacing.height;

    return frame;
}

- (void) setTarget: target {
    _target = target;
}

- (void) setAction: (SEL) action {
    _action = action;
}

- (void) setDoubleAction: (SEL) action {
    _doubleAction = action;
}

- (void) setDataSource: dataSource {
    _dataSource = dataSource;
    [self tile]; // documented
}

- (void) setDelegate: delegate {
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
                 {nil, NULL}};
    NSInteger i;

    if (_delegate != nil)
        for (i = 0; notes[i].name != nil; ++i)
            [[NSNotificationCenter defaultCenter] removeObserver: _delegate
                                                            name: notes[i].name
                                                          object: self];

    _delegate = delegate;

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

    for (i = 0; i < _rowHeightsCount; i++)
        _rowHeights[i] = _standardRowHeight;

    [self tile];
}

- (void) setIntercellSpacing: (NSSize) size {
    _intercellSpacing = size;
    [self setNeedsDisplay: YES];
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color retain];
    [_backgroundColor release];
    _backgroundColor = color;
}

- (void) setGridColor: (NSColor *) color {
    color = [color retain];
    [_gridColor release];
    _gridColor = color;
}

- (void) setAutosaveName: (NSString *) name {
    if (_autosaveName == name || [_autosaveName isEqualToString: name])
        return;

    [_autosaveName release];
    _autosaveName = [name copy];
    if (_autosaveTableColumns) {
        [self _readPersistentTableColumns];
        if ([_tableColumns count] > 0)
            [self _writePersistentTableColumns];
    }
}

// deprecated in OS X >= 10.3
// use setGridStyleMask instead
- (void) setDrawsGrid: (BOOL) flag {
    if (flag)
        _gridStyleMask = NSTableViewSolidVerticalGridLineMask |
                         NSTableViewSolidHorizontalGridLineMask;
    else
        _gridStyleMask = NSTableViewGridNone;
}

- (void) setAllowsColumnReordering: (BOOL) flag {
    _allowsColumnReordering = flag;
}

- (void) setAllowsColumnResizing: (BOOL) flag {
    _allowsColumnResizing = flag;
}

- (void) setAutoresizesAllColumnsToFit: (BOOL) flag {
    _autoresizesAllColumnsToFit = flag;
    _columnAutoresizingStyle = flag
                                       ? NSTableViewUniformColumnAutoresizingStyle
                                       : NSTableViewLastColumnOnlyAutoresizingStyle;
}

- (void) setAllowsMultipleSelection: (BOOL) flag {
    _allowsMultipleSelection = flag;
}

- (void) setAllowsEmptySelection: (BOOL) flag {
    _allowsEmptySelection = flag;
}

- (void) setAllowsColumnSelection: (BOOL) flag {
    _allowsColumnSelection = flag;
}

- (void) setAutosaveTableColumns: (BOOL) flag {
    flag = flag ? YES : NO;
    if (_autosaveTableColumns == flag)
        return;

    _autosaveTableColumns = flag;
    if (_autosaveTableColumns) {
        [self _readPersistentTableColumns];
        if ([_tableColumns count] > 0)
            [self _writePersistentTableColumns];
    }
}

// row background and grid attributes for OS X >= 10.3
- (void) setUsesAlternatingRowBackgroundColors: (BOOL) flag {
    _alternatingRowBackground = flag;
}

- (void) setGridStyleMask: (unsigned int) gridStyle {
    _gridStyleMask = gridStyle;
    [self setNeedsDisplay: YES];
}

- (void) setSelectionHighlightStyle: (NSTableViewSelectionHighlightStyle) value
{
    _selectionHighlightStyle = value;
    // A source list has a background of its own.
    if (value == NSTableViewSelectionHighlightStyleSourceList)
        [self setBackgroundColor: [NSColor _sourceListBackgroundColor]];
    [self setNeedsDisplay: YES];
}

// the appkit dox are pretty vague on these two. should they trigger a redraw or
// reloadData? also.. i wonder if remove should use an isEqual method in
// NSTableColumn, or removeObjectIdenticalTo...
- (void) addTableColumn: (NSTableColumn *) column {
    [_tableColumns addObject: column];
    [column setTableView: self];
    [self reloadData];
    [_headerView setNeedsDisplay: YES];
    [self _readPersistentTableColumns];
}

- (void) removeTableColumn: (NSTableColumn *) column {
    [column setTableView: nil];
    [_tableColumns removeObject: column];
    [self reloadData];
    [_headerView setNeedsDisplay: YES];
    [self _writePersistentTableColumns];
}

- (void) moveColumn: (NSInteger) columnIndex toColumn: (NSInteger) newIndex {
    NSInteger count = (NSInteger) [_tableColumns count];
    if (columnIndex < 0 || columnIndex >= count || newIndex < 0 ||
        newIndex >= count)
        [NSException raise: NSRangeException
                    format: @"column index out of range in %@",
                            NSStringFromSelector(_cmd)];
    if (columnIndex == newIndex)
        return;

    NSTableColumn *column = [[_tableColumns objectAtIndex: columnIndex] retain];
    [_tableColumns removeObjectAtIndex: columnIndex];
    [_tableColumns insertObject: column atIndex: newIndex];
    [column release];

    [_headerView setNeedsDisplay: YES];
    [self reloadData];
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSTableViewColumnDidMoveNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObjectsAndKeys:
                                                  [NSNumber numberWithInteger:
                                                                      columnIndex],
                                                  @"NSOldColumn",
                                                  [NSNumber numberWithInteger:
                                                                      newIndex],
                                                  @"NSNewColumn", nil]];
    [self _writePersistentTableColumns];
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
    if (_editingCell)
        [self textDidEndEditing: nil];

    NSCell *editingCell;
    NSTableColumn *editingColumn = [_tableColumns objectAtIndex: column];
    NSInteger numberOfRows = [self numberOfRows];

    // light sanity check; invalid columns caught above in objectAtIndex:
    if (row < 0 || row >= numberOfRows)
        [NSException raise: NSInvalidArgumentException
                    format: @"invalid row in %@", NSStringFromSelector(_cmd)];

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

    editingCell = [[self preparedCellAtColumn: column row: row] copy];

    [_editingCell release];
    _editingCell = nil;
    _editedColumn = column;
    _editedRow = row;
    _editingFrame = _editingBorder = [self frameOfCellAtColumn: column
                                                           row: row];
    _editingFrame = [self _adjustedFrame: _editingFrame forCell: editingCell];
    _editingBorder.origin.x--;
    _editingBorder.origin.y--;
    _editingBorder.size.width++;
    _editingBorder.size.height++;
    if ([editingCell isKindOfClass: [NSTextFieldCell class]]) {
        _editingCell = editingCell;

        [_editingCell setDrawsBackground: YES];
        [_editingCell setBackgroundColor: _backgroundColor];

        NSText *oldEditor = _currentEditor;
        [_currentEditor setDelegate: nil];
        NSText *editor = [[self window] fieldEditor: YES forObject: self];
        _currentEditor =
                [[_editingCell setUpFieldEditorAttributes: editor] retain];
        [_currentEditor setDelegate: self];
        [oldEditor release];

        if (select == YES)
            [_editingCell selectWithFrame: _editingFrame
                                   inView: self
                                   editor: _currentEditor
                                 delegate: self
                                    start: 0
                                   length: [[_editingCell stringValue] length]];
        else
            [_editingCell editWithFrame: _editingFrame
                                 inView: self
                                 editor: _currentEditor
                               delegate: self
                                  event: event];

        [self setNeedsDisplay: YES];
    } else
        [editingCell release];
}

- (NSInteger) clickedRow {
    return _clickedRow;
}

- (NSInteger) clickedColumn {
    return _clickedColumn;
}

- (NSArray *) sortDescriptors {
    if (!_sortDescriptors)
        _sortDescriptors = [NSArray new];
    return [[_sortDescriptors retain] autorelease];
}

- (void) setSortDescriptors: (NSArray *) value {
    if (_sortDescriptors != value) {
        [_sortDescriptors release];
        _sortDescriptors = [value copy];
    }
}

- (NSIndexSet *) selectedRowIndexes {
    return _selectedRowIndexes;
}

// Use this so that KVO/Bindings notifications work automatically
- (void) _setSelectedRowIndexes: (NSIndexSet *) value {
    value = [value copy];
    [_selectedRowIndexes release];
    _selectedRowIndexes = value;

    if ([_selectedRowIndexes count] == 0 && !_allowsEmptySelection) {
        [_selectedRowIndexes release];
        _selectedRowIndexes = [[NSIndexSet alloc] initWithIndex: 0];
    }

    if ([_selectedRowIndexes count] > 0 && [_selectedColumns count] > 0) {
        // selecting a row deselects the previously selected column
        [_selectedColumns removeAllObjects];
        [self setNeedsDisplay: YES];
        [_headerView setNeedsDisplay: YES];
    }

    [self _updateRowViewSelection];
    [self noteSelectionDidChange];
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

    // Selecting a row deselects all columns.
    if ([_selectedColumns count]) {
        [_selectedColumns removeAllObjects];
        [self setNeedsDisplay: YES];
        [_headerView setNeedsDisplay: YES];
        changed = YES;
    }

    if (extend) {
        NSMutableIndexSet *mutableIndexes = [[NSMutableIndexSet alloc]
                initWithIndexSet: _selectedRowIndexes];
        [mutableIndexes addIndexes: indexes];
        newIndexes = [[[NSIndexSet alloc] initWithIndexSet: mutableIndexes]
                autorelease];
        [mutableIndexes release];
    } else
        newIndexes = indexes;

    // Find the changed rows and mark them for redraw.
    i = [_selectedRowIndexes firstIndex];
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
    last = [_selectedRowIndexes lastIndex];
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
            if ([_selectedRowIndexes containsIndex: i] !=
                [newIndexes containsIndex: i]) {
                if (_editedRow == i && _editingCell != nil)
                    [self textDidEndEditing: nil];

                [self setNeedsDisplay: YES];
                changed = YES;
                // NSLog(@"NSTableView row %d for redraw.", i);
            }

    if (changed)
        [self _setSelectedRowIndexes: newIndexes];
}

- (NSInteger) selectedRow {
    NSInteger row = [_selectedRowIndexes firstIndex];

    if (row == NSNotFound)
        return -1;

    return row;
}

- (NSInteger) selectedColumn {
    if ([_selectedColumns count] == 0)
        return -1;

    return [_tableColumns indexOfObject: [_selectedColumns objectAtIndex: 0]];
}

- (NSInteger) numberOfSelectedRows {
    return [_selectedRowIndexes count];
}

- (NSInteger) numberOfSelectedColumns {
    return [_selectedColumns count];
}

- (BOOL) isRowSelected: (NSInteger) row {
    return [_selectedRowIndexes containsIndex: row];
}

- (BOOL) isColumnSelected: (NSInteger) col {
    return [_selectedColumns
            containsObject: [_tableColumns objectAtIndex: col]];
}

- (NSEnumerator *) selectedColumnEnumerator {
    return [_selectedColumns objectEnumerator];
}

- (NSIndexSet *) selectedColumnIndexes {
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    NSInteger i, count = [_selectedColumns count];

    for (i = 0; i < count; i++) {
        NSInteger index = [_tableColumns
                indexOfObjectIdenticalTo: [_selectedColumns objectAtIndex: i]];
        [result addIndex: index];
    }

    return result;
}

// Deprecated in Mac OS X 10.3.
- (NSEnumerator *) selectedRowEnumerator {
    NSMutableArray *rows = [NSMutableArray array];
    NSUInteger i, count = [_selectedRowIndexes count];
    NSUInteger buffer[count];

    [_selectedRowIndexes getIndexes: buffer maxCount: count inIndexRange: NULL];
    for (i = 0; i < count; i++)
        [rows addObject: [NSNumber numberWithInteger: buffer[i]]];

    return [rows objectEnumerator];
}

// Deprecated in Mac OS X 10.3.
- (void) selectRow: (NSInteger) row byExtendingSelection: (BOOL) extend {

    if (extend) {
        NSUInteger startRow = [self selectedRow], endRow = row;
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
    NSTableColumn *tableColumn = [_tableColumns objectAtIndex: column];

    // selecting a column deselects all rows
    [self selectRowIndexes: [NSIndexSet indexSet] byExtendingSelection: NO];

    if (extend == NO)
        [_selectedColumns removeAllObjects];

    if ([_selectedColumns containsObject: tableColumn] == NO) {
        if ([self delegateShouldSelectTableColumn: tableColumn] == YES)
            [_selectedColumns addObject: tableColumn];
    }

    [self noteSelectionDidChange];
    [self setNeedsDisplay: YES];
    [_headerView setNeedsDisplay: YES];
}

- (void) deselectRow: (NSInteger) row {
    NSIndexSet *selectedRowIndexes = [self selectedRowIndexes];

    if ([selectedRowIndexes containsIndex: row]) {
        NSMutableIndexSet *newSelection =
                [[selectedRowIndexes mutableCopy] autorelease];

        [newSelection removeIndex: row];
        [self selectRowIndexes: newSelection byExtendingSelection: NO];
    }
}

- (void) deselectColumn: (NSInteger) column {
    if ([_selectedColumns
                containsObject: [_tableColumns objectAtIndex: column]]) {
        [_selectedColumns removeObject: [_tableColumns objectAtIndex: column]];
        [self setNeedsDisplayInRect: [self rectOfColumn: column]];
        [_headerView setNeedsDisplay: YES];
    }
}

- (void) selectAll: sender {
    [self selectRowIndexes: [NSIndexSet
                                    indexSetWithIndexesInRange:
                                            NSMakeRange(0, [self numberOfRows])]
            byExtendingSelection: NO];
}

- (void) deselectAll: sender {
    [self selectRowIndexes: [NSIndexSet indexSet] byExtendingSelection: NO];
    [_selectedColumns removeAllObjects];
}

- (void) scrollRowToVisible: (NSInteger) index {
    [self scrollRectToVisible: [self rectOfRow: index]];
}

- (void) scrollColumnToVisible: (NSInteger) index {
    [self scrollRectToVisible: [self rectOfColumn: index]];
}

// This also resizes the row heights cache size as appropriate.
- (void) noteHeightOfRowsWithIndexesChanged: (NSIndexSet *) indexSet {
    NSInteger numberOfRows = [self numberOfRows];
    NSInteger row;

    if ([indexSet firstIndex] != NSNotFound &&
        ([indexSet firstIndex] < 0 || [indexSet lastIndex] >= numberOfRows))
        [NSException raise: NSInternalInconsistencyException
                    format: @"Index set %@ out of range (valid are 0 to %ld).",
                            indexSet, (long) numberOfRows];

    _rowHeights = realloc(_rowHeights, sizeof(CGFloat) * numberOfRows);

    row = [indexSet firstIndex];
    if (_delegate != nil && [_delegate respondsToSelector: @selector
                                       (tableView:heightOfRow:)] == YES) {
        while (row != NSNotFound) {
            _rowHeights[row] = [_delegate tableView: self heightOfRow: row];
            row = [indexSet indexGreaterThanIndex: row];
        }
    } else {
        while (row != NSNotFound) {
            _rowHeights[row] = _standardRowHeight;
            row = [indexSet indexGreaterThanIndex: row];
        }
    }
}

- (void) noteNumberOfRowsChanged {
    NSSize size = [self frame].size;
    NSSize headerSize = [_headerView frame].size;

    _numberOfRows = -1;
    NSInteger numberOfRows = [self numberOfRows];

    // There isn't much point in trying to validate the heights of
    // visible rows only, as the often used -rectOfColumn: needs them all.
    [self noteHeightOfRowsWithIndexesChanged:
                    [NSIndexSet
                            indexSetWithIndexesInRange: NSMakeRange(
                                                                0,
                                                                numberOfRows)]];

    // if there's any editing going on, we'd better stop it.
    if (_editingCell != nil)
        [self textDidEndEditing: nil];

    if (numberOfRows > 0) {
        size.width = [self rectOfRow: 0].size.width;
    }
    if ([_tableColumns count] > 0)
        size.height = [self rectOfColumn: 0].size.height;

    headerSize.width = size.width;

    [self setFrameSize: size];
    [_headerView setFrameSize: headerSize];

    NSMutableIndexSet *selection =
            [[_selectedRowIndexes mutableCopy] autorelease];
    NSInteger count = [selection count];
    NSUInteger indexes[count];
    [selection getIndexes: indexes maxCount: count inIndexRange: NULL];

    while (--count >= 0) {
        if (indexes[count] >= numberOfRows)
            [selection removeIndex: indexes[count]];
    }

    /* Do not change the selection if it didnt change. _setSelectedRowIndexes
       posts a notification and doing it unnecessarily can cause performance and
       behavior problems. For example, if there is no selection in a newly
       created tableview and you post the notification indirectly with
       setDataSource:, an application which expects a non-empty selection will
       have problems.

       FIXME: investigate whether _setSelectedRowIndexes: should do this check
       or not.
      */
    if (![selection isEqualToIndexSet: _selectedRowIndexes])
        [self _setSelectedRowIndexes: selection];
}

- (void) reloadData {
    [self _removeAllRowViews];
    [self noteNumberOfRowsChanged];
    [self setNeedsDisplay: YES];
    [_headerView setNeedsDisplay: YES];
}

- (void) tile {
    NSRect rect;

    [self sizeLastColumnToFit];
    [self noteNumberOfRowsChanged];
    rect = [_headerView frame];
    rect.size.width = [self frame].size.width;
    [_headerView setFrameSize: rect.size];

    [[self enclosingScrollView]
            setVerticalLineScroll: _standardRowHeight +
                                   _intercellSpacing.height];

    [self setNeedsDisplay: YES];
    [_headerView setNeedsDisplay: YES];
}

- (void) sizeLastColumnToFit {
    NSClipView *clipView = (NSClipView *) [self superview];

    if ([clipView isKindOfClass: [NSClipView class]]) {
        NSSize size = [clipView bounds].size;
        NSInteger i, count = [_tableColumns count];
        CGFloat lastWidth = size.width - (count * _intercellSpacing.width);
        NSTableColumn *lastColumn = [_tableColumns lastObject];

        for (i = 0; i < count - 1; ++i)
            lastWidth -= [[_tableColumns objectAtIndex: i] width];

        if (lastWidth > 0)
            [lastColumn setWidth: lastWidth];
        else if (lastWidth < 0)
            [lastColumn setWidth: [lastColumn width] + lastWidth];

        [self setNeedsDisplay: YES];
    }
}

- (void) drawHighlightedSelectionForColumn: (NSInteger) column
                                       row: (NSInteger) row
                                    inRect: (NSRect) rect
{
    [[NSColor selectedControlColor] setFill];
    NSRectFill(rect);
}

- (void) highlightSelectionInClipRect: (NSRect) rect {
    NSInteger row, column;
    NSInteger numberOfRows = [self numberOfRows];

    if ([self _isViewBased])
        return;

    for (column = 0; column < [_tableColumns count]; ++column)
        for (row = 0; row < numberOfRows; ++row)
            if ([self isColumnSelected: column] || [self isRowSelected: row])
                if (!(row == _editedRow && column == _editedColumn))
                    [self drawHighlightedSelectionForColumn: column
                                                        row: row
                                                     inRect: [self frameOfCellAtColumn:
                                                                             column
                                                                                   row: row]];
}

// The delegate can pick the cell; otherwise it's the one of the column.
- (NSCell *) _dataCellForTableColumn: (NSTableColumn *) column
                                 row: (NSInteger) row
{
    NSCell *cell = nil;

    if ([_delegate respondsToSelector: @selector
                   (tableView:dataCellForTableColumn:row:)])
        cell = [_delegate tableView: self
                dataCellForTableColumn: column
                                   row: row];

    return cell != nil ? cell : [column dataCellForRow: row];
}

- (NSCell *) preparedCellAtColumn: (NSInteger) columnNumber
                              row: (NSInteger) row
{
    NSTableColumn *column = [_tableColumns objectAtIndex: columnNumber];
    NSCell *dataCell = [self _dataCellForTableColumn: column row: row];

    [dataCell setControlView: self];
    id value = [self dataSourceObjectValueForTableColumn: column row: row];
    if ([dataCell isKindOfClass: [NSPopUpButtonCell class]]) {
        [(NSPopUpButtonCell *) dataCell selectItemAtIndex: [value intValue]];
    } else {
        [dataCell setObjectValue: value];
    }

    if ([dataCell respondsToSelector: @selector(setTextColor:)]) {
        if ([self isRowSelected: row] ||
            [self isColumnSelected: columnNumber]) {
            [(NSTextFieldCell *) dataCell
                    setDrawsBackground: NO]; // so the selection shows properly,
                                             // dont just set the color so
                                             // custom background works
            [(NSTextFieldCell *) dataCell
                    setTextColor: [NSColor selectedTextColor]];
        } else
            [(NSTextFieldCell *) dataCell setTextColor: [NSColor textColor]];
    }

    [column prepareCell: dataCell inRow: row];

    if ([_delegate respondsToSelector: @selector
                   (tableView:willDisplayCell:forTableColumn:row:)])
        [_delegate tableView: self
                willDisplayCell: dataCell
                 forTableColumn: column
                            row: row];

    return dataCell;
}

- (void) drawRow: (NSInteger) row clipRect: (NSRect) clipRect {
    // draw only visible columns.
    NSRange visibleColumns = [self columnsInRect: clipRect];
    NSInteger drawThisColumn = visibleColumns.location;
    NSInteger numberOfRows = [self numberOfRows];

    if (row < 0 || row >= numberOfRows)
        [NSException raise: NSInvalidArgumentException
                    format: @"invalid row in drawRow:clipRect:"];

    // The row and cell views draw themselves.
    if ([self _isViewBased])
        return;

    for (; drawThisColumn < NSMaxRange(visibleColumns); drawThisColumn++) {

        if (row == _editedRow && drawThisColumn == _editedColumn &&
            _editingCell != nil) {
            [_backgroundColor setFill];
            NSRectFill(_editingBorder);
            [_editingCell setControlView: self];
            [_editingCell drawWithFrame: _editingFrame inView: self];
            if ([_editingCell focusRingType] != NSFocusRingTypeNone) {
                [[NSColor keyboardFocusIndicatorColor] setStroke];
                NSFrameRectWithWidth(_editingBorder, 2.0);
            }
        } else {
            NSCell *dataCell = [self preparedCellAtColumn: drawThisColumn
                                                      row: row];
            NSRect cellRect = [self
                    _adjustedFrame: [self frameOfCellAtColumn: drawThisColumn
                                                          row: row]
                           forCell: dataCell];

            [dataCell drawWithFrame: cellRect inView: self];
        }
    }
}

- (void) drawBackgroundInClipRect: (NSRect) clipRect {
    NSArray *rowColors = [NSColor controlAlternatingRowBackgroundColors];
    NSInteger colorCount = [rowColors count];

    if (colorCount == 0 || !_alternatingRowBackground) {
        [_backgroundColor setFill];
        NSRectFill(clipRect);
    } else if (colorCount == 1) {
        [(NSColor *) [rowColors objectAtIndex: 0] setFill];
        NSRectFill(clipRect);
    } else {
        NSRange rangeOfRows = [self rowsInRect: clipRect];
        NSInteger i;
        NSRect rectToFill = clipRect;
        CGFloat heightFilled = 0.;

        for (i = rangeOfRows.location;
             i < rangeOfRows.location + rangeOfRows.length; i++) {
            rectToFill = [self rectOfRow: i];

            [(NSColor *) [rowColors objectAtIndex: i % colorCount] setFill];
            NSRectFill(rectToFill);
            rectToFill.origin.y +=
                    rectToFill.size.height; // This is for beyond the loop.
            heightFilled = rectToFill.origin.y;
        }
        if (_standardRowHeight > 0.) {
            rectToFill.size.height =
                    _standardRowHeight + _intercellSpacing.height;
            while (heightFilled < clipRect.size.height) {
                [(NSColor *) [rowColors objectAtIndex: i % colorCount] setFill];
                NSRectFill(rectToFill);
                heightFilled += rectToFill.size.height;
                rectToFill.origin.y += rectToFill.size.height;
                i++;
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

    if ((_gridStyleMask & NSTableViewSolidVerticalGridLineMask) ==
        NSTableViewSolidVerticalGridLineMask) {
        NSRange rangeOfColumns = [self columnsInRect: clipRect];
        n = rangeOfColumns.location + rangeOfColumns.length;
        for (i = rangeOfColumns.location; i < n; i++) {
            NSRect columnRect = [self rectOfColumn: i];
            x = columnRect.origin.x + columnRect.size.width +
                ((i < n - 1) ? -0.5 : 0.5);
            y = clipRect.origin.y;
            [line moveToPoint: NSMakePoint(x, y)];
            [line lineToPoint: NSMakePoint(x, y + clipRect.size.height)];
        }
    }

    if ((_gridStyleMask & NSTableViewSolidHorizontalGridLineMask) ==
        NSTableViewSolidHorizontalGridLineMask) {
        NSRange rangeOfRows = [self rowsInRect: clipRect];
        n = rangeOfRows.location + rangeOfRows.length;
        y = -0.5;
        for (i = rangeOfRows.location; i < n; i++) {
            NSRect rowRect = [self rectOfRow: i];
            x = clipRect.origin.x;
            y = rowRect.origin.y + rowRect.size.height - 0.5;
            [line moveToPoint: NSMakePoint(x, y)];
            [line lineToPoint: NSMakePoint(x + clipRect.size.width, y)];
        }

        if (_standardRowHeight > 0.0) {
            while (y < clipRect.size.height) {
                y += _standardRowHeight + _intercellSpacing.height;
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
        result += [[_tableColumns objectAtIndex: i] width] +
                  _intercellSpacing.width;

    return result;
}

- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    NSSize size = [self frame].size;

    if (size.width < [[self superview] bounds].size.width) {
        size.width = [[self superview] bounds].size.width;
        [self setFrameSize: size];
    }

    if (_autoresizesAllColumnsToFit) {
        CGFloat delta = [[self enclosingScrollView] contentSize].width -
                        [self _displayWidthOfColumns];
        NSInteger i, count = [_tableColumns count];

        for (i = 0; i < count; ++i) {
            NSTableColumn *column = [_tableColumns objectAtIndex: i];
            [column setWidth: [column width] + floor((delta / count))];
        }

    } else
        [self sizeLastColumnToFit];

    [self tile];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) delegateShouldSelectTableColumn: (NSTableColumn *) tableColumn {
    if ([_delegate respondsToSelector: @selector(tableView:
                                               shouldSelectTableColumn:)])
        return [_delegate tableView: self shouldSelectTableColumn: tableColumn];

    return YES;
}

- (BOOL) delegateShouldSelectRow: (NSInteger) row {
    if ([_delegate respondsToSelector: @selector(tableView:shouldSelectRow:)])
        return [_delegate tableView: self shouldSelectRow: row];

    return YES;
}

- (void) dataSourceSetObjectValue: object
                   forTableColumn: (NSTableColumn *) tableColumn
                              row: (NSInteger) row
{
    if ([_dataSource respondsToSelector: @selector
                     (tableView:setObjectValue:forTableColumn:row:)])
        [_dataSource tableView: self
                setObjectValue: object
                forTableColumn: tableColumn
                           row: row];
}

- (BOOL) abortEditing {
    [super abortEditing];
    [_editingCell release];
    _editingCell = nil;
    [self setNeedsDisplayInRect: NSInsetRect(_editingBorder, -1, -1)];
    _editingFrame = NSMakeRect(-1, -1, -1, -1);
    _editedRow = -1;
    _editedColumn = -1;
    return NO;
}

- (void) textDidEndEditing: (NSNotification *) note {
    NSTableColumn *editedColumn = [_tableColumns objectAtIndex: _editedColumn];
    NSInteger textMovement =
            [[[note userInfo] objectForKey: @"NSTextMovement"] intValue];
    NSInteger numberOfRows = [self numberOfRows];

    [_editingCell endEditing: _currentEditor];

    if (_editedRow >= 0 && _editedRow < numberOfRows) {
        if ([self dataSourceCanSetObjectValue]) {
            [self dataSourceSetObjectValue: [_editingCell objectValue]
                            forTableColumn: editedColumn
                                       row: _editedRow];
        } else {
            [[editedColumn _binderForBinding: @"value"
                                      create: NO] applyFromCell: _editingCell
                                                          inRow: _editedRow];
        }
    }

    [self abortEditing];
    [_window makeFirstResponder: nil];

    // NSReturnTextMovement has lousy behaviour , fix.
    // don't really need any of the text movement stuff, so we ignore it for now
    textMovement = NSIllegalTextMovement;

    if (textMovement == NSReturnTextMovement) {
        NSInteger nextRow = _editedRow + 1;

        if (nextRow >= numberOfRows)
            nextRow = 0;

        [self selectRow: nextRow byExtendingSelection: NO];
        [self editColumn: _editedColumn
                      row: nextRow
                withEvent: [[self window] currentEvent]
                   select: YES];
    } else if (textMovement == NSTabTextMovement) {
        NSInteger nextColumn = _editedColumn;
        NSInteger nextRow = _editedRow;

        do {
            nextColumn++;
            if (nextColumn >= [_tableColumns count]) {
                nextColumn = 0;
                nextRow++;
                if (nextRow >= numberOfRows)
                    nextRow = 0;
            }

            if ([[_tableColumns objectAtIndex: nextColumn] isEditable])
                break;
        } while (YES);

        [self selectRow: nextRow byExtendingSelection: NO];
        [self editColumn: nextColumn
                      row: nextRow
                withEvent: [[self window] currentEvent]
                   select: YES];
    } else if (textMovement == NSBacktabTextMovement) {
        NSInteger prevColumn = _editedColumn - 1;
        NSInteger prevRow = _editedRow;

        if (prevColumn < 0) {
            prevColumn = [_tableColumns count] - 1;
            prevRow -= 1;
            if (prevRow < 0)
                prevRow = numberOfRows - 1;
        }

        [self selectRow: prevRow byExtendingSelection: NO];
        [self editColumn: prevColumn
                      row: prevRow
                withEvent: [[self window] currentEvent]
                   select: YES];
    } else {
        _editedColumn = -1;
        _editedRow = -1;
    }
}

- (BOOL) delegateShouldEditTableColumn: (NSTableColumn *) tableColumn
                                   row: (NSInteger) row
{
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
    NSRange visibleRows;
    NSInteger drawThisRow, numberOfRows = [self numberOfRows];

    [self drawBackgroundInClipRect: clipRect];

    if (numberOfRows > 0) {
        [self highlightSelectionInClipRect: clipRect];

        visibleRows = [self rowsInRect: clipRect];
        if (visibleRows.length > 0) {
            drawThisRow = visibleRows.location;

            // FIX: Always drawing entire rows is inefficient.
            //      Should draw visible cells, only.
            while (drawThisRow < NSMaxRange(visibleRows) &&
                   drawThisRow < numberOfRows)
                [self drawRow: drawThisRow++ clipRect: clipRect];
        }
    }

    if ([self drawsGrid])
        [self drawGridInClipRect: clipRect];

    if (_draggingRow >= 0) {
        NSRect rowRect;
        [[NSColor blackColor] setStroke];
        if ([self numberOfRows] == 0)
            [NSBezierPath
                    strokeLineFromPoint: NSMakePoint(0, 0)
                                toPoint: NSMakePoint([self bounds].size.width,
                                                     0)];
        else {
            if (_draggingRow == [self numberOfRows]) {
                rowRect = NSIntersectionRect([self rectOfRow: _draggingRow - 1],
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
                rowRect = NSIntersectionRect([self rectOfRow: _draggingRow],
                                             [self visibleRect]);
                [NSBezierPath
                        strokeLineFromPoint: NSMakePoint(0, rowRect.origin.y)
                                    toPoint: NSMakePoint(rowRect.size.width,
                                                         rowRect.origin.y)];
            }
        }
    }
}

- (BOOL) delegateSelectionShouldChange {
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

- (void) noteColumnDidResizeWithOldWidth: (CGFloat) oldWidth {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSTableViewColumnDidResizeNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObjectsAndKeys:
                                                  [NSNumber numberWithFloat:
                                                                    oldWidth],
                                                  @"NSOldWidth", nil]];
    [self _writePersistentTableColumns];
}

- (BOOL) dataSourceCanSetObjectValue {
    return [_dataSource respondsToSelector: @selector
                        (tableView:setObjectValue:forTableColumn:row:)];
}

- (void) mouseDown: (NSEvent *) event {
    NSPoint location = [self convertPoint: [event locationInWindow]
                                 fromView: nil];
    NSInteger numberOfRows = [self numberOfRows];

    _clickedColumn = [self columnAtPoint: location];
    _clickedRow = [self rowAtPoint: location];

    if (_clickedRow < 0) { // click beyond the end of the table
        if (_editingCell != nil)
            [self textDidEndEditing: nil];
        [self selectRowIndexes: [NSIndexSet indexSet] byExtendingSelection: NO];
        [_selectedColumns removeAllObjects];
        return;
    }

    BOOL viewBased = [self _isViewBased];
    if (_clickedColumn < 0 && !viewBased)
        return;
    NSTableColumn *clickedColumnObject =
            _clickedColumn >= 0 ? [_tableColumns objectAtIndex: _clickedColumn]
                                : nil;

    if (!viewBased &&
        ![self delegateShouldSelectTableColumn: clickedColumnObject])
        return;
    if (![self delegateShouldSelectRow: _clickedRow])
        return;

    NSCell *clickedCell =
            viewBased ? nil
                      : [self _dataCellForTableColumn: clickedColumnObject
                                                  row: _clickedRow];

    [clickedCell setControlView: self];
    if ([clickedCell isKindOfClass: [NSButtonCell class]]) {
        [clickedCell
                setObjectValue:
                        [self dataSourceObjectValueForTableColumn:
                                        clickedColumnObject
                                                              row: _clickedRow]];

        if ([clickedCell trackMouse: event
                             inRect: [self frameOfCellAtColumn: _clickedColumn
                                                           row: _clickedRow]
                             ofView: self
                       untilMouseUp: YES]) {
            [clickedCell setNextState];
            NSNumber *value = nil;
            if ([clickedCell isKindOfClass: [NSPopUpButtonCell class]]) {
                value = [NSNumber
                        numberWithInt: [(NSPopUpButtonCell *) clickedCell
                                               indexOfSelectedItem]];
            } else {
                value = [NSNumber numberWithInt: [clickedCell state]];
            }
            [self dataSourceSetObjectValue: value
                            forTableColumn: clickedColumnObject
                                       row: _clickedRow];
            [self sendAction: [clickedCell action] to: [clickedCell target]];
        }

        [self setNeedsDisplay: YES];

        return;
    }

    // NSLog(@"click in col %d row %d", _clickedColumn, _clickedRow);
    // single click behavior
    if ([event clickCount] < 2) {
        if ([self delegateSelectionShouldChange] ==
            NO) // provide delegate opportunity
            return;

        if ([event modifierFlags] &
            NSAlternateKeyMask) {                    // extend/change selection
            if ([self isRowSelected: _clickedRow]) { // deselect previously
                                                     // selected?
                if ([self allowsEmptySelection] ||
                    [self numberOfSelectedColumns] > 1)
                    [self deselectRow: _clickedRow];
            } else if ([self allowsMultipleSelection]) {
                [self selectRowIndexes: [NSIndexSet
                                                indexSetWithIndex: _clickedRow]
                        byExtendingSelection: YES]; // add to selection
            }
        } else if ([event modifierFlags] & NSShiftKeyMask) {
            if ([self allowsMultipleSelection] && [self selectedRow] != -1) {
                NSInteger startRow = [self selectedRow];
                NSInteger endRow = _clickedRow;

                if (_clickedRow < startRow) {
                    endRow = startRow;
                    startRow = _clickedRow;
                }

                [self selectRowIndexes:
                                [NSIndexSet
                                        indexSetWithIndexesInRange:
                                                NSMakeRange(startRow,
                                                            endRow - startRow +
                                                                    1)]
                        byExtendingSelection: NO];
            } else
                [self selectRowIndexes: [NSIndexSet
                                                indexSetWithIndex: _clickedRow]
                        byExtendingSelection: NO];
        } else { // normal selection, allow for dragging
            BOOL dragging = NO;
            if ([_dataSource respondsToSelector: @selector
                             (tableView:writeRowsWithIndexes:toPasteboard:)]) {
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
                if ([rowIndexes containsIndex: _clickedRow] == NO)
                    rowIndexes = [NSIndexSet indexSetWithIndex: _clickedRow];

                NSPasteboard *pasteboard =
                        [NSPasteboard pasteboardWithName: NSDragPboard];
                if ([_dataSource tableView: self
                            writeRowsWithIndexes: rowIndexes
                                    toPasteboard: pasteboard] == NO)
                    dragging = NO;
                else {
                    NSImage *image = [[[NSImage alloc]
                            initWithSize: NSMakeSize(0, 0)] autorelease];
                    [self dragImage: image
                                    at: NSMakePoint(0, 0)
                                offset: NSMakeSize(0, 0)
                                 event: event
                            pasteboard: pasteboard
                                source: self
                             slideBack: YES];
                }
            }

            if (dragging == NO) {
                // normal selection, allow for dragging
                NSInteger firstClickedRow = _clickedRow;

                [self selectRowIndexes: [NSIndexSet
                                                indexSetWithIndex: _clickedRow]
                        byExtendingSelection: NO];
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
                            NSInteger startRow, endRow, i;

                            if (firstClickedRow > row) {
                                endRow = firstClickedRow;
                                startRow = row;
                            } else {
                                startRow = firstClickedRow;
                                endRow = row;
                            }

                            for (i = 0; i < numberOfRows; i++) {
                                if (i >= startRow && i <= endRow)
                                    [self selectRowIndexes:
                                                    [NSIndexSet
                                                            indexSetWithIndex:
                                                                    i]
                                            byExtendingSelection: YES];
                                else
                                    [self deselectRow: i];
                            }
                        }

                        [self noteSelectionIsChanging];
                    } while ([event type] != NSLeftMouseUp);
                }
            }
        }

        [self sendAction: [self action] to: [self target]];
    } else if ([event clickCount] == 2) {
        // nb this logic was backwards previously

        id binder = [clickedColumnObject _binderForBinding: @"value"
                                                    create: NO];
        BOOL interpretedAsEdit = NO;
        if (!viewBased && [[_tableColumns objectAtIndex: _clickedColumn] isEditable]) {
            if ([self dataSourceCanSetObjectValue] ||
                [binder allowsEditingForRow: _clickedRow]) {
                if (_clickedColumn != -1 && _clickedRow != -1) {
                    if ([self delegateShouldEditTableColumn:
                                        [_tableColumns
                                                objectAtIndex: _clickedColumn]
                                                        row: _clickedRow]) {
                        interpretedAsEdit = YES;
                        [self editColumn: [self clickedColumn]
                                      row: _clickedRow
                                withEvent: event
                                   select: YES];
                    }
                }
            }
        }
        if (!interpretedAsEdit)
            [self sendAction: [self doubleAction] to: [self target]];
    }
}

- (void) _tightenUpColumn: (NSTableColumn *) column {
    NSInteger i, numberOfRows = [self numberOfRows];
    CGFloat minWidth = 0.0, width;

    for (i = 0; i < numberOfRows; ++i) {
        NSCell *dataCell = [self _dataCellForTableColumn: column row: i];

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

    [column setMinWidth: minWidth];
}

- (void) sizeToFit {
    NSInteger i, count = [_tableColumns count];

    for (i = 0; i < count; ++i) {
        NSTableColumn *column = [_tableColumns objectAtIndex: i];

        [self _tightenUpColumn: column];
        [column setWidth: [column minWidth]];
    }

    [self tile];
}

- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL) isLocal {
    return isLocal ? _draggingSourceMaskLocal : _draggingSourceMaskRemote;
}

- (NSInteger) _getDraggedRow: (id<NSDraggingInfo>) info {
    NSPoint dragPoint = [self convertPoint: [info draggingLocation]
                                  fromView: nil];
    NSInteger draggedRow = [self rowAtPoint: dragPoint];
    if (-1 == draggedRow) {
        if (dragPoint.y >= [self rectOfRow: [self numberOfRows] - 1].origin.y) {
            draggedRow = [self numberOfRows];
        }
    }
    return draggedRow;
}

- (unsigned) _validateDraggedRow: (id<NSDraggingInfo>) info {
    BOOL result;
    NSInteger proposedRow = [self _getDraggedRow: info];

    if ([_dataSource
                respondsToSelector: @selector
                (tableView:validateDrop:proposedRow:proposedDropOperation:)]) {
        _retargetedDropRow = -1;
        if ((result = [_dataSource tableView: self
                                validateDrop: info
                                 proposedRow: proposedRow
                       proposedDropOperation: NSTableViewDropAbove]))
            _draggingRow = (_retargetedDropRow >= 0) ? _retargetedDropRow
                                                     : proposedRow;
        else
            _draggingRow = -1;
    }

    [self display];

    return result;
}

- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) sender {
    for (NSInteger i = 0; i < [[self _draggedTypes] count]; i++) {
        if ([[[sender draggingPasteboard] types]
                    containsObject: [[self _draggedTypes] objectAtIndex: i]])
            return [self _validateDraggedRow: sender];
    }
    return NSDragOperationNone;
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) sender {
    for (NSInteger i = 0; i < [[self _draggedTypes] count]; i++) {
        if ([[[sender draggingPasteboard] types]
                    containsObject: [[self _draggedTypes] objectAtIndex: i]])
            return [self _validateDraggedRow: sender];
    }
    return NSDragOperationNone;
}

- (void) draggingExited: (id<NSDraggingInfo>) sender {
    _draggingRow = -1;
    [self display];
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>) sender {
    _draggingRow = -1;
    [self display];
    return YES;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    return [_dataSource tableView: self
                       acceptDrop: sender
                              row: [self _getDraggedRow: sender]
                    dropOperation: NSTableViewDropAbove];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ %0x08lx tableColumns: %@>",
                                       [self class], self, _tableColumns];
}

- (void) _moveUp: (BOOL) up extend: (BOOL) extend {

    NSInteger rowToSelect = -1;

    if ([_selectedRowIndexes count] == 0)
        rowToSelect = 0;
    else if (up) {
        NSInteger first = [_selectedRowIndexes firstIndex];
        if (first > 0)
            rowToSelect = first - 1;
        else if (!extend)
            rowToSelect = first;
    } else {
        NSInteger last = [_selectedRowIndexes lastIndex];
        if (last < [self numberOfRows] - 1)
            rowToSelect = last + 1;
        else if (!extend)
            rowToSelect = last;
    }

    if (rowToSelect != -1) {
        [self selectRow: rowToSelect byExtendingSelection: extend];
        [self scrollRowToVisible: rowToSelect];
    }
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

- (void)_writePersistentTableColumns {
    if (!_autosaveTableColumns || [_autosaveName length] == 0)
        return;

    NSMutableArray *columns = [NSMutableArray arrayWithCapacity:
                                               [_tableColumns count]];
    NSUInteger index = 0;
    for (NSTableColumn *column in _tableColumns) {
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        [entry setObject: [NSNumber numberWithUnsignedInteger: index]
                  forKey: @"index"];
        if ([column identifier] != nil)
            [entry setObject: [column identifier] forKey: @"identifier"];
        [entry setObject: [NSNumber numberWithDouble: [column width]]
                  forKey: @"width"];
        [entry setObject: [NSNumber numberWithBool: [column isHidden]]
                  forKey: @"hidden"];
        [columns addObject: entry];
        index++;
    }

    NSString *key = [NSString stringWithFormat: @"NSTableView Columns %@",
                                               _autosaveName];
    [[NSUserDefaults standardUserDefaults] setObject: columns forKey: key];
}

- (void)_readPersistentTableColumns {
    if (!_autosaveTableColumns || [_autosaveName length] == 0 ||
        [_tableColumns count] == 0)
        return;

    NSString *key = [NSString stringWithFormat: @"NSTableView Columns %@",
                                               _autosaveName];
    NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey: key];
    if (![saved isKindOfClass: [NSArray class]] || [saved count] == 0)
        return;

    NSArray *originalColumns = [[_tableColumns copy] autorelease];
    NSMutableArray *remaining = [_tableColumns mutableCopy];
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:
                                               [_tableColumns count]];

    for (id savedEntry in saved) {
        if (![savedEntry isKindOfClass: [NSDictionary class]])
            continue;

        id identifier = [savedEntry objectForKey: @"identifier"];
        NSNumber *savedIndex = [savedEntry objectForKey: @"index"];
        NSTableColumn *column = nil;

        if (identifier != nil) {
            for (NSTableColumn *candidate in remaining) {
                if ([[candidate identifier] isEqual: identifier]) {
                    column = candidate;
                    break;
                }
            }
        }
        if (column == nil && [savedIndex respondsToSelector: @selector(integerValue)]) {
            NSInteger index = [savedIndex integerValue];
            if (index >= 0 && index < (NSInteger) [originalColumns count]) {
                NSTableColumn *candidate = [originalColumns objectAtIndex: index];
                if ([remaining containsObject: candidate])
                    column = candidate;
            }
        }
        if (column == nil)
            continue;

        NSNumber *width = [savedEntry objectForKey: @"width"];
        if ([width respondsToSelector: @selector(doubleValue)])
            [column setWidth: [width doubleValue]];
        NSNumber *hidden = [savedEntry objectForKey: @"hidden"];
        if ([hidden respondsToSelector: @selector(boolValue)])
            [column setHidden: [hidden boolValue]];

        [ordered addObject: column];
        [remaining removeObjectIdenticalTo: column];
    }

    [ordered addObjectsFromArray: remaining];
    [remaining release];

    if ([ordered count] == [_tableColumns count]) {
        [_tableColumns setArray: ordered];
        [_tableColumns makeObjectsPerformSelector: @selector(setTableView:)
                                       withObject: self];
        [self tile];
        [self reloadData];
        [_headerView setNeedsDisplay: YES];
    }
}

@end

@implementation NSTableView (ViewBasedAndUpdates)

- (void) beginUpdates {
    _updateCount++;
}

- (void) endUpdates {
    if (_updateCount > 0)
        _updateCount--;
    if (_updateCount == 0 && _updatesNeedReload) {
        _updatesNeedReload = NO;
        [self noteNumberOfRowsChanged];
        [self setNeedsDisplay: YES];
        [_headerView setNeedsDisplay: YES];
    }
}

- (void) _rowsChangedWithSelection: (NSIndexSet *) selection {
    if (![selection isEqualToIndexSet: _selectedRowIndexes])
        [self _setSelectedRowIndexes: selection];
    if ([self _rowViewItemAtRow: 0] == nil)
        [self _removeAllRowViews]; // the rows have moved
    if (_updateCount > 0)
        _updatesNeedReload = YES;
    else {
        [self noteNumberOfRowsChanged];
        [self setNeedsDisplay: YES];
        [_headerView setNeedsDisplay: YES];
    }
}

- (void) insertRowsAtIndexes: (NSIndexSet *) indexes
               withAnimation: (NSTableViewAnimationOptions) animationOptions {
    NSMutableIndexSet *selection = [NSMutableIndexSet indexSet];
    NSUInteger count = [indexes count];
    if (count == 0)
        return;
    NSUInteger *inserted = NSZoneMalloc(NULL, sizeof(NSUInteger) * count);
    [indexes getIndexes: inserted maxCount: count inIndexRange: NULL];

    NSUInteger s = [_selectedRowIndexes firstIndex];
    while (s != NSNotFound) {
        NSUInteger n = s, i;
        for (i = 0; i < count; i++) {
            // indexes are positions in the final state
            if (inserted[i] <= n)
                n++;
        }
        [selection addIndex: n];
        s = [_selectedRowIndexes indexGreaterThanIndex: s];
    }
    NSZoneFree(NULL, inserted);
    [self _rowsChangedWithSelection: selection];
}

- (void) removeRowsAtIndexes: (NSIndexSet *) indexes
               withAnimation: (NSTableViewAnimationOptions) animationOptions {
    NSMutableIndexSet *selection = [NSMutableIndexSet indexSet];
    if ([indexes count] == 0)
        return;

    NSUInteger s = [_selectedRowIndexes firstIndex];
    while (s != NSNotFound) {
        if (![indexes containsIndex: s]) {
            NSUInteger removedBefore =
                    s > 0 ? [indexes countOfIndexesInRange: NSMakeRange(0, s)]
                          : 0;
            [selection addIndex: s - removedBefore];
        }
        s = [_selectedRowIndexes indexGreaterThanIndex: s];
    }
    [self _rowsChangedWithSelection: selection];
}

- (void) moveRowAtIndex: (NSInteger) oldIndex toIndex: (NSInteger) newIndex {
    if (oldIndex == newIndex)
        return;
    NSMutableIndexSet *selection = [NSMutableIndexSet indexSet];
    NSUInteger s = [_selectedRowIndexes firstIndex];
    while (s != NSNotFound) {
        NSInteger n = (NSInteger) s;
        if (n == oldIndex)
            n = newIndex;
        else {
            if (n > oldIndex)
                n--;
            if (n >= newIndex)
                n++;
        }
        [selection addIndex: n];
        s = [_selectedRowIndexes indexGreaterThanIndex: s];
    }
    [self _rowsChangedWithSelection: selection];
}

- (void) reloadDataForRowIndexes: (NSIndexSet *) rowIndexes
                    columnIndexes: (NSIndexSet *) columnIndexes {
    if ([self _isViewBased]) {
        [self _removeRowViewsAtIndexes: rowIndexes];
        [self setNeedsDisplay: YES];
        return;
    }
    NSInteger numberOfColumns = [_tableColumns count];
    NSUInteger row = [rowIndexes firstIndex];
    while (row != NSNotFound) {
        NSUInteger column = [columnIndexes firstIndex];
        while (column != NSNotFound) {
            if (column < numberOfColumns)
                [self setNeedsDisplayInRect: [self frameOfCellAtColumn: column
                                                                   row: row]];
            column = [columnIndexes indexGreaterThanIndex: column];
        }
        row = [rowIndexes indexGreaterThanIndex: row];
    }
}

- (NSIndexSet *) columnIndexesInRect: (NSRect) rect {
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    NSInteger i, count = [_tableColumns count];
    CGFloat x = 0;

    if (NSIsEmptyRect(rect))
        return result;
    for (i = 0; i < count; i++) {
        CGFloat width = [[_tableColumns objectAtIndex: i] width] +
                        _intercellSpacing.width;
        if (x < NSMaxX(rect) && x + width > NSMinX(rect))
            [result addIndex: i];
        x += width;
    }
    return result;
}

- (NSTableViewColumnAutoresizingStyle) columnAutoresizingStyle {
    return _columnAutoresizingStyle;
}

- (void) setColumnAutoresizingStyle: (NSTableViewColumnAutoresizingStyle) style {
    _columnAutoresizingStyle = style;
    _autoresizesAllColumnsToFit =
            (style == NSTableViewUniformColumnAutoresizingStyle);
}

- (NSTableViewRowSizeStyle) rowSizeStyle {
    return _rowSizeStyle;
}

- (void) setRowSizeStyle: (NSTableViewRowSizeStyle) style {
    _rowSizeStyle = style;
    switch (style) {
    case NSTableViewRowSizeStyleSmall:
        [self setRowHeight: 20.0];
        break;
    case NSTableViewRowSizeStyleMedium:
    case NSTableViewRowSizeStyleDefault:
        [self setRowHeight: 25.0];
        break;
    case NSTableViewRowSizeStyleLarge:
        [self setRowHeight: 30.0];
        break;
    default:
        break;
    }
}

- (BOOL) floatsGroupRows {
    return _floatsGroupRows;
}

- (void) setFloatsGroupRows: (BOOL) flag {
    _floatsGroupRows = flag;
    [self setNeedsDisplay: YES];
}

- (BOOL) usesAutomaticRowHeights {
    return _usesAutomaticRowHeights;
}

- (void) setUsesAutomaticRowHeights: (BOOL) flag {
    _usesAutomaticRowHeights = flag;
}

- (void) setDraggingDestinationFeedbackStyle:
        (NSTableViewDraggingDestinationFeedbackStyle) style {
    _draggingDestinationFeedbackStyle = style;
}

- (void) setDraggingSourceOperationMask: (NSDragOperation) mask
                               forLocal: (BOOL) isLocal {
    if (isLocal)
        _draggingSourceMaskLocal = mask;
    else
        _draggingSourceMaskRemote = mask;
}

- (void) setDropRow: (NSInteger) row
      dropOperation: (NSTableViewDropOperation) dropOperation {
    _retargetedDropRow = row;
    _retargetedDropOperation = dropOperation;
    if (row >= 0)
        _draggingRow = row;
}

- (BOOL) canDragRowsWithIndexes: (NSIndexSet *) rowIndexes
                        atPoint: (NSPoint) mouseDownPoint {
    return [rowIndexes count] > 0;
}

- (NSImage *) dragImageForRowsWithIndexes: (NSIndexSet *) dragRows
                             tableColumns: (NSArray *) tableColumns
                                    event: (NSEvent *) dragEvent
                                   offset: (NSPointPointer) dragImageOffset {
    NSRect unionRect = NSZeroRect;
    NSUInteger row = [dragRows firstIndex];
    NSInteger numberOfRows = [self numberOfRows];

    while (row != NSNotFound) {
        if ((NSInteger) row < numberOfRows) {
            NSRect rect = [self rectOfRow: row];
            unionRect = NSIsEmptyRect(unionRect)
                                ? rect
                                : NSUnionRect(unionRect, rect);
        }
        row = [dragRows indexGreaterThanIndex: row];
    }

    if (dragImageOffset != NULL)
        *dragImageOffset = NSZeroPoint;
    if (NSIsEmptyRect(unionRect))
        return [[[NSImage alloc] initWithSize: NSMakeSize(1, 1)] autorelease];

    NSImage *image = [[[NSImage alloc] initWithSize: unionRect.size] autorelease];
    [image setFlipped: YES];
    [image lockFocus];
    row = [dragRows firstIndex];
    while (row != NSNotFound) {
        if ((NSInteger) row < numberOfRows) {
            NSRect rect = [self rectOfRow: row];
            [NSGraphicsContext saveGraphicsState];
            NSAffineTransform *transform = [NSAffineTransform transform];
            [transform translateXBy: -unionRect.origin.x
                                yBy: -unionRect.origin.y];
            [transform concat];
            [self drawRow: row clipRect: rect];
            [NSGraphicsContext restoreGraphicsState];
        }
        row = [dragRows indexGreaterThanIndex: row];
    }
    [image unlockFocus];
    return image;
}

- (NSInteger) rowForView: (NSView *) view {
    NSInteger row = [self _rowOfRowViewContaining: view column: NULL];
    if (row >= 0)
        return row;
    // Cell based table: only the field editor of the cell being edited is a
    // subview that maps to a row.
    NSView *v = view;
    while (v != nil && v != self) {
        if (v == (NSView *) _currentEditor)
            return _editedRow;
        v = [v superview];
    }
    return -1;
}

- (NSInteger) columnForView: (NSView *) view {
    NSInteger column;
    if ([self _rowOfRowViewContaining: view column: &column] >= 0)
        return column;
    NSView *v = view;
    while (v != nil && v != self) {
        if (v == (NSView *) _currentEditor)
            return _editedColumn;
        v = [v superview];
    }
    return -1;
}

- (id) makeViewWithIdentifier: (NSUserInterfaceItemIdentifier) identifier
                        owner: (id) owner {
    NSView *reusable = [self _reusableViewWithIdentifier: identifier];
    if (reusable != nil)
        return reusable;

    NSNib *nib = [_registeredNibs objectForKey: identifier];
    if (nib == nil)
        return nil;

    NSArray *objects = nil;
    if (![nib instantiateNibWithOwner: owner topLevelObjects: &objects])
        return nil;
    for (id object in objects) {
        if ([object isKindOfClass: [NSView class]]) {
            if ([object identifier] == nil)
                [object setIdentifier: identifier];
            return object;
        }
    }
    return nil;
}

- (NSTableRowView *) rowViewAtRow: (NSInteger) row
                   makeIfNecessary: (BOOL) makeIfNecessary {
    return [self _rowViewAtRow: row makeIfNecessary: makeIfNecessary];
}

- (id) viewAtColumn: (NSInteger) column
                row: (NSInteger) row
    makeIfNecessary: (BOOL) makeIfNecessary {
    return [self _cellViewAtColumn: column
                               row: row
                   makeIfNecessary: makeIfNecessary];
}

static const char NSTableViewDisallowsTypeSelectKey;

- (BOOL) allowsTypeSelect {
    return ![objc_getAssociatedObject(self, &NSTableViewDisallowsTypeSelectKey)
            boolValue];
}

- (void) setAllowsTypeSelect: (BOOL) allowsTypeSelect {
    objc_setAssociatedObject(self, &NSTableViewDisallowsTypeSelectKey,
                             allowsTypeSelect ? nil : [NSNumber numberWithBool: YES],
                             OBJC_ASSOCIATION_RETAIN);
}

- (void) enumerateAvailableRowViewsUsingBlock:
        (void (^)(NSTableRowView *rowView, NSInteger row)) handler {
    [self _enumerateRowViewsUsingBlock: handler];
}

- (void) registerNib: (NSNib *) nib
       forIdentifier: (NSUserInterfaceItemIdentifier) identifier {
    if (identifier == nil)
        return;
    if (nib == nil) {
        [_registeredNibs removeObjectForKey: identifier];
        return;
    }
    if (_registeredNibs == nil)
        _registeredNibs = [[NSMutableDictionary alloc] init];
    [_registeredNibs setObject: nib forKey: identifier];
}

- (NSDictionary *) registeredNibsByIdentifier {
    if ([_registeredNibs count] == 0)
        return nil;
    return [[_registeredNibs copy] autorelease];
}

- (void) didAddRowView: (NSTableRowView *) rowView forRow: (NSInteger) row {
    // Hook for subclasses; the base implementation does nothing.
}

- (void) didRemoveRowView: (NSTableRowView *) rowView forRow: (NSInteger) row {
    // Hook for subclasses; the base implementation does nothing.
}

- (BOOL) textShouldBeginEditing: (NSText *) textObject {
    if ([_delegate respondsToSelector: @selector(control:
                                               textShouldBeginEditing:)])
        return [_delegate control: self textShouldBeginEditing: textObject];
    return YES;
}

- (BOOL) textShouldEndEditing: (NSText *) textObject {
    if ([_delegate respondsToSelector: @selector(control:
                                               textShouldEndEditing:)])
        return [_delegate control: self textShouldEndEditing: textObject];
    return YES;
}

@end

@implementation NSTableView (Bindings)

@end
