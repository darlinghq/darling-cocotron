/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A cell-based NSTableView or NSOutlineView draws, for a column and row, the cell its delegate returns from
 * tableView:dataCellForTableColumn:row: (outlineView:dataCellForTableColumn:item:), and the column's data
 * cell when the delegate has no such method or returns nil. This is the documented contract of
 * NSTableViewDelegate and NSOutlineViewDelegate. The table gives the delegate's cell the value for the row as it
 * would the column's: when nothing answers for the value (no data source method, no bound column value) both are
 * emptied (observed on macOS 26.7.3 and Mac OS X 10.14.4; macOS asks the data source which methods it has when the
 * data source is set, so the test sets it again after taking the value method away).
 * Not covered: the click tracking of a delegate's button cell (it needs a mouse event); it follows the same rule.
 * The column sizing checks use Darling's own divider double-click entry point and only run where it exists.
 * Regression: a column whose nib data cell holds the interface builder title "Text Cell" showed that title in
 * every row when the delegate supplied the cells.
 *
 * Needs no window. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

@interface Provider : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
	NSMutableArray *cells;
	BOOL answersValues;
	BOOL answersOutlineValues;
	BOOL returnsCells;
	NSInteger lastRowAsked;
	id lastColumnAsked;
	id lastItemAsked;
	id displayedCell;
}
@end
@implementation Provider
- (instancetype) init
{
	self = [super init];
	cells = [[NSMutableArray alloc] init];
	for (NSString *title in @[ @"Project", @"Target" ]) {
		NSTextFieldCell *cell = [[NSTextFieldCell alloc] initTextCell: title];
		[cells addObject: cell];
		[cell release];
	}
	answersValues = YES;
	answersOutlineValues = YES;
	returnsCells = YES;
	lastRowAsked = -1;
	return self;
}
- (void) dealloc
{
	[cells release];
	[super dealloc];
}
// The value methods exist only while answersValues (table) or answersOutlineValues (outline) is set, as far as the tables can tell.
- (BOOL) respondsToSelector: (SEL) selector
{
	if (!answersValues && selector == @selector(tableView:objectValueForTableColumn:row:))
		return NO;
	if (!answersOutlineValues && selector == @selector(outlineView:objectValueForTableColumn:byItem:))
		return NO;
	return [super respondsToSelector: selector];
}
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table
{
	return 2;
}
- (NSCell *) tableView: (NSTableView *) table dataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
	lastRowAsked = row;
	lastColumnAsked = column;
	return returnsCells ? [cells objectAtIndex: row] : nil;
}
- (void) tableView: (NSTableView *) table willDisplayCell: (id) cell forTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
	displayedCell = cell;
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
	return [NSString stringWithFormat: @"value %ld", (long) row];
}

- (NSInteger) outlineView: (NSOutlineView *) outline numberOfChildrenOfItem: (id) item
{
	return item == nil ? 2 : 0;
}
- (id) outlineView: (NSOutlineView *) outline child: (NSInteger) index ofItem: (id) item
{
	return [NSNumber numberWithInteger: index];
}
- (BOOL) outlineView: (NSOutlineView *) outline isItemExpandable: (id) item
{
	return NO;
}
- (id) outlineView: (NSOutlineView *) outline objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item
{
	return [NSString stringWithFormat: @"value %ld", (long) [item integerValue]];
}
- (NSCell *) outlineView: (NSOutlineView *) outline dataCellForTableColumn: (NSTableColumn *) column item: (id) item
{
	lastItemAsked = item;
	lastColumnAsked = column;
	return returnsCells ? [cells objectAtIndex: [item integerValue]] : nil;
}
- (void) outlineView: (NSOutlineView *) outline willDisplayCell: (id) cell forTableColumn: (NSTableColumn *) column item: (id) item
{
	displayedCell = cell;
}
@end

// The column data cell the nib of a table gives, titled as interface builder does.
static NSTableColumn *makeColumn(void)
{
	NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
	NSTextFieldCell *dataCell = [[[NSTextFieldCell alloc] initTextCell: @"Text Cell"] autorelease];

	[column setDataCell: dataCell];
	return column;
}

