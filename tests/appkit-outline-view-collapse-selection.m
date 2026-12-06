/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * Collapsing an item of an NSOutlineView takes its descendants' rows away and moves up the rows after them. The selection
 * has to follow: a selected item stays selected whatever its row becomes, and a selected row under the collapsed item is
 * deselected (the item does not take its selection); a change is announced only when rows were deselected. Observed on
 * macOS 26.7.3 and Mac OS X 10.14.4. Before, -selectedRowIndexes kept its old indexes: selected items below the collapsed
 * one lost their selection or the selection moved to the wrong item.
 * Only public API is used. No display needed. No ARC. Prints PASS/FAIL lines.
 *
 *   A
 *     A1
 *       A1a
 *     A2
 *   B
 *   C
 *     C1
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

@interface Node : NSObject {
	NSString *name;
	NSArray *kids;
}
@property(copy) NSString *name;
@property(retain) NSArray *kids;
@end
@implementation Node
@synthesize name, kids;
- (void)dealloc { [name release]; [kids release]; [super dealloc]; }
@end

static Node *node(NSString *name, NSArray *kids)
{
	Node *n = [[[Node alloc] init] autorelease];
	n.name = name;
	n.kids = kids;
	return n;
}

@interface Source : NSObject <NSOutlineViewDataSource> {
	NSArray *roots;
	BOOL refuseCollapse;
}
@property(retain) NSArray *roots;
@property(assign) BOOL refuseCollapse;
@end
@implementation Source
@synthesize roots, refuseCollapse;
- (void)dealloc { [roots release]; [super dealloc]; }
- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(id)item
{
	return item == nil ? [roots count] : [[(Node *) item kids] count];
}
- (id)outlineView:(NSOutlineView *)ov child:(NSInteger)i ofItem:(id)item
{
	return item == nil ? [roots objectAtIndex:i] : [[(Node *) item kids] objectAtIndex:i];
}
- (BOOL)outlineView:(NSOutlineView *)ov isItemExpandable:(id)item
{
	return [[(Node *) item kids] count] > 0;
}
- (id)outlineView:(NSOutlineView *)ov objectValueForTableColumn:(NSTableColumn *)c byItem:(id)item
{
	return [(Node *) item name];
}
- (BOOL)outlineView:(NSOutlineView *)ov shouldCollapseItem:(id)item
{
	return !refuseCollapse;
}
@end

static int selectionChanges;
@interface Counter : NSObject
@end
@implementation Counter
- (void)changed:(NSNotification *)n { selectionChanges++; }
@end

static NSOutlineView *makeOutline(Source *source)
{
	NSOutlineView *ov = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
	NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
	[ov addTableColumn:column];
	[ov setOutlineTableColumn:column];
	[ov setAllowsMultipleSelection:YES];
	[ov setDataSource:source];
	[ov setDelegate:(id) source];
	[ov reloadData];
	[ov expandItem:nil expandChildren:YES];
	return ov;
}

// Everything expanded and nothing selected again: expanding an item does not bring back what was expanded below it.
static void reset(NSOutlineView *ov)
{
	[ov expandItem:nil expandChildren:YES];
	[ov deselectAll:nil];
	expect([ov numberOfRows] == 7, "the fixture is back to seven rows");
}

static void selectItems(NSOutlineView *ov, id first, id second)
{
	NSMutableIndexSet *rows = [NSMutableIndexSet indexSetWithIndex:[ov rowForItem:first]];
	if (second != nil)
		[rows addIndex:[ov rowForItem:second]];
	[ov selectRowIndexes:rows byExtendingSelection:NO];
}

