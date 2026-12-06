/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * What an NSOutlineView knows about expanded items survives the collapse of a parent and a reload: expanding the parent
 * again shows its children as they were (an expanded child is still expanded). Before, loading the rows dropped the state of
 * every item that had no row, so the children of a collapsed parent came back collapsed. The state of an item the data
 * source no longer has is still forgotten.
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

@interface Node : NSObject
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

@interface Source : NSObject <NSOutlineViewDataSource>
@property(retain) NSArray *roots;
@property(assign) id watched;
@property(assign) int watchedQueries;
@end
@implementation Source
@synthesize roots, watched, watchedQueries;
- (void)dealloc { [roots release]; [super dealloc]; }
- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(id)item
{
	if (item != nil && item == watched)
		watchedQueries++;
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
@end

static NSOutlineView *makeOutline(Source *source)
{
	NSOutlineView *ov = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
	NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
	[ov addTableColumn:column];
	[ov setOutlineTableColumn:column];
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
	expect([ov numberOfRows] == 7, "reset: seven rows again");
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

		expect([ov numberOfRows] == 7, "the fixture shows seven rows");

		// Expanded state below a collapsed parent
		[ov collapseItem:a];
		expect([ov numberOfRows] == 4, "collapsing A leaves four rows");
		expect([ov isItemExpanded:a1], "A1 is still expanded while A is collapsed");
		[ov expandItem:a];
		expect([ov numberOfRows] == 7 && [ov isItemExpanded:a1], "expanding A shows A1 expanded again");
		expect([ov rowForItem:a1a] == 2 && [ov rowForItem:a2] == 3, "A1a and A2 are back in their rows");

		// the data source is not asked about what is below a collapsed item to keep that state
		[ov collapseItem:a];
		source.watched = a1;
		source.watchedQueries = 0;
		[ov reloadData];
		expect([ov numberOfRows] == 4 && source.watchedQueries == 0, "loading the rows does not ask about the children of A1 below collapsed A");
		source.watched = nil;
		[ov expandItem:a];

		// the same across a reload of the data
		[ov collapseItem:a];
		[ov reloadData];
		[ov expandItem:a];
		expect([ov numberOfRows] == 7 && [ov isItemExpanded:a1], "A1 is expanded after a reload while A was collapsed");

		// the state of two levels below, and of a sibling of the collapsed item
		[ov collapseItem:a1];
		[ov collapseItem:a];
		[ov collapseItem:c];
		expect([ov numberOfRows] == 3, "A and C collapsed leave three rows");
		[ov expandItem:a];
		expect([ov numberOfRows] == 5 && ![ov isItemExpanded:a1], "an explicitly collapsed A1 stays collapsed");
		[ov expandItem:a1];
		[ov expandItem:c];
		expect([ov numberOfRows] == 7, "the fixture is back to seven rows");

		// collapseChildren: collapses what is below too, and that is kept
		[ov collapseItem:a collapseChildren:YES];
		[ov expandItem:a];
		expect([ov numberOfRows] == 6 && ![ov isItemExpanded:a1], "collapseChildren: leaves A1 collapsed");
		[ov expandItem:a1];

		// an item the data source dropped is forgotten once its parent is seen expanded without it
		[ov collapseItem:a];
		a.kids = [NSArray arrayWithObject:a2];
		[ov reloadData];
		[ov expandItem:a];
		a.kids = [NSArray arrayWithObjects:a1, a2, nil];
		[ov reloadData];
		expect([ov numberOfRows] == 6 && ![ov isItemExpanded:a1], "A1 comes back collapsed after the data source dropped it");
		[ov expandItem:a1];
		reset(ov);

		// and so is a top level item
		source.roots = [NSArray arrayWithObjects:a, b, nil];
		[ov reloadData];
		source.roots = [NSArray arrayWithObjects:a, b, c, nil];
		[ov reloadData];
		expect([ov numberOfRows] == 6 && ![ov isItemExpanded:c], "C comes back collapsed after the data source dropped it");
		[ov expandItem:c];
		reset(ov);

		// an item expanded while it is hidden has no recorded parent to be found under: it is forgotten at the next load
		Node *x1 = node(@"X1", nil), *x = node(@"X", [NSArray arrayWithObject:x1]);
		[ov collapseItem:a];
		a.kids = [NSArray arrayWithObjects:a1, a2, x, nil];
		[ov reloadData];
		[ov expandItem:x];
		a.kids = [NSArray arrayWithObjects:a1, a2, nil];
		[ov reloadData];
		expect(![ov isItemExpanded:x], "the state of an item expanded while hidden is forgotten at the next load");
		[ov expandItem:a];
		reset(ov);

		// an item below a dropped item is dropped with it
		Node *s = node(@"S", nil), *r = node(@"R", [NSArray arrayWithObject:s]);
		Node *q = node(@"Q", [NSArray arrayWithObject:r]), *other = node(@"Other", nil);
		Node *p = node(@"P", [NSArray arrayWithObject:q]);
		Source *chain = [[[Source alloc] init] autorelease];
		chain.roots = [NSArray arrayWithObject:p];
		NSOutlineView *cv = makeOutline(chain);
		expect([cv isItemExpanded:q] && [cv isItemExpanded:r], "the chain fixture starts with Q and R expanded");
		[cv collapseItem:p];
		p.kids = [NSArray arrayWithObject:other];
		[cv reloadData];
		expect([cv isItemExpanded:q] && [cv isItemExpanded:r], "Q and R keep their state while P is collapsed");
		[cv expandItem:p];
		p.kids = [NSArray arrayWithObject:q];
		[cv reloadData];
		expect(![cv isItemExpanded:q] && ![cv isItemExpanded:r], "Q and R are forgotten once P shows its children without them");
	}
	if (failures)
		printf("%d failures\n", failures);
	else
		printf("all passed\n");
	return failures ? 1 : 0;
}
