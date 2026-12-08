/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * While a cell-based NSTableView or NSOutlineView draws a row, it first asks its delegate for a cell that fills the
 * whole row, a group cell: tableView:dataCellForTableColumn:row: (outlineView:dataCellForTableColumn:item:) with a
 * nil column. This is the documented contract of NSTableViewDelegate ("While each row is being drawn, this method
 * is first called with a tableColumn value of nil to allow you to return a group cell"). Observed on macOS 26.1
 * (a probe of the public API): every row is asked, with or without tableView:isGroupRow:, and before any of its
 * columns; a delegate that answers nil is then asked once for each column; a group cell gets the data source's value
 * for the nil column and then willDisplayCell with the nil column; it is drawn in the union of the frames of the
 * row's cells (frameOfCellAtColumn:row:, so in an outline view from the indented outline column to the last column);
 * an expandable outline item still has its disclosure triangle.
 * Not covered, known differences from macOS (same probe): a group row (isGroupRow:) is taller and its column cells get a
 * semibold secondary-label attributed value; macOS asks for the group cell several times per group row; the column
 * cells are asked for the data source value before the delegate's cell.
 * Regression: the table never asked for the group cell, so the delegate's group cell was never drawn and each
 * column drew its own cell in the group row.
 *
 * Draws into a bitmap through cacheDisplayInRect. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

// A cell that only notes how it was drawn (a text field cell: only an action cell keeps its control view).
@interface RecordingCell : NSTextFieldCell {
@public
	NSInteger drawCount;
	NSRect lastFrame;
	id lastControlView;
	id valueWhenDrawn;
}
@end
@implementation RecordingCell
- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view
{
	drawCount++;
	lastFrame = frame;
	lastControlView = view;
	valueWhenDrawn = [self objectValue];
}
@end

@interface Provider : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
	NSInteger groupRow; // the row that gets a group cell, -1 for none
	RecordingCell *groupCell;
	RecordingCell *columnCells[2][3]; // [column][row]
	NSMutableArray *asked; // "nil:row" or "column:row", in the order of the delegate calls
	NSMutableArray *valueColumns; // the columns the data source was asked for, NSNull for nil
	NSMutableArray *displayColumns; // the columns willDisplayCell was sent with, NSNull for nil
}
@end
@implementation Provider
- (instancetype) init
{
	self = [super init];
	groupRow = 1;
	groupCell = [[RecordingCell alloc] init];
	for (int column = 0; column < 2; column++)
		for (int row = 0; row < 3; row++)
			columnCells[column][row] = [[RecordingCell alloc] init];
	asked = [[NSMutableArray alloc] init];
	valueColumns = [[NSMutableArray alloc] init];
	displayColumns = [[NSMutableArray alloc] init];
	return self;
}
- (void) dealloc
{
	[groupCell release];
	for (int column = 0; column < 2; column++)
		for (int row = 0; row < 3; row++)
			[columnCells[column][row] release];
	[asked release];
	[valueColumns release];
	[displayColumns release];
	[super dealloc];
}
- (NSCell *) cellForColumn: (NSTableColumn *) column row: (NSInteger) row
{
	if (column == nil) {
		[asked addObject: [NSString stringWithFormat: @"nil:%ld", (long) row]];
		return row == groupRow ? groupCell : nil;
	}
	[asked addObject: [NSString stringWithFormat: @"%@:%ld", [column identifier], (long) row]];
	return columnCells[[[column identifier] isEqualToString: @"b"] ? 1 : 0][row];
}

- (NSInteger) numberOfRowsInTableView: (NSTableView *) table
{
	return 3;
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
	[valueColumns addObject: column != nil ? (id) column : (id) [NSNull null]];
	[asked addObject: [NSString stringWithFormat: @"ds:%@", column != nil ? [column identifier] : @"nil"]];
	return [NSString stringWithFormat: @"value %ld", (long) row];
}
- (NSCell *) tableView: (NSTableView *) table dataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
	return [self cellForColumn: column row: row];
}
- (void) tableView: (NSTableView *) table willDisplayCell: (id) cell forTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
	[displayColumns addObject: column != nil ? (id) column : (id) [NSNull null]];
	[asked addObject: [NSString stringWithFormat: @"display:%@", column != nil ? [column identifier] : @"nil"]];
}

