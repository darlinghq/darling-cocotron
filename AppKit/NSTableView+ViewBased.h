#import <AppKit/NSTableView.h>

#import <AppKit/NSTableRowView.h>

// View based tables: the delegate supplies a view for each cell. The table
// keeps a row view, holding the cell views, for every row that shows.
@interface NSTableView (ViewBased)
- (BOOL) _isViewBased;
- (void) _updateRowViews;
- (void) _updateRowViewSelection;
- (void) _removeAllRowViews;
- (void) _removeRowViewsAtIndexes: (NSIndexSet *) rows;
- (NSTableRowView *) _rowViewAtRow: (NSInteger) row
                   makeIfNecessary: (BOOL) make;
- (NSView *) _cellViewAtColumn: (NSInteger) column
                           row: (NSInteger) row
               makeIfNecessary: (BOOL) make;
- (NSInteger) _rowOfRowViewContaining: (NSView *) view
                               column: (NSInteger *) column;
- (void) _enumerateRowViewsUsingBlock: (void (^)(NSTableRowView *rowView,
                                                 NSInteger row)) block;
- (NSView *) _reusableViewWithIdentifier: (NSString *) identifier;

// What an outline view does differently.
- (id) _rowViewItemAtRow: (NSInteger) row;
- (NSInteger) _rowOfRowViewItem: (id) item;
- (NSView *) _delegateViewForTableColumn: (NSTableColumn *) column
                                     row: (NSInteger) row;
- (NSTableRowView *) _delegateRowViewForRow: (NSInteger) row;
- (BOOL) _delegateIsGroupRow: (NSInteger) row;
- (void) _delegateDidAddRowView: (NSTableRowView *) rowView
                         forRow: (NSInteger) row;
- (void) _delegateDidRemoveRowView: (NSTableRowView *) rowView
                            forRow: (NSInteger) row;
- (NSRect) _frameOfDisclosureMarkerAtRow: (NSInteger) row;
- (void) _drawDisclosureMarkerAtRow: (NSInteger) row
                             inRect: (NSRect) rect
                             ofView: (NSView *) view;
@end

// The optional delegate methods of view based tables.
@interface NSObject (NSViewBasedTableDelegate)
- (NSView *) tableView: (NSTableView *) tableView
        viewForTableColumn: (NSTableColumn *) column
                       row: (NSInteger) row;
- (NSTableRowView *) tableView: (NSTableView *) tableView
                 rowViewForRow: (NSInteger) row;
- (BOOL) tableView: (NSTableView *) tableView isGroupRow: (NSInteger) row;
- (void) tableView: (NSTableView *) tableView
     didAddRowView: (NSTableRowView *) rowView
            forRow: (NSInteger) row;
- (void) tableView: (NSTableView *) tableView
        didRemoveRowView: (NSTableRowView *) rowView
                  forRow: (NSInteger) row;
- (NSView *) outlineView: (NSTableView *) outlineView
        viewForTableColumn: (NSTableColumn *) column
                      item: (id) item;
- (NSTableRowView *) outlineView: (NSTableView *) outlineView
                  rowViewForItem: (id) item;
- (BOOL) outlineView: (NSTableView *) outlineView isGroupItem: (id) item;
- (BOOL) outlineView: (NSTableView *) outlineView
        shouldShowOutlineCellForItem: (id) item;
- (void) outlineView: (NSTableView *) outlineView
       didAddRowView: (NSTableRowView *) rowView
              forRow: (NSInteger) row;
- (void) outlineView: (NSTableView *) outlineView
        didRemoveRowView: (NSTableRowView *) rowView
                  forRow: (NSInteger) row;
@end

@interface NSTableRowView (TableInternal)
- (id) viewAtColumn: (NSInteger) column;
- (void) _setCellViews: (NSArray *) views;
@end
