/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Regression test for -[NSTableView preparedCellAtColumn:row:],
 * -[NSOutlineView preparedCellAtColumn:row:], and -[NSTableView isColumnSelected:]
 * handling column == -1 (full-width/group cell) and out-of-bounds indices
 * without raising NSRangeException.
 *
 * Needs no window. No ARC. Prints PASS/FAIL lines.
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

@interface BoundsProvider : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
	NSTextFieldCell *groupCell;
	NSTextFieldCell *colCell;
	NSInteger tableWillDisplayCount;
	id tableLastWillDisplayCol;
	NSInteger outlineWillDisplayCount;
	id outlineLastWillDisplayCol;
	NSInteger outlineTableWillDisplayCount;
}
@end

@implementation BoundsProvider
- (instancetype) init
{
	self = [super init];
	groupCell = [[NSTextFieldCell alloc] initTextCell: @"Group"];
	colCell = [[NSTextFieldCell alloc] initTextCell: @"Col"];
	return self;
}

- (void) dealloc
{
	[groupCell release];
	[colCell release];
	[super dealloc];
}

- (NSInteger) numberOfRowsInTableView: (NSTableView *) table
{
	return 2;
}

- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) col row: (NSInteger) row
{
	return col == nil
		? [NSString stringWithFormat: @"tv_nil_%ld", (long) row]
		: [NSString stringWithFormat: @"tv_%@_%ld", [col identifier], (long) row];
}

- (NSCell *) tableView: (NSTableView *) table dataCellForTableColumn: (NSTableColumn *) col row: (NSInteger) row
{
	if (col == nil)
		return row == 0 ? groupCell : nil;
	return colCell;
}