static NSTableView *makeTable(Class tableClass, Provider *provider, NSTableColumn *column)
{
	NSTableView *table = [[[tableClass alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];

	[table addTableColumn: column];
	[table setDataSource: provider];
	[table setDelegate: provider];
	return table;
}

static void test_table(void)
{
	Provider *provider = [[[Provider alloc] init] autorelease];
	NSTableColumn *column = makeColumn();
	NSTableView *table = makeTable([NSTableView class], provider, column);
	NSCell *prepared = [table preparedCellAtColumn: 0 row: 1];

	expect(prepared == [provider->cells objectAtIndex: 1], "table: the cell is the one the delegate returned for the row");
	expect(provider->lastRowAsked == 1 && provider->lastColumnAsked == column, "table: the delegate was asked for the column and row");
	expect([prepared controlView] == table, "table: the delegate's cell has the table as control view");
	expect([[prepared stringValue] isEqualToString: @"value 1"], "table: the data source's value is given to the delegate's cell");
	expect(provider->displayedCell == prepared, "table: willDisplayCell gets the delegate's cell");
	expect([[[column dataCell] stringValue] isEqualToString: @"Text Cell"], "table: the column's own data cell is untouched");

	provider->returnsCells = NO;
	prepared = [table preparedCellAtColumn: 0 row: 0];
	expect(prepared == [column dataCell], "table: nil from the delegate gives the column's data cell");
	expect([[prepared stringValue] isEqualToString: @"value 0"], "table: the column's data cell gets the data source's value");
}

static void test_table_without_values(void)
{
	Provider *provider = [[[Provider alloc] init] autorelease];
	NSTableColumn *column = makeColumn();
	NSTableView *table = makeTable([NSTableView class], provider, column);
	NSCell *prepared;

	provider->answersValues = NO;
	[table setDataSource: nil];
	[table setDataSource: provider];
	[table reloadData];
	prepared = [table preparedCellAtColumn: 0 row: 0];
	expect(prepared == [provider->cells objectAtIndex: 0], "table, no value method: the cell is the delegate's");
	expect([[prepared stringValue] length] == 0, "table, no value method: the delegate's cell is emptied");

	provider->returnsCells = NO;
	prepared = [table preparedCellAtColumn: 0 row: 0];
	expect(prepared == [column dataCell], "table, no value method, no delegate cell: the column's data cell");
	expect([[prepared stringValue] length] == 0, "table, no value method, no delegate cell: the column's cell is emptied, as before");

	/* double-clicking the column's divider sizes it to its cells, which are the delegate's: they get the (empty) value */
	provider->returnsCells = YES;
	[[provider->cells objectAtIndex: 0] setStringValue: @"Project"];
	if ([table respondsToSelector: @selector(_sizeColumnToFit:)]) {
		((void (*)(id, SEL, NSInteger)) objc_msgSend)(table, @selector(_sizeColumnToFit:), 0);
		expect([[[provider->cells objectAtIndex: 0] stringValue] length] == 0, "table, no value method: sizing the column measures the delegate's cell with its value");
	}
}

static void test_table_bound(void)
{
	Provider *provider = [[[Provider alloc] init] autorelease];
	NSTableColumn *column = makeColumn();
	NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
	NSArrayController *controller = [[[NSArrayController alloc] init] autorelease];

	[controller setContent: [NSMutableArray arrayWithObjects: @"alpha", @"beta", nil]];
	[table addTableColumn: column];
	[column bind: @"value" toObject: controller withKeyPath: @"arrangedObjects" options: nil];
	/* the provider gives the row count (2) and no values: they come from the binding */
	provider->answersValues = NO;
	[table setDataSource: nil];
	[table setDataSource: provider];
	[table setDelegate: provider];
	[table reloadData];

	NSCell *prepared = [table preparedCellAtColumn: 0 row: 1];

	expect(prepared == [provider->cells objectAtIndex: 1], "bound column: the cell is the delegate's");
	expect([[prepared stringValue] isEqualToString: @"beta"], "bound column: the bound value is given to the delegate's cell");

	/* sizing the column to its cells gives the delegate's cell its bound value too (the width pass does not prepare cells) */
	if ([table respondsToSelector: @selector(_sizeColumnToFit:)]) {
		((void (*)(id, SEL, NSInteger)) objc_msgSend)(table, @selector(_sizeColumnToFit:), 0);
		expect([[[provider->cells objectAtIndex: 0] stringValue] isEqualToString: @"alpha"], "bound column: sizing the column gives the delegate's cell the bound value");
	}
}

static void test_outline(void)
{
	Provider *provider = [[[Provider alloc] init] autorelease];
	NSTableColumn *column = makeColumn();
	NSOutlineView *outline = (NSOutlineView *) makeTable([NSOutlineView class], provider, column);
	NSCell *prepared;

	[outline setOutlineTableColumn: column];
	[outline reloadData];
	prepared = [outline preparedCellAtColumn: 0 row: 1];
	expect(prepared == [provider->cells objectAtIndex: 1], "outline: the cell is the one the delegate returned for the item");
	expect([provider->lastItemAsked integerValue] == 1 && provider->lastColumnAsked == column, "outline: the delegate was asked for the column and the item");
	expect([[prepared stringValue] isEqualToString: @"value 1"], "outline: the data source's value is given to the delegate's cell");
	expect(provider->displayedCell == prepared, "outline: willDisplayCell gets the delegate's cell");

	/* only the outline's value method answers: the table's does not count */
	provider->answersValues = NO;
	[[provider->cells objectAtIndex: 1] setStringValue: @"stale"];
	prepared = [outline preparedCellAtColumn: 0 row: 1];
	expect([[prepared stringValue] isEqualToString: @"value 1"], "outline, only its own value method: the value is given to the delegate's cell");

	provider->answersOutlineValues = NO;
	[outline setDataSource: nil];
	[outline setDataSource: provider];
	[outline reloadData];
	prepared = [outline preparedCellAtColumn: 0 row: 0];
	expect(prepared == [provider->cells objectAtIndex: 0], "outline, no value method: the cell is the delegate's");
	expect([[prepared stringValue] length] == 0, "outline, no value method: the delegate's cell is emptied");

	provider->returnsCells = NO;
	prepared = [outline preparedCellAtColumn: 0 row: 0];
	expect(prepared == [column dataCell], "outline: nil from the delegate gives the column's data cell");
}

int main(void)
{
	@autoreleasepool {
		test_table();
		test_table_without_values();
		test_table_bound();
		test_outline();
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures != 0;
}
