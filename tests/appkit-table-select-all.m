// Copyright (C) 2026 Lubos Dolezel
//
// NSTableView and NSOutlineView selectAll:: nothing happens where multiple selection is not
// allowed (the default), and the delegate is asked which rows may be selected. Observed on
// macOS 26.7.3; the program passes there.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Source : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate>
@end
@implementation Source
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return 6; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row { return @"x"; }
- (BOOL)tableView:(NSTableView *)t shouldSelectRow:(NSInteger)row { return row != 2; }
- (NSInteger)outlineView:(NSOutlineView *)o numberOfChildrenOfItem:(id)item { return item == nil ? 4 : 0; }
- (id)outlineView:(NSOutlineView *)o child:(NSInteger)i ofItem:(id)item { return [NSString stringWithFormat:@"%ld", (long)i]; }
- (BOOL)outlineView:(NSOutlineView *)o isItemExpandable:(id)item { return NO; }
- (id)outlineView:(NSOutlineView *)o objectValueForTableColumn:(NSTableColumn *)c byItem:(id)item { return item; }
- (BOOL)outlineView:(NSOutlineView *)o shouldSelectItem:(id)item { return ![item isEqual:@"0"]; }
@end

static void checkTable(NSTableView *table, NSUInteger allowedCount, NSUInteger refused)
{
    [table addTableColumn:[[[NSTableColumn alloc] initWithIdentifier:@"c"] autorelease]];
    [table reloadData];
    CHECK(![table allowsMultipleSelection]);
    [table selectAll:nil];
    CHECK([table numberOfSelectedRows] == 0);
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
    [table selectAll:nil];
    CHECK([[table selectedRowIndexes] isEqual:[NSIndexSet indexSetWithIndex:1]]);
    [table setAllowsMultipleSelection:YES];
    [table selectAll:nil];
    CHECK((NSUInteger)[table numberOfSelectedRows] == allowedCount);
    CHECK(![[table selectedRowIndexes] containsIndex:refused]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Source *source = [[Source alloc] init];
        NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        table.dataSource = source;
        table.delegate = source;
        checkTable(table, 5, 2);
        NSOutlineView *outline = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        outline.dataSource = source;
        outline.delegate = source;
        checkTable(outline, 3, 0);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