- (void) tableView: (NSTableView *) table willDisplayCell: (id) cell forTableColumn: (NSTableColumn *) col row: (NSInteger) row
{
	if ([table isKindOfClass: [NSOutlineView class]]) {
		outlineTableWillDisplayCount++;
		return;
	}
	tableWillDisplayCount++;
	tableLastWillDisplayCol = col;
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

- (id) outlineView: (NSOutlineView *) outline objectValueForTableColumn: (NSTableColumn *) col byItem: (id) item
{
	return col == nil
		? [NSString stringWithFormat: @"ov_nil_%@", item]
		: [NSString stringWithFormat: @"ov_%@_%@", [col identifier], item];
}

- (NSCell *) outlineView: (NSOutlineView *) outline dataCellForTableColumn: (NSTableColumn *) col item: (id) item
{
	if (col == nil)
		return [item integerValue] == 0 ? groupCell : nil;
	return colCell;
}

- (void) outlineView: (NSOutlineView *) outline willDisplayCell: (id) cell forTableColumn: (NSTableColumn *) col item: (id) item
{
	outlineWillDisplayCount++;
	outlineLastWillDisplayCol = col;
}
@end

static NSCell *callPrepared(NSTableView *tv, NSInteger col, NSInteger row, BOOL *threwOut)
{
	*threwOut = NO;
	@try {
		return [tv preparedCellAtColumn: col row: row];
	} @catch (NSException *ex) {
		*threwOut = YES;
		printf("  exception for preparedCellAtColumn:%ld row:%ld -> %s: %s\n",
		       (long) col, (long) row, [[ex name] UTF8String], [[ex reason] UTF8String]);
		return nil;
	}
}

static BOOL callIsColSelected(NSTableView *tv, NSInteger col, BOOL *threwOut)
{
	*threwOut = NO;
	@try {
		return [tv isColumnSelected: col];
	} @catch (NSException *ex) {
		*threwOut = YES;
		printf("  exception for isColumnSelected:%ld -> %s: %s\n",
		       (long) col, [[ex name] UTF8String], [[ex reason] UTF8String]);
		return NO;
	}
}

static void resetCounts(BoundsProvider *p)
{
	p->tableWillDisplayCount = 0;
	p->tableLastWillDisplayCol = (id) 0x1;
	p->outlineWillDisplayCount = 0;
	p->outlineLastWillDisplayCol = (id) 0x1;
	p->outlineTableWillDisplayCount = 0;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		BoundsProvider *p = [[[BoundsProvider alloc] init] autorelease];

		NSTableView *tv = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
		NSTableColumn *tc0 = [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease];
		NSTableColumn *tc1 = [[[NSTableColumn alloc] initWithIdentifier: @"b"] autorelease];
		[tv addTableColumn: tc0];
		[tv addTableColumn: tc1];
		[tv setDataSource: p];
		[tv setDelegate: p];
		[tv reloadData];
		[tv setAllowsColumnSelection: YES];
		[tv selectColumnIndexes: [NSIndexSet indexSetWithIndex: 1] byExtendingSelection: NO];

		BOOL threw = NO;
		BOOL sM1 = callIsColSelected(tv, -1, &threw);
		expect(!threw && sM1 == NO, "NSTableView isColumnSelected:-1 returns NO without exception");
		BOOL s2 = callIsColSelected(tv, 2, &threw);
		expect(!threw && s2 == NO, "NSTableView isColumnSelected:count returns NO without exception");
		BOOL s0 = callIsColSelected(tv, 0, &threw);
		BOOL s1 = callIsColSelected(tv, 1, &threw);
		expect(!threw && s0 == NO && s1 == YES, "NSTableView isColumnSelected preserves valid selection checks");

		resetCounts(p);
		NSCell *c = callPrepared(tv, -1, 0, &threw);
		expect(!threw && c == p->groupCell && [c controlView] == tv &&
		       [[c objectValue] isEqual: @"tv_nil_0"] &&
		       p->tableWillDisplayCount == 1 && p->tableLastWillDisplayCol == nil,
		       "NSTableView preparedCellAtColumn:-1 row:0 returns group cell and calls willDisplayCell with nil column");

		resetCounts(p);
		c = callPrepared(tv, -1, 1, &threw);
		expect(!threw && c == nil && p->tableWillDisplayCount == 0,
		       "NSTableView preparedCellAtColumn:-1 row:1 with nil group cell returns nil without exception or willDisplayCell");

		resetCounts(p);
		c = callPrepared(tv, 0, 0, &threw);
		expect(!threw && c == p->colCell && [[c objectValue] isEqual: @"tv_a_0"] &&
		       p->tableWillDisplayCount == 1 && p->tableLastWillDisplayCol == tc0,
		       "NSTableView preparedCellAtColumn:0 row:0 works and invokes willDisplayCell once");

		NSInteger badCols[] = { -2, 2, 0 };
		NSInteger badRows[] = { 0, 0, -1 };
		for (int i = 0; i < 3; i++) {
			resetCounts(p);
			c = callPrepared(tv, badCols[i], badRows[i], &threw);
			expect(!threw && c == nil && p->tableWillDisplayCount == 0,
			       "NSTableView out-of-bounds preparedCellAtColumn:row: returns nil without exception or willDisplayCell");
		}

		NSOutlineView *ov = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
		NSTableColumn *oc0 = [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease];
		NSTableColumn *oc1 = [[[NSTableColumn alloc] initWithIdentifier: @"b"] autorelease];
		[ov addTableColumn: oc0];
		[ov addTableColumn: oc1];
		[ov setOutlineTableColumn: oc0];
		[ov setDataSource: p];
		[ov setDelegate: p];
		[ov reloadData];

		resetCounts(p);
		c = callPrepared(ov, -1, 0, &threw);
		expect(!threw && c == p->groupCell && [c controlView] == ov &&
		       [[c objectValue] isEqual: @"ov_nil_0"] &&
		       p->outlineWillDisplayCount == 1 && p->outlineLastWillDisplayCol == nil &&
		       p->outlineTableWillDisplayCount == 0,
		       "NSOutlineView preparedCellAtColumn:-1 row:0 returns group cell and calls outlineView:willDisplayCell once with nil column");

		resetCounts(p);
		c = callPrepared(ov, -1, 1, &threw);
		expect(!threw && c == nil && p->outlineWillDisplayCount == 0 && p->outlineTableWillDisplayCount == 0,
		       "NSOutlineView preparedCellAtColumn:-1 row:1 with nil group cell returns nil without exception or willDisplayCell");

		resetCounts(p);
		c = callPrepared(ov, 0, 0, &threw);
		expect(!threw && c == p->colCell && [[c objectValue] isEqual: @"ov_a_0"] &&
		       p->outlineWillDisplayCount == 1 && p->outlineLastWillDisplayCol == oc0 &&
		       p->outlineTableWillDisplayCount == 0,
		       "NSOutlineView preparedCellAtColumn:0 row:0 calls outlineView:willDisplayCell once and not tableView:willDisplayCell");

		for (int i = 0; i < 3; i++) {
			resetCounts(p);
			c = callPrepared(ov, badCols[i], badRows[i], &threw);
			expect(!threw && c == nil && p->outlineWillDisplayCount == 0 && p->outlineTableWillDisplayCount == 0,
			       "NSOutlineView out-of-bounds preparedCellAtColumn:row: returns nil without exception or willDisplayCell");
		}

		NSArrayController *ac = [[[NSArrayController alloc] init] autorelease];
		[ac setContent: @[
			[NSMutableDictionary dictionaryWithObject: @"alpha" forKey: @"name"],
			[NSMutableDictionary dictionaryWithObject: @"beta" forKey: @"name"]
		]];
		NSTableView *boundTable = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
		NSTableColumn *boundCol = [[[NSTableColumn alloc] initWithIdentifier: @"name"] autorelease];
		[boundTable addTableColumn: boundCol];
		[boundCol bind: @"value" toObject: ac withKeyPath: @"arrangedObjects.name" options: nil];
		[boundTable reloadData];
		NSCell *bc0 = callPrepared(boundTable, 0, 0, &threw);
		expect(!threw && bc0 != nil && [[bc0 objectValue] isEqual: @"alpha"],
		       "Column-bound NSTableView without dataSource prepares row 0 even when numberOfRows is 0");
		NSCell *bc1 = callPrepared(boundTable, 0, 1, &threw);
		expect(!threw && bc1 != nil && [[bc1 objectValue] isEqual: @"beta"],
		       "Column-bound NSTableView without dataSource prepares row 1 even when numberOfRows is 0");

		NSTableView *empty = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
		c = callPrepared(empty, -1, 0, &threw);
		expect(!threw && c == nil, "Empty NSTableView preparedCellAtColumn:-1 row:0 returns nil without exception");
		BOOL es = callIsColSelected(empty, 0, &threw);
		expect(!threw && es == NO, "Empty NSTableView isColumnSelected:0 returns NO without exception");
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures != 0;
}
