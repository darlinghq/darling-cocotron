// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A table view in a scroll view keeps its columns, header, flags and look through a keyed archive round trip, so a view holding one can be copied.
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

@interface Controller : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation Controller

- (NSInteger) numberOfRowsInTableView: (NSTableView *) table
{
    return 2;
}

- (NSView *) tableView: (NSTableView *) table viewForTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
    return [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
}

- (void) pick: (id) sender
{
}

@end

// A nib that says which of the registered ones it is
@interface MarkerNib : NSNib
@end

@implementation MarkerNib

- (BOOL) instantiateWithOwner: (id) owner topLevelObjects: (NSArray **) objects
{
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [view setIdentifier: @"marker"];
    *objects = [NSArray arrayWithObject: view];
    return YES;
}

@end

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    Controller *controller = [[[Controller alloc] init] autorelease];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSArray *identifiers = [NSArray arrayWithObjects: @"first", @"second", nil];
    for (NSString *identifier in identifiers) {
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: identifier] autorelease];
        [column setTitle: [identifier capitalizedString]];
        [column setWidth: 80];
        [table addTableColumn: column];
    }
    [table setAllowsColumnReordering: NO];
    [table setAllowsColumnResizing: NO];
    [table setAllowsEmptySelection: NO];
    [table setAllowsMultipleSelection: YES];
    [table setAllowsColumnSelection: NO];
    [table setUsesAlternatingRowBackgroundColors: YES];
    [table setGridStyleMask: NSTableViewSolidVerticalGridLineMask | NSTableViewSolidHorizontalGridLineMask];
    [table setColumnAutoresizingStyle: NSTableViewNoColumnAutoresizing];
    [table setSelectionHighlightStyle: NSTableViewSelectionHighlightStyleNone];
    [table setRowHeight: 31];
    [table setIntercellSpacing: NSMakeSize(5, 7)];
    [table setBackgroundColor: [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1]];
    [table setGridColor: [NSColor colorWithCalibratedRed: 0 green: 0 blue: 1 alpha: 1]];
    [table setTarget: scroll];
    [table setAction: @selector(pick:)];
    [table setDoubleAction: @selector(selectAll:)];
    [table setAllowsTypeSelect: NO];
    [table setDraggingSourceOperationMask: NSDragOperationMove forLocal: YES];
    [table setDraggingSourceOperationMask: NSDragOperationCopy forLocal: NO];
    NSArray *order = [NSArray arrayWithObject: [NSSortDescriptor sortDescriptorWithKey: @"first" ascending: YES]];
    [table setSortDescriptors: order];
    NSNib *nib = [[[MarkerNib alloc] initWithNibData: [NSData dataWithBytes: "x" length: 1] bundle: nil] autorelease];
    [table registerNib: nib forIdentifier: @"cell"];
    [table setDataSource: controller];
    [table setDelegate: controller];
    [scroll setDocumentView: table];
    [table reloadData];
    [table viewAtColumn: 0 row: 0 makeIfNecessary: YES];
    expect([[table subviews] count] != 0, "the table has made a row view");

    NSScrollView *scrollCopy = roundTrip(scroll);
    NSTableView *copy = [scrollCopy documentView];
    expect([copy isKindOfClass: [NSTableView class]] && [copy numberOfColumns] == 2, "the table and its columns are kept");
    if ([copy numberOfColumns] == 2) {
        NSTableColumn *column = [[copy tableColumns] objectAtIndex: 1];
        expect([[column identifier] isEqual: @"second"] && [[column title] isEqual: @"Second"] && [column width] == 80 &&
               [column tableView] == copy, "a column is kept and belongs to the copy");
    }
    expect(![copy allowsColumnReordering] && ![copy allowsColumnResizing] && ![copy allowsEmptySelection] &&
           [copy allowsMultipleSelection] && ![copy allowsColumnSelection], "the selection and column flags are kept");
    expect([copy usesAlternatingRowBackgroundColors] && [copy gridStyleMask] == [table gridStyleMask] &&
           [copy columnAutoresizingStyle] == NSTableViewNoColumnAutoresizing &&
           [copy selectionHighlightStyle] == NSTableViewSelectionHighlightStyleNone, "the styles are kept");
    expect([copy rowHeight] == 31 && NSEqualSizes([copy intercellSpacing], NSMakeSize(5, 7)) &&
           [[copy backgroundColor] isEqual: [table backgroundColor]] && [[copy gridColor] isEqual: [table gridColor]],
           "the metrics and colors are kept");
    expect([copy headerView] != nil && [[copy headerView] tableView] == copy &&
           [[copy headerView] enclosingScrollView] == scrollCopy, "the header belongs to the copy");
    expect(copy != nil && [[copy subviews] count] == 0, "the row views are not copied");
    expect([[copy cornerView] isKindOfClass: [[table cornerView] class]] &&
           [[copy cornerView] superview] == scrollCopy, "the corner view belongs to the copy");
    expect([copy target] == scrollCopy && [copy action] == @selector(pick:) &&
           [copy doubleAction] == @selector(selectAll:), "the actions and a target inside the archive are kept");
    expect(copy != nil && ![copy allowsTypeSelect], "type select stays off");
    expect([copy draggingSourceOperationMaskForLocal: YES] == NSDragOperationMove &&
           [copy draggingSourceOperationMaskForLocal: NO] == NSDragOperationCopy, "the drag masks are kept");
    // NSSortDescriptor has no -isEqual: of its own here
    expect([[copy sortDescriptors] count] == [order count] &&
           [[[copy sortDescriptors] valueForKey: @"key"] isEqual: [order valueForKey: @"key"]] &&
           [[[copy sortDescriptors] valueForKey: @"ascending"] isEqual: [order valueForKey: @"ascending"]],
           "the sort descriptors are kept");
    expect([[[copy makeViewWithIdentifier: @"cell" owner: nil] identifier] isEqual: @"marker"],
           "the registered nib is kept");

    [table setTarget: controller];
    NSScrollView *again = roundTrip(scroll);
    expect([again documentView] != nil && [[again documentView] target] == nil, "an outside target is not kept");

    // A decoded target is a weak reference like one that was set
    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    NSView *holder = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSTableView *targeting = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    NSView *aim = [[[NSView alloc] initWithFrame: NSMakeRect(50, 0, 50, 50)] autorelease];
    [targeting setTarget: aim];
    [holder addSubview: targeting];
    [holder addSubview: aim];
    NSView *holderCopy = [roundTrip(holder) retain];
    [inner drain];
    inner = [[NSAutoreleasePool alloc] init];
    NSTableView *decoded = [[holderCopy subviews] objectAtIndex: 0];
    expect([decoded target] == [[holderCopy subviews] objectAtIndex: 1], "the decoded table has its target");
    [[[holderCopy subviews] objectAtIndex: 1] removeFromSuperview];
    [inner drain];
    expect([decoded target] == nil, "a decoded target that is gone reads as nil");
    [holderCopy release];

    NSTableView *sized = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    [sized addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"only"] autorelease]];
    [sized setRowHeight: 31];
    [sized setRowSizeStyle: NSTableViewRowSizeStyleMedium];
    [sized setDataSource: controller];
    [sized reloadData];
    NSTableView *sizedCopy = roundTrip(sized);
    [sizedCopy setDataSource: controller];
    [sizedCopy reloadData];
    expect([sizedCopy rowSizeStyle] == NSTableViewRowSizeStyleMedium && [sizedCopy rowHeight] == 31 &&
           NSHeight([sizedCopy rectOfRow: 0]) == NSHeight([sized rectOfRow: 0]) && [sizedCopy allowsTypeSelect],
           "the rows of a sized style keep their height");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