- (NSInteger) outlineView: (NSOutlineView *) outline numberOfChildrenOfItem: (id) item
{
	return item == nil ? 3 : ([item integerValue] == 1 ? 1 : 0);
}
- (id) outlineView: (NSOutlineView *) outline child: (NSInteger) index ofItem: (id) item
{
	return item == nil ? [NSNumber numberWithInteger: index] : [NSNumber numberWithInteger: 10];
}
// Item 1, the group item, is expandable (and collapsed).
- (BOOL) outlineView: (NSOutlineView *) outline isItemExpandable: (id) item
{
	return [item integerValue] == 1;
}
- (id) outlineView: (NSOutlineView *) outline objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item
{
	[valueColumns addObject: column != nil ? (id) column : (id) [NSNull null]];
	[asked addObject: [NSString stringWithFormat: @"ds:%@", column != nil ? [column identifier] : @"nil"]];
	return [NSString stringWithFormat: @"value %ld", (long) [item integerValue]];
}
- (NSCell *) outlineView: (NSOutlineView *) outline dataCellForTableColumn: (NSTableColumn *) column item: (id) item
{
	return [self cellForColumn: column row: [item integerValue]];
}
- (void) outlineView: (NSOutlineView *) outline willDisplayCell: (id) cell forTableColumn: (NSTableColumn *) column item: (id) item
{
	[displayColumns addObject: column != nil ? (id) column : (id) [NSNull null]];
	[asked addObject: [NSString stringWithFormat: @"display:%@", column != nil ? [column identifier] : @"nil"]];
}
@end

static NSTableView *makeTable(Class tableClass, Provider *provider)
{
	NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 120)
							styleMask: NSWindowStyleMaskTitled
							  backing: NSBackingStoreBuffered
							    defer: NO] autorelease];
	NSTableView *table = [[[tableClass alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];

	for (NSString *identifier in @[ @"a", @"b" ]) {
		NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: identifier] autorelease];

		[column setWidth: 100];
		[table addTableColumn: column];
	}
	if ([table isKindOfClass: [NSOutlineView class]])
		[(NSOutlineView *) table setOutlineTableColumn: [table tableColumnWithIdentifier: @"a"]];
	[table setDataSource: provider];
	[table setDelegate: provider];
	[table reloadData];
	[window setContentView: table];
	return table;
}

static NSBitmapImageRep *drawn(NSTableView *table)
{
	NSBitmapImageRep *rep = [table bitmapImageRepForCachingDisplayInRect: [table bounds]];

	[table cacheDisplayInRect: [table bounds] toBitmapImageRep: rep];
	return rep;
}

static void draw(NSTableView *table)
{
	(void) drawn(table);
}

static int groupCellDrawCount(Provider *provider)
{
	return (int) provider->groupCell->drawCount;
}

static int columnCellDrawCount(Provider *provider, int column, int row)
{
	return (int) provider->columnCells[column][row]->drawCount;
}

