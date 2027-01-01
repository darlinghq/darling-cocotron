// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// An outline view keeps its columns, outline column and indentation through a keyed archive round trip.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static id roundTrip(id object)
{
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: object]];
}

@interface Source : NSObject <NSOutlineViewDataSource>
@end

@implementation Source

- (NSInteger) outlineView: (NSOutlineView *) outline numberOfChildrenOfItem: (id) item
{
    return [item isEqual: @"leaf"] ? 0 : 1;
}

- (id) outlineView: (NSOutlineView *) outline child: (NSInteger) index ofItem: (id) item
{
    return item == nil ? @"root" : @"leaf";
}

- (BOOL) outlineView: (NSOutlineView *) outline isItemExpandable: (id) item
{
    return [item isEqual: @"root"];
}

- (id) outlineView: (NSOutlineView *) outline objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item
{
    return item;
}

@end

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"tree"] autorelease];
    [outline addTableColumn: column];
    [outline setOutlineTableColumn: column];
    [outline setIndentationPerLevel: 23];
    [outline setRowHeight: 19];

    NSOutlineView *copy = roundTrip(outline);
    expect([copy isKindOfClass: [NSOutlineView class]] && [copy numberOfColumns] == 1, "the columns are kept");
    expect([copy numberOfColumns] == 1 && [copy outlineTableColumn] == [[copy tableColumns] objectAtIndex: 0] &&
           [[[copy outlineTableColumn] identifier] isEqual: @"tree"], "the outline column is kept");
    expect([copy indentationPerLevel] == 23 && [copy rowHeight] == 19, "the indentation and row height are kept");

    Source *source = [[[Source alloc] init] autorelease];
    NSTableColumn *second = [[[NSTableColumn alloc] initWithIdentifier: @"second"] autorelease];
    [outline addTableColumn: second];
    [outline setOutlineTableColumn: second];
    [outline setDataSource: source];
    [outline reloadData];
    CGFloat collapsed = [second width];
    [outline expandItem: @"root"];
    CGFloat expanded = [second width];
    expect(expanded > collapsed, "expanding widens the outline column");

    copy = roundTrip(outline);
    expect([copy numberOfColumns] == 2 && [[[copy outlineTableColumn] identifier] isEqual: @"second"],
           "a later outline column is kept");
    [copy setDataSource: source];
    [copy reloadData];
    [copy expandItem: @"root"];
    expect([[copy outlineTableColumn] width] == expanded, "the indentation is not added a second time");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
