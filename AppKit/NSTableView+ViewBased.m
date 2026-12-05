#import "NSTableView+ViewBased.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSImageView.h>
#import <AppKit/NSTableCellView.h>
#import <AppKit/NSTableColumn.h>
#import <AppKit/NSTableRowView.h>
#import <AppKit/NSText.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSWindow.h>
#import <objc/runtime.h>

@interface NSTableView (ViewBasedDataSource)
- (id) dataSourceObjectValueForTableColumn: (NSTableColumn *) tableColumn
                                       row: (NSInteger) row;
@end

// The triangle of an expandable row. The outline view itself handles clicks.
@interface _NSTableDisclosureMarkerView : NSView {
@public
    NSTableView *_tableView;
    NSInteger _row;
}
@end

@implementation _NSTableDisclosureMarkerView

- (BOOL) isFlipped {
    return YES;
}

- (NSView *) hitTest: (NSPoint) point {
    return nil;
}

- (void) drawRect: (NSRect) rect {
    [_tableView _drawDisclosureMarkerAtRow: _row
                                    inRect: [self bounds]
                                    ofView: self];
}

@end

@interface _NSTableRow : NSObject {
@public
    NSInteger _row;
    id _item;
    NSTableRowView *_rowView;
    NSMutableArray *_cellViews; // by column, NSNull where there is none
    _NSTableDisclosureMarkerView *_marker;
}
@end

@implementation _NSTableRow

- (void) dealloc {
    [_item release];
    [_rowView release];
    [_cellViews release];
    [_marker release];
    [super dealloc];
}

@end

@interface _NSTableRows : NSObject {
@public
    NSMutableArray *_rows;
    NSMutableDictionary *_reusableViews; // identifier -> views
    BOOL _updating;
}
@end

@implementation _NSTableRows

- (id) init {
    _rows = [[NSMutableArray alloc] init];
    _reusableViews = [[NSMutableDictionary alloc] init];
    return self;
}

- (void) dealloc {
    [_rows release];
    [_reusableViews release];
    [super dealloc];
}

@end

static const char NSTableViewRowsKey;