static void check_table_kind(Class tableClass, const char *kind)
{
	Provider *provider = [[[Provider alloc] init] autorelease];
	NSTableView *table = makeTable(tableClass, provider);
	char what[200];

	[provider->asked removeAllObjects];
	[provider->valueColumns removeAllObjects];
	[provider->displayColumns removeAllObjects];
	draw(table);

	// A display pass can draw a cell more than once (macOS 26.7.3 and 10.14.4 draw each cell twice in one
	// cacheDisplayInRect), so a cell is counted against the passes of an ordinary row.
	int passes = columnCellDrawCount(provider, 0, 0);
	snprintf(what, sizeof what, "%s: the group cell is drawn once per display pass of the other rows", kind);
	expect(passes >= 1 && groupCellDrawCount(provider) == passes, what);
	snprintf(what, sizeof what, "%s: the group row's column cells are not drawn", kind);
	expect(columnCellDrawCount(provider, 0, 1) == 0 && columnCellDrawCount(provider, 1, 1) == 0, what);
	snprintf(what, sizeof what, "%s: the other rows draw their column cells, as often as each other", kind);
	expect(columnCellDrawCount(provider, 1, 0) == passes && columnCellDrawCount(provider, 0, 2) == passes &&
	       columnCellDrawCount(provider, 1, 2) == passes, what);
	snprintf(what, sizeof what, "%s: the group cell has the table as control view", kind);
	expect([provider->groupCell controlView] == table && provider->groupCell->lastControlView == table, what);

	NSRect frame = provider->groupCell->lastFrame;
	// The frames of the row's cells with the intercell spacing around them: the columns' extent (macOS 10.14.4;
	// macOS 26.7.3 draws the group cell in the cell frames themselves, so this one is the wider of the two).
	NSSize spacing = [table intercellSpacing];
	NSRect first = [table frameOfCellAtColumn: 0 row: 1];
	NSRect second = [table frameOfCellAtColumn: 1 row: 1];
	first.origin.x -= floor(spacing.width / 2);
	first.size.width += spacing.width;
	second.origin.x -= floor(spacing.width / 2);
	second.size.width += spacing.width;
	NSRect expected = NSUnionRect(first, second);

	snprintf(what, sizeof what, "%s: the group cell is drawn across the columns of the row (%s, expected %s)", kind,
		 [NSStringFromRect(frame) UTF8String], [NSStringFromRect(expected) UTF8String]);
	expect(NSEqualRects(frame, expected) && NSWidth(frame) > 150, what);

	snprintf(what, sizeof what, "%s: the group cell has the data source's value for the row", kind);
	expect([provider->groupCell->valueWhenDrawn isEqual: @"value 1"], what);
	snprintf(what, sizeof what, "%s: the data source was asked for the nil column", kind);
	expect([provider->valueColumns containsObject: [NSNull null]], what);
	snprintf(what, sizeof what, "%s: willDisplayCell was sent with the nil column", kind);
	expect([provider->displayColumns containsObject: [NSNull null]], what);

	// Each row is asked for a group cell before any of its columns.
	NSUInteger nilAsk0 = [provider->asked indexOfObject: @"nil:0"];
	NSUInteger a0 = [provider->asked indexOfObject: @"a:0"];
	NSUInteger nilAsk1 = [provider->asked indexOfObject: @"nil:1"];
	NSUInteger nilAsk2 = [provider->asked indexOfObject: @"nil:2"];
	NSUInteger a2 = [provider->asked indexOfObject: @"a:2"];

	snprintf(what, sizeof what, "%s: every row is asked for a group cell before its columns", kind);
	expect(nilAsk0 != NSNotFound && a0 != NSNotFound && nilAsk0 < a0 &&
	       nilAsk2 != NSNotFound && a2 != NSNotFound && nilAsk2 < a2, what);
	snprintf(what, sizeof what, "%s: the group row's columns are not asked for", kind);
	expect(nilAsk1 != NSNotFound && ![provider->asked containsObject: @"a:1"] && ![provider->asked containsObject: @"b:1"], what);
	// The group cell: asked, then the data source value, then willDisplayCell.
	NSUInteger ds = [provider->asked indexOfObject: @"ds:nil"], display = [provider->asked indexOfObject: @"display:nil"];

	snprintf(what, sizeof what, "%s: for the group cell the delegate is asked, then the data source, then willDisplayCell", kind);
	expect(ds != NSNotFound && display != NSNotFound && nilAsk1 < ds && ds < display, what);

	if (tableClass == [NSOutlineView class]) {
		// The expandable group item keeps its disclosure triangle: the group cell draws nothing, so any pixel
		// that differs from the rect's corner pixel in the outline cell's frame is the triangle.
		NSRect triangle = [(NSOutlineView *) table frameOfOutlineCellAtRow: 1];
		NSBitmapImageRep *rep = drawn(table);
		double scale = (double) [rep pixelsWide] / NSWidth([table bounds]);
		long x0 = (long) (NSMinX(triangle) * scale), y0 = (long) (NSMinY(triangle) * scale);
		long x1 = (long) (NSMaxX(triangle) * scale), y1 = (long) (NSMaxY(triangle) * scale), ink = 0;
		NSColor *corner = [rep colorAtX: x0 y: y0];

		for (long y = y0; y < y1; y++)
			for (long x = x0; x < x1; x++)
				if (![[rep colorAtX: x y: y] isEqual: corner])
					ink++;
		snprintf(what, sizeof what, "%s: the disclosure triangle of the group item is drawn (%ld pixels in %s)", kind, ink,
			 [NSStringFromRect(triangle) UTF8String]);
		expect(!NSIsEmptyRect(triangle) && ink > 0, what);
	}

	// With no group cell anywhere the rows are drawn as before.
	provider->groupRow = -1;
	[provider->groupCell release];
	provider->groupCell = [[RecordingCell alloc] init];
	draw(table);
	snprintf(what, sizeof what, "%s: no group cell, the column cells of the row are drawn", kind);
	expect(groupCellDrawCount(provider) == 0 && columnCellDrawCount(provider, 0, 1) == 1 && columnCellDrawCount(provider, 1, 1) == 1, what);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		check_table_kind([NSTableView class], "table");
		check_table_kind([NSOutlineView class], "outline");
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures != 0;
}