// YES when exactly the given items (and no others) are selected.
static BOOL selectedItemsAre(NSOutlineView *ov, id first, id second)
{
	NSIndexSet *rows = [ov selectedRowIndexes];
	NSUInteger want = (first != nil) + (second != nil);
	if ([rows count] != want)
		return NO;
	if (first != nil && ![rows containsIndex:[ov rowForItem:first]])
		return NO;
	if (second != nil && ![rows containsIndex:[ov rowForItem:second]])
		return NO;
	return YES;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		setvbuf(stdout, NULL, _IONBF, 0);

		Node *a1a = node(@"A1a", nil), *a2 = node(@"A2", nil), *b = node(@"B", nil), *c1 = node(@"C1", nil);
		Node *a1 = node(@"A1", [NSArray arrayWithObject:a1a]);
		Node *a = node(@"A", [NSArray arrayWithObjects:a1, a2, nil]);
		Node *c = node(@"C", [NSArray arrayWithObject:c1]);
		Source *source = [[[Source alloc] init] autorelease];
		source.roots = [NSArray arrayWithObjects:a, b, c, nil];
		NSOutlineView *ov = makeOutline(source);
		Counter *counter = [[[Counter alloc] init] autorelease];
		[[NSNotificationCenter defaultCenter] addObserver:counter selector:@selector(changed:)
		                                             name:NSOutlineViewSelectionDidChangeNotification object:ov];

		expect([ov numberOfRows] == 7, "the fixture shows seven rows");

		// A selected item below the collapsed one keeps its selection (its row changes).
		selectItems(ov, b, nil);
		selectionChanges = 0;
		[ov collapseItem:a];
		expect([ov numberOfRows] == 4, "collapsing A leaves four rows");
		expect(selectedItemsAre(ov, b, nil) && [ov selectedRow] == 1, "B stays selected when the rows above it go away");
		expect(selectionChanges == 0, "rows that only moved announce no selection change");

		// A selected item above the collapsed one is unaffected.
		reset(ov);
		selectItems(ov, a2, nil);
		[ov collapseItem:c];
		expect(selectedItemsAre(ov, a2, nil), "an item above the collapsed one stays selected");
		reset(ov);

		// A selected descendant loses its selection; the collapsed item does not take it.
		selectItems(ov, a1a, nil);
		[ov collapseItem:a];
		expect([[ov selectedRowIndexes] count] == 0, "collapsing A deselects A1a and selects nothing else");
		reset(ov);

		// Descendants and an item below: only the item below stays selected.
		selectItems(ov, a1a, b);
		selectionChanges = 0;
		[ov collapseItem:a];
		expect(selectedItemsAre(ov, b, nil), "collapsing A deselects A1a and keeps B");
		expect(selectionChanges == 1, "the selection change is announced once");
		reset(ov);

		// Collapsing a nested item deselects its children and keeps the rest of the selection.
		selectItems(ov, a1a, c1);
		[ov collapseItem:a1];
		expect(selectedItemsAre(ov, c1, nil), "collapsing A1 deselects A1a and keeps C1");
		reset(ov);

		// -collapseItem:collapseChildren: deselects the rows that go away.
		selectItems(ov, a1a, nil);
		[ov collapseItem:a collapseChildren:YES];
		expect([[ov selectedRowIndexes] count] == 0, "collapseChildren: deselects A1a, and neither A nor A1 is selected");
		reset(ov);

		// An item whose rows are not selected leaves the selection alone, and an empty selection stays empty.
		selectItems(ov, a, nil);
		selectionChanges = 0;
		[ov collapseItem:c];
		expect(selectedItemsAre(ov, a, nil) && selectionChanges == 0, "an unrelated collapse changes nothing");
		reset(ov);
		[ov deselectAll:nil];
		[ov collapseItem:a];
		expect([[ov selectedRowIndexes] count] == 0, "an empty selection stays empty");
		reset(ov);

		// A delegate that refuses the collapse leaves the rows and the selection alone.
		selectItems(ov, a1a, nil);
		source.refuseCollapse = YES;
		[ov collapseItem:a];
		expect([ov isItemExpanded:a] && selectedItemsAre(ov, a1a, nil), "a refused collapse keeps the selection");
		source.refuseCollapse = NO;

		// Collapsing an item that is already collapsed changes nothing.
		[ov collapseItem:c];
		selectItems(ov, b, nil);
		[ov collapseItem:c];
		expect(selectedItemsAre(ov, b, nil), "collapsing a collapsed item keeps the selection");

		[[NSNotificationCenter defaultCenter] removeObserver:counter];
	}
	if (failures)
		printf("%d failures\n", failures);
	else
		printf("all passed\n");
	return failures ? 1 : 0;
}