static _NSTableRows *tableRows(NSTableView *table, BOOL create) {
    _NSTableRows *rows = objc_getAssociatedObject(table, &NSTableViewRowsKey);
    if (rows == nil && create) {
        rows = [[_NSTableRows alloc] init];
        objc_setAssociatedObject(table, &NSTableViewRowsKey, rows,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [rows release];
    }
    return rows;
}

static _NSTableRow *rowRecord(NSTableView *table, NSInteger row) {
    for (_NSTableRow *record in tableRows(table, NO)->_rows)
        if (record->_row == row)
            return record;
    return nil;
}

@implementation NSTableView (ViewBased)

- (BOOL) _isViewBased {
    return [_delegate respondsToSelector: @selector(tableView:
                                                  viewForTableColumn:row:)];
}

#pragma mark Differences in an outline view

- (id) _rowViewItemAtRow: (NSInteger) row {
    return nil;
}

- (NSInteger) _rowOfRowViewItem: (id) item {
    return -1;
}

- (NSView *) _delegateViewForTableColumn: (NSTableColumn *) column
                                     row: (NSInteger) row
{
    return [_delegate tableView: self viewForTableColumn: column row: row];
}

- (NSTableRowView *) _delegateRowViewForRow: (NSInteger) row {
    if ([_delegate respondsToSelector: @selector(tableView:rowViewForRow:)])
        return [_delegate tableView: self rowViewForRow: row];
    return nil;
}

- (BOOL) _delegateIsGroupRow: (NSInteger) row {
    return [_delegate respondsToSelector: @selector(tableView:isGroupRow:)] &&
           [_delegate tableView: self isGroupRow: row];
}

- (void) _delegateDidAddRowView: (NSTableRowView *) rowView
                         forRow: (NSInteger) row
{
    if ([_delegate respondsToSelector: @selector(tableView:
                                               didAddRowView:forRow:)])
        [_delegate tableView: self didAddRowView: rowView forRow: row];
}

- (void) _delegateDidRemoveRowView: (NSTableRowView *) rowView
                            forRow: (NSInteger) row
{
    if ([_delegate respondsToSelector: @selector(tableView:
                                               didRemoveRowView:forRow:)])
        [_delegate tableView: self didRemoveRowView: rowView forRow: row];
}

- (NSRect) _frameOfDisclosureMarkerAtRow: (NSInteger) row {
    return NSZeroRect;
}

- (void) _drawDisclosureMarkerAtRow: (NSInteger) row
                             inRect: (NSRect) rect
                             ofView: (NSView *) view
{
}

#pragma mark Row views

- (NSView *) _reusableViewWithIdentifier: (NSString *) identifier {
    if (identifier == nil)
        return nil;
    _NSTableRows *state = tableRows(self, NO);
    NSMutableArray *views =
            state != nil ? [state->_reusableViews objectForKey: identifier]
                         : nil;
    NSView *view = [[[views lastObject] retain] autorelease];
    if (view != nil) {
        [views removeLastObject];
        [view prepareForReuse];
    }
    return view;
}

- (void) _keepViewForReuse: (NSView *) view {
    NSString *identifier = [view identifier];
    _NSTableRows *state = tableRows(self, YES);

    [view removeFromSuperview];
    if ([identifier length] == 0)
        return;
    NSMutableArray *views = [state->_reusableViews objectForKey: identifier];
    if (views == nil) {
        views = [NSMutableArray array];
        [state->_reusableViews setObject: views forKey: identifier];
    }
    if ([views count] < 64)
        [views addObject: view];
}

- (void) _removeRowRecord: (_NSTableRow *) record {
    _NSTableRows *state = tableRows(self, YES);

    [[record retain] autorelease];
    [state->_rows removeObjectIdenticalTo: record];
    [record->_marker removeFromSuperview];
    [record->_rowView removeFromSuperview];
    [self didRemoveRowView: record->_rowView forRow: record->_row];
    [self _delegateDidRemoveRowView: record->_rowView forRow: record->_row];
    [record->_rowView _setCellViews: nil];
    for (id view in record->_cellViews)
        if (view != [NSNull null])
            [self _keepViewForReuse: view];
    [self _keepViewForReuse: record->_rowView];
}

- (void) _layOutRowRecord: (_NSTableRow *) record {
    NSRect rowRect = [self rectOfRow: record->_row];
    NSInteger column, count = [record->_cellViews count];

    if (!NSEqualRects([record->_rowView frame], rowRect))
        [record->_rowView setFrame: rowRect];

    for (column = 0; column < count; column++) {
        NSView *view = [record->_cellViews objectAtIndex: column];
        if ((id) view == [NSNull null])
            continue;
        NSRect frame = [self frameOfCellAtColumn: column row: record->_row];
        // The space between the cells is around them.
        frame = NSInsetRect(frame, _intercellSpacing.width / 2,
                            _intercellSpacing.height / 2);
        frame.origin.x -= rowRect.origin.x;
        frame.origin.y -= rowRect.origin.y;
        frame.size.width = MAX(frame.size.width, 0);
        frame.size.height = MAX(frame.size.height, 0);
        if (!NSEqualRects([view frame], frame))
            [view setFrame: frame];
    }

    NSRect marker = [self _frameOfDisclosureMarkerAtRow: record->_row];
    if (NSIsEmptyRect(marker)) {
        [record->_marker removeFromSuperview];
        [record->_marker release];
        record->_marker = nil;
        return;
    }
    marker.origin.x -= rowRect.origin.x;
    marker.origin.y -= rowRect.origin.y;
    if (record->_marker == nil) {
        record->_marker =
                [[_NSTableDisclosureMarkerView alloc] initWithFrame: marker];
        record->_marker->_tableView = self;
        record->_marker->_row = record->_row;
        [record->_rowView addSubview: record->_marker];
    } else if (!NSEqualRects([record->_marker frame], marker))
        [record->_marker setFrame: marker];
    record->_marker->_row = record->_row;
}

- (void) _updateSelectionOfRowRecord: (_NSTableRow *) record {
    NSResponder *first = [[self window] firstResponder];
    BOOL emphasized =
            [[self window] isKeyWindow] &&
            (first == self || ([first isKindOfClass: [NSView class]] &&
                               [(NSView *) first isDescendantOf: self]));
    BOOL selected = [self isRowSelected: record->_row];

    if ([record->_rowView isEmphasized] != emphasized)
        [record->_rowView setEmphasized: emphasized];
    if ([record->_rowView isSelected] != selected)
        [record->_rowView setSelected: selected];

    NSBackgroundStyle style = [record->_rowView interiorBackgroundStyle];
    for (id view in record->_cellViews)
        if ([view respondsToSelector: @selector(setBackgroundStyle:)] &&
            [view backgroundStyle] != style)
            [view setBackgroundStyle: style];
}

- (_NSTableRow *) _makeRowRecordForRow: (NSInteger) row {
    _NSTableRows *state = tableRows(self, YES);
    _NSTableRow *record = [[[_NSTableRow alloc] init] autorelease];
    NSTableRowView *rowView = [self _delegateRowViewForRow: row];

    if (rowView == nil)
        rowView = [self makeViewWithIdentifier: NSTableViewRowViewKey
                                         owner: _delegate];
    if (![rowView isKindOfClass: [NSTableRowView class]]) {
        rowView = [[[NSTableRowView alloc] initWithFrame: NSZeroRect]
                autorelease];
        [rowView setIdentifier: NSTableViewRowViewKey];
    }
    record->_row = row;
    record->_item = [[self _rowViewItemAtRow: row] retain];
    record->_rowView = [rowView retain];
    record->_cellViews = [[NSMutableArray alloc] init];
    [rowView setFrame: [self rectOfRow: row]];
    [rowView setSelectionHighlightStyle: [self selectionHighlightStyle]];
    [rowView setGroupRowStyle: [self _delegateIsGroupRow: row]];

    for (NSTableColumn *column in _tableColumns) {
        NSView *view = [self _delegateViewForTableColumn: column row: row];

        if ([view respondsToSelector: @selector(setObjectValue:)] &&
            [view respondsToSelector: @selector(objectValue)] &&
            [(NSTableCellView *) view objectValue] == nil) {
            id value = [self dataSourceObjectValueForTableColumn: column
                                                             row: row];
            if (value != nil)
                [(NSTableCellView *) view setObjectValue: value];
        }
        [record->_cellViews addObject: view != nil ? (id) view : [NSNull null]];
        if (view != nil)
            [rowView addSubview: view];
    }
    [rowView _setCellViews: record->_cellViews];
    [state->_rows addObject: record];

    [self _layOutRowRecord: record];
    [self addSubview: rowView];
    [self _updateSelectionOfRowRecord: record];
    [self didAddRowView: rowView forRow: row];
    [self _delegateDidAddRowView: rowView forRow: row];
    return record;
}

// Gives the rows that show their views, and takes away the others'.
- (void) _updateRowViews {
    _NSTableRows *state = tableRows(self, NO);

    if (![self _isViewBased]) {
        if (state != nil && [state->_rows count] > 0)
            [self _removeAllRowViews];
        return;
    }
    state = tableRows(self, YES);
    if (state->_updating)
        return;
    state->_updating = YES;
    @try {
        [self _updateRowViewsInState: state];
    } @finally {
        state->_updating = NO;
    }
}

- (void) _updateRowViewsInState: (_NSTableRows *) state {
    NSInteger numberOfRows = [self numberOfRows];
    NSRect visibleRect = [self window] != nil ? [self visibleRect] : NSZeroRect;
    NSRange visible = NSMakeRange(0, 0);
    if (numberOfRows > 0 && !NSIsEmptyRect(visibleRect))
        visible = [self rowsInRect: visibleRect];
    NSMutableIndexSet *missing =
            [NSMutableIndexSet indexSetWithIndexesInRange: visible];

    for (_NSTableRow *record in [[state->_rows copy] autorelease]) {
        NSInteger row = record->_item != nil
                                ? [self _rowOfRowViewItem: record->_item]
                                : record->_row;
        if (row < 0 || row >= numberOfRows ||
            !NSLocationInRange(row, visible) || ![missing containsIndex: row] ||
            [record->_cellViews count] != [_tableColumns count]) {
            [self _removeRowRecord: record];
            continue;
        }
        record->_row = row;
        [missing removeIndex: row];
    }

    NSUInteger row = [missing firstIndex];
    for (; row != NSNotFound; row = [missing indexGreaterThanIndex: row])
        [self _makeRowRecordForRow: row];

    for (_NSTableRow *record in [[state->_rows copy] autorelease]) {
        [self _layOutRowRecord: record];
        [self _updateSelectionOfRowRecord: record];
    }
}

- (void) _updateRowViewSelection {
    _NSTableRows *state = tableRows(self, NO);
    if (state == nil)
        return;
    for (_NSTableRow *record in [[state->_rows copy] autorelease])
        [self _updateSelectionOfRowRecord: record];
}

- (void) _removeAllRowViews {
    _NSTableRows *state = tableRows(self, NO);
    if (state == nil)
        return;
    for (_NSTableRow *record in [[state->_rows copy] autorelease])
        [self _removeRowRecord: record];
}

- (void) _removeRowViewsAtIndexes: (NSIndexSet *) rows {
    _NSTableRows *state = tableRows(self, NO);
    if (state == nil)
        return;
    for (_NSTableRow *record in [[state->_rows copy] autorelease])
        if ([rows containsIndex: record->_row])
            [self _removeRowRecord: record];
}

- (NSTableRowView *) _rowViewAtRow: (NSInteger) row
                   makeIfNecessary: (BOOL) make
{
    if (tableRows(self, NO) == nil && !make)
        return nil;
    _NSTableRow *record = tableRows(self, NO) ? rowRecord(self, row) : nil;
    if (record == nil && make && row >= 0 && row < [self numberOfRows] &&
        [self _isViewBased])
        record = [self _makeRowRecordForRow: row];
    return record != nil ? record->_rowView : nil;
}

- (NSView *) _cellViewAtColumn: (NSInteger) column
                           row: (NSInteger) row
               makeIfNecessary: (BOOL) make
{
    return [[self _rowViewAtRow: row
                makeIfNecessary: make] viewAtColumn: column];
}

- (NSInteger) _rowOfRowViewContaining: (NSView *) view
                               column: (NSInteger *) column
{
    _NSTableRows *state = tableRows(self, NO);
    if (column != NULL)
        *column = -1;
    if (state == nil)
        return -1;
    for (_NSTableRow *record in state->_rows) {
        if (![view isDescendantOf: record->_rowView])
            continue;
        NSInteger i, count = [record->_cellViews count];
        for (i = 0; column != NULL && i < count; i++) {
            id cellView = [record->_cellViews objectAtIndex: i];
            if (cellView != [NSNull null] && [view isDescendantOf: cellView])
                *column = i;
        }
        return record->_row;
    }
    return -1;
}

- (void) _enumerateRowViewsUsingBlock: (void (^)(NSTableRowView *rowView,
                                                 NSInteger row)) block
{
    _NSTableRows *state = tableRows(self, NO);
    if (state == nil)
        return;
    for (_NSTableRow *record in [[state->_rows copy] autorelease])
        block(record->_rowView, record->_row);
}

#pragma mark NSView

- (void) viewWillDraw {
    [self _updateRowViews];
    [super viewWillDraw];
}

// Clicks on a row select it, so they go to the table, except those on a
// control that works by itself and on text being edited.
- (NSView *) hitTest: (NSPoint) point {
    NSView *hit = [super hitTest: point];

    if (hit == nil || hit == self || tableRows(self, NO) == nil ||
        [self _rowOfRowViewContaining: hit column: NULL] < 0)
        return hit;
    for (NSView *view = hit; view != nil && view != self;
         view = [view superview]) {
        if ([view isKindOfClass: [NSText class]])
            return hit;
        if ([view isKindOfClass: [NSControl class]] &&
            ![view isKindOfClass: [NSTextField class]] &&
            ![view isKindOfClass: [NSImageView class]] &&
            [(NSControl *) view isEnabled])
            return hit;
    }
    return self;
}

@end
