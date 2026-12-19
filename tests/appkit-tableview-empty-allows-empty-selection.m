/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Probe-backed: macOS 26.1 (25B78), mac probe p13.
// NSTableView with allowsEmptySelection = NO keeps an empty selection when the
// table has 0 rows, while still falling back to row 0 when rows > 0.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

@interface EmptySelectionDataSource : NSObject <NSTableViewDataSource> {
@public
    NSInteger rows;
}
@end

@implementation EmptySelectionDataSource
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    return rows;
}

- (id) tableView: (NSTableView *) tableView
        objectValueForTableColumn: (NSTableColumn *) column
                              row: (NSInteger) row {
    return [NSString stringWithFormat: @"row %ld", (long) row];
}
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    [NSApplication sharedApplication];
    EmptySelectionDataSource *ds = [[EmptySelectionDataSource alloc] init];
    ds->rows = 0;

    NSTableView *table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: @"col"];
    [table addTableColumn: column];
    [table setDataSource: ds];
    [table setAllowsEmptySelection: NO];
    [table reloadData];

    [table deselectAll: nil];
    expect([[table selectedRowIndexes] count] == 0,
           "0 rows: deselectAll keeps selection count 0");
    expect([table selectedRow] == -1,
           "0 rows: deselectAll keeps selectedRow -1");

    [table selectRowIndexes: [NSIndexSet indexSet] byExtendingSelection: NO];
    expect([[table selectedRowIndexes] count] == 0,
           "0 rows: selectRowIndexes empty keeps selection count 0");
    expect([table selectedRow] == -1,
           "0 rows: selectRowIndexes empty keeps selectedRow -1");

    ds->rows = 3;
    [table reloadData];
    [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 2] byExtendingSelection: NO];
    expect([table selectedRow] == 2 && [[table selectedRowIndexes] count] == 1,
           "3 rows: row 2 selected");

    ds->rows = 0;
    [table reloadData];
    expect([[table selectedRowIndexes] count] == 0,
           "shrunk to 0 rows: reloadData clears selection count");
    expect([table selectedRow] == -1,
           "shrunk to 0 rows: reloadData sets selectedRow -1");

    ds->rows = 3;
    [table reloadData];
    expect([table selectedRow] == 0 && [[table selectedRowIndexes] count] == 1,
           "regrown to 3 rows: reloadData selects row 0");

    // Shrink and regrow via noteNumberOfRowsChanged.
    ds->rows = 0;
    [table noteNumberOfRowsChanged];
    expect([[table selectedRowIndexes] count] == 0 && [table selectedRow] == -1,
           "shrunk to 0 rows: noteNumberOfRowsChanged leaves empty selection");
    ds->rows = 3;
    [table noteNumberOfRowsChanged];
    expect([table selectedRow] == 0 && [[table selectedRowIndexes] count] == 1,
           "regrown to 3 rows: noteNumberOfRowsChanged selects row 0");

    // Created with 0 rows, then grown.
    NSTableView *table2 = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
    NSTableColumn *column2 = [[NSTableColumn alloc] initWithIdentifier: @"col"];
    [table2 addTableColumn: column2];
    ds->rows = 0;
    [table2 setDataSource: ds];
    [table2 setAllowsEmptySelection: NO];
    [table2 reloadData];
    expect([[table2 selectedRowIndexes] count] == 0 && [table2 selectedRow] == -1,
           "created with 0 rows: empty selection");
    ds->rows = 3;
    [table2 reloadData];
    expect([table2 selectedRow] == 0 && [[table2 selectedRowIndexes] count] == 1,
           "created empty, grown to 3: reloadData selects row 0");

    NSTableView *table3 = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
    NSTableColumn *column3 = [[NSTableColumn alloc] initWithIdentifier: @"col"];
    [table3 addTableColumn: column3];
    ds->rows = 0;
    [table3 setDataSource: ds];
    [table3 setAllowsEmptySelection: NO];
    [table3 reloadData];
    ds->rows = 3;
    [table3 noteNumberOfRowsChanged];
    expect([table3 selectedRow] == 0 && [[table3 selectedRowIndexes] count] == 1,
           "created empty, grown to 3: noteNumberOfRowsChanged selects row 0");

    // Keeps the pre-change behaviour, not probed: a selected column survives reloadData.
    [table3 setAllowsColumnSelection: YES];
    [table3 selectColumnIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];
    [table3 reloadData];
    expect([[table3 selectedColumnIndexes] containsIndex: 0],
           "3 rows: selected column survives reloadData");

    [table3 release];
    [column3 release];
    [table2 release];
    [column2 release];
    [table release];
    [column release];
    [ds release];
    [pool release];

    printf("tableview empty allowsEmptySelection: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
