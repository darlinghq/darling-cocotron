/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

@interface SafetyRowsDataSource : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSInteger rows;
    NSInteger lastHeightRow;
}
@end

@implementation SafetyRowsDataSource
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    return rows;
}

- (id) tableView: (NSTableView *) tableView objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return [NSString stringWithFormat: @"%ld", (long) row];
}

- (CGFloat) tableView: (NSTableView *) tableView heightOfRow: (NSInteger) row {
    lastHeightRow = row;
    return 20.0 + (CGFloat) row;
}
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    SafetyRowsDataSource *ds = [[SafetyRowsDataSource alloc] init];
    ds->rows = 0;
    ds->lastHeightRow = -1;

    NSTableView *table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: @"a"];
    [table addTableColumn: column];
    [table setAllowsMultipleSelection: YES];
    [table setDataSource: ds];

    [table reloadData];
    [table noteNumberOfRowsChanged];
    [table noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSet]];
    [table noteHeightOfRowsWithIndexesChanged: nil];

    NSEnumerator *emptyEnum = [table selectedRowEnumerator];
    expect([[emptyEnum allObjects] count] == 0, "empty table selectedRowEnumerator has 0 objects");

    BOOL raisedOutOfRangeZero = NO;
    @try {
        [table noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 0]];
    } @catch (NSException *ex) {
        raisedOutOfRangeZero = [[ex name] isEqual: NSInternalInconsistencyException];
    }
    expect(raisedOutOfRangeZero, "noteHeightOfRowsWithIndexesChanged: with index 0 on 0-row table raises NSInternalInconsistencyException");

    ds->rows = 5;
    [table reloadData];
    NSMutableIndexSet *selection = [[NSMutableIndexSet alloc] init];
    [selection addIndex: 1];
    [selection addIndex: 4];
    [table selectRowIndexes: selection byExtendingSelection: NO];
    [selection release];

    [table noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 1]];
    [table noteHeightOfRowsWithIndexesChanged: nil];

    BOOL raisedOutOfRangeNonEmpty = NO;
    @try {
        [table noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 5]];
    } @catch (NSException *ex) {
        raisedOutOfRangeNonEmpty = [[ex name] isEqual: NSInternalInconsistencyException];
    }
    expect(raisedOutOfRangeNonEmpty, "noteHeightOfRowsWithIndexesChanged: with index 5 on 5-row table raises NSInternalInconsistencyException");

    NSArray *selectedFive = [[table selectedRowEnumerator] allObjects];
    expect([selectedFive count] == 2, "selectedRowEnumerator returns 2 rows for 5-row table");
    if ([selectedFive count] == 2) {
        expect([[selectedFive objectAtIndex: 0] integerValue] == 1, "first selected row is 1");
        expect([[selectedFive objectAtIndex: 1] integerValue] == 4, "second selected row is 4");
    }

    ds->rows = 2;
    [table noteNumberOfRowsChanged];

    NSArray *selectedTwo = [[table selectedRowEnumerator] allObjects];
    expect([selectedTwo count] == 1, "selection shrinks to 1 row after shrinking to 2 rows");
    if ([selectedTwo count] == 1) {
        expect([[selectedTwo objectAtIndex: 0] integerValue] == 1, "remaining selected row is 1");
    }
    expect([[table selectedRowIndexes] isEqualToIndexSet: [NSIndexSet indexSetWithIndex: 1]],
           "selectedRowIndexes shrinks to {1}");

    ds->rows = -1;
    [table noteNumberOfRowsChanged];
    expect([[[table selectedRowEnumerator] allObjects] count] == 0,
           "negative numberOfRows does not wrap and clears selection");

    ds->rows = 0;
    [table noteNumberOfRowsChanged];
    [table noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSet]];
    expect([[[table selectedRowEnumerator] allObjects] count] == 0,
           "selectedRowEnumerator is empty after shrinking to 0 rows");

    [table release];

    ds->rows = 5;
    NSTableView *delegatedTable = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
    [delegatedTable addTableColumn: column];
    [delegatedTable setDataSource: ds];
    [delegatedTable setDelegate: ds];
    [delegatedTable reloadData];
    [delegatedTable noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 2]];
    expect(ds->lastHeightRow == 2, "delegate tableView:heightOfRow: is queried for changed row");
    [delegatedTable release];

    [column release];
    [ds release];
    [pool release];

    printf("tableview row heights safety: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
