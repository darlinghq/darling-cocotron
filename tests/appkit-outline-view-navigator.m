/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A project-navigator style outline view: a view-based NSOutlineView whose
 * cell views hold an NSTextField bound to "objectValue.name", showing a tree
 * whose children arrive after the outline view is on screen (loaded on a
 * background queue, delivered on the main queue). Two ways to feed it, each
 * checked for the rows and labels that must be visible after the children came
 * and after a deeper level came:
 * - a data source (outlineView:child:ofItem: and friends), refreshed with the
 *   documented -reloadItem:reloadChildren:;
 * - an NSTreeController bound to the outline view ("content" to
 *   arrangedObjects), whose children key path is read when a node is first
 *   asked for its children, refreshed either with the documented
 *   -rearrangeObjects or by the model change alone (the controller follows the
 *   children of the items it showed, see the QUIRK in NSTreeController.m).
 *   -rearrangeObjects keeps the root and the nodes of objects that are still
 *   there, so the expansion survives it; the cell views get the model object
 *   of their node as objectValue without the delegate setting it. After the
 *   model-change-only refresh an expanded deeper group stays expanded and the
 *   selection stays at its index path when a sibling is inserted above (as on macOS 26.7.3 and 10.14.4).
 * - a tree controller whose contentArray is bound to an array that is changed
 *   in place (an insertion through the KVC proxy) and then replaced.
 * An expanded item stays expanded when its children arrive through a reload.
 * Evidence for the tree controller behaviour: macOS 26.1, probe p29.
 *
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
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

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

@interface Node : NSObject {
@public
	NSString *name;
	BOOL group;
	NSMutableArray *children;
}
- (id)initWithName:(NSString *)n group:(BOOL)g;
- (BOOL)isLeaf;
@end
@implementation Node
- (id)initWithName:(NSString *)n group:(BOOL)g
{
	if ((self = [super init])) {
		name = [n copy];
		group = g;
		children = [[NSMutableArray alloc] init];
	}
	return self;
}
- (NSString *)name { return name; }
- (NSMutableArray *)children { return children; }
- (void)setChildren:(NSMutableArray *)c
{
	[children autorelease];
	children = [c retain];
}
- (BOOL)isLeaf { return !group; }
- (NSUInteger)countOfChildren { return [children count]; }
- (id)objectInChildrenAtIndex:(NSUInteger)i { return [children objectAtIndex:i]; }
- (void)insertObject:(id)o inChildrenAtIndex:(NSUInteger)i { [children insertObject:o atIndex:i]; }
- (void)removeObjectFromChildrenAtIndex:(NSUInteger)i { [children removeObjectAtIndex:i]; }
@end

@interface Counter : NSObject {
@public
	int count;
}
@end
@implementation Counter
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
	count++;
}
@end

// The delegate and the data source of both outline views. In the data source mode the items are Nodes, in the tree
// controller mode NSTreeNodes whose represented objects are the Nodes.
@interface Navigator : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
	Node *project;
	BOOL treeNodes;
}
@end
@implementation Navigator
static Node *nodeOf(id item)
{
	return [item isKindOfClass:[NSTreeNode class]] ? [item representedObject] : item;
}
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
	return item == nil ? 1 : [[nodeOf(item) children] count];
}
- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
	return item == nil ? project : [[nodeOf(item) children] objectAtIndex:index];
}
- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
	return ((Node *)item)->group;
}
- (NSView *)outlineView:(NSOutlineView *)outlineView viewForTableColumn:(NSTableColumn *)column item:(id)item
{
	NSTableCellView *view = [[[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 200, 17)] autorelease];
	NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 200, 17)] autorelease];
	[field setBezeled:NO];
	[field setDrawsBackground:NO];
	[field setEditable:NO];
	[view addSubview:field];
	[view setTextField:field];
	// A bound outline view sets the objectValue itself (to the model object); a data source one does not.
	if (!treeNodes)
		[view setObjectValue:nodeOf(item)];
	[field bind:@"value" toObject:view withKeyPath:@"objectValue.name" options:nil];
	return view;
}
@end

static NSString *labelAtRow(NSOutlineView *outline, NSInteger row)
{
	NSTableCellView *view = [outline viewAtColumn:0 row:row makeIfNecessary:YES];
	NSString *label = [[view textField] stringValue];
	return label != nil ? label : @"(none)";
}

static NSString *labels(NSOutlineView *outline)
{
	NSMutableArray *names = [NSMutableArray array];
	for (NSInteger row = 0; row < [outline numberOfRows]; row++)
		[names addObject:labelAtRow(outline, row)];
	return [names componentsJoinedByString:@","];
}

static void show(NSWindow *window)
{
	[window display];
	spin(0.3);
}

// Calls block on a background queue and waits for the main queue to have run what it delivered.
static void deliverLater(void (^onMain)(void))
{
	__block BOOL delivered = NO;
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		dispatch_async(dispatch_get_main_queue(), ^{
			onMain();
			delivered = YES;
		});
	});
	for (int i = 0; i < 100 && !delivered; i++)
		spin(0.05);
	spin(0.2);
}

static void checkRows(NSOutlineView *outline, NSWindow *window, const char *when, NSString *expected)
{
	char what[300];
	show(window);
	NSString *got = labels(outline);
	snprintf(what, sizeof what, "%s: rows show '%s' (got '%s')", when, [expected UTF8String], [got UTF8String]);
	expect([got isEqualToString:expected], what);
}

static NSOutlineView *makeOutline(NSWindow *window, Navigator *navigator)
{
	NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)] autorelease];
	NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)] autorelease];
	NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
	[column setWidth:250];
	[outline addTableColumn:column];
	[outline setOutlineTableColumn:column];
	[outline setHeaderView:nil];
	[outline setDelegate:navigator];
	[scroll setDocumentView:outline];
	[[window contentView] addSubview:scroll];
	return outline;
}

static Node *makeProject(void)
{
	return [[[Node alloc] initWithName:@"Project" group:YES] autorelease];
}

// The children that arrive: main.swift, then the group Products, and later the product under Products.
static void addFirstChildren(Node *project)
{
	NSMutableArray *kids = [project mutableArrayValueForKey:@"children"];
	[kids addObject:[[[Node alloc] initWithName:@"main.swift" group:NO] autorelease]];
	[kids addObject:[[[Node alloc] initWithName:@"Products" group:YES] autorelease]];
}

static void addProduct(Node *project)
{
	Node *products = [[project children] objectAtIndex:1];
	[[products mutableArrayValueForKey:@"children"] addObject:[[[Node alloc] initWithName:@"Tool" group:NO] autorelease]];
}

static void testDataSource(NSWindow *window)
{
	Navigator *navigator = [[[Navigator alloc] init] autorelease];
	navigator->project = makeProject();
	NSOutlineView *outline = makeOutline(window, navigator);
	[outline setDataSource:navigator];

	checkRows(outline, window, "data source: first", @"Project");
	[outline expandItem:navigator->project];
	checkRows(outline, window, "data source: group with no children yet, expanded", @"Project");
	expect([outline isItemExpanded:navigator->project], "data source: the empty group is expanded");

	deliverLater(^{
		addFirstChildren(navigator->project);
		[outline reloadItem:navigator->project reloadChildren:YES];
	});
	checkRows(outline, window, "data source: children arrived", @"Project,main.swift,Products");
	expect([outline isItemExpanded:navigator->project], "data source: the group stays expanded after the reload");

	deliverLater(^{
		addProduct(navigator->project);
		[outline reloadItem:[[navigator->project children] objectAtIndex:1] reloadChildren:YES];
	});
	[outline expandItem:[[navigator->project children] objectAtIndex:1]];
	checkRows(outline, window, "data source: a deeper level arrived", @"Project,main.swift,Products,Tool");
	[[outline enclosingScrollView] removeFromSuperview];
}

// Bound to a tree controller; refresh decides how the controller is told that the model changed.
static void testTreeController(NSWindow *window, BOOL rearrange, const char *mode)
{
	char when[300];
	Navigator *navigator = [[[Navigator alloc] init] autorelease];
	navigator->project = makeProject();
	navigator->treeNodes = YES;
	NSTreeController *tree = [[[NSTreeController alloc] initWithContent:nil] autorelease];
	[tree setChildrenKeyPath:@"children"];
	[tree setLeafKeyPath:@"isLeaf"];
	[tree setContent:[NSArray arrayWithObject:navigator->project]];
	NSOutlineView *outline = makeOutline(window, navigator);
	[outline bind:@"content" toObject:tree withKeyPath:@"arrangedObjects" options:nil];

	snprintf(when, sizeof when, "tree controller (%s): first", mode);
	checkRows(outline, window, when, @"Project");
	expect([[[outline viewAtColumn:0 row:0 makeIfNecessary:YES] objectValue] isKindOfClass:[Node class]],
	       "tree controller: a cell view the delegate did not give an objectValue gets the model object, not the node");
	[outline expandItem:[outline itemAtRow:0]];
	expect([outline isItemExpanded:[outline itemAtRow:0]], "tree controller: the empty group is expandable and expanded");

	NSTreeNode *root = [tree arrangedObjects];
	NSTreeNode *projectNode = [outline itemAtRow:0];

	deliverLater(^{
		addFirstChildren(navigator->project);
		if (rearrange)
			[tree rearrangeObjects];
	});
	snprintf(when, sizeof when, "tree controller (%s): children arrived", mode);
	checkRows(outline, window, when, @"Project,main.swift,Products");
	expect([tree arrangedObjects] == root && [[root childNodes] objectAtIndex:0] == projectNode,
	       "tree controller: the root and the project node are the same objects after the change");
	expect([outline isItemExpanded:projectNode], "tree controller: the group stays expanded, whatever refreshed the tree");

	if (rearrange)
		[outline expandItem:[outline itemAtRow:2]];
	NSTreeNode *productsNode = [outline itemAtRow:2];
	deliverLater(^{
		addProduct(navigator->project);
		if (rearrange)
			[tree rearrangeObjects];
	});
	if (!rearrange)
		[outline expandItem:[outline itemAtRow:2]];
	snprintf(when, sizeof when, "tree controller (%s): a deeper level arrived", mode);
	checkRows(outline, window, when, @"Project,main.swift,Products,Tool");
	expect([outline itemAtRow:2] == productsNode && [outline isItemExpanded:productsNode] && [outline isItemExpanded:projectNode],
	       "tree controller: the nodes of the groups are the same objects and both groups are expanded");

	if (!rearrange) {
		// A sibling inserted above the selected row: the expanded group keeps its node, so stays expanded
		[outline bind:@"selectionIndexPaths" toObject:tree withKeyPath:@"selectionIndexPaths" options:nil];
		[tree setSelectionIndexPath:[[NSIndexPath indexPathWithIndex:0] indexPathByAddingIndex:0]];
		show(window);
		expect([outline selectedRow] == 1, "tree controller: the selected path selects main.swift's row");
		deliverLater(^{
			Node *first = [[[Node alloc] initWithName:@"Assets" group:NO] autorelease];
			[[navigator->project mutableArrayValueForKey:@"children"] insertObject:first atIndex:0];
		});
		checkRows(outline, window, "tree controller (model change only): a sibling arrived above",
		          @"Project,Assets,main.swift,Products,Tool");
		expect([outline isItemExpanded:[outline itemAtRow:3]], "tree controller: the expanded group stays expanded");
		// the selection stays at its index path: the new first child is selected (macOS 26.7.3 and 10.14.4)
		expect([outline selectedRow] == 1 && [[[tree selectedObjects] lastObject] isEqual:[[navigator->project children] objectAtIndex:0]],
		       "tree controller: the selection stays at its index path, now on the sibling that arrived");
		[tree setPreservesSelection:NO];
		deliverLater(^{
			[[navigator->project mutableArrayValueForKey:@"children"] removeObjectAtIndex:0];
		});
		show(window);
		expect([outline selectedRow] == 1 && [[[tree selectedObjects] lastObject] isEqual:[[navigator->project children] objectAtIndex:0]],
		       "tree controller: the selection stays at its index path after a removal above it with preservesSelection NO");
		[outline unbind:@"selectionIndexPaths"];
	}
	[outline unbind:@"content"];
	[[outline enclosingScrollView] removeFromSuperview];
}

// The probe's first cases: one child added to the model of a node that read its children, then -rearrangeObjects.
// The controller posts arrangedObjects and the node's childNodes once for the model change and once more for
// -rearrangeObjects, and keeps the root and the node.
static void testNotifications(void)
{
	Node *project = makeProject();
	NSTreeController *tree = [[[NSTreeController alloc] initWithContent:nil] autorelease];
	[tree setChildrenKeyPath:@"children"];
	[tree setLeafKeyPath:@"isLeaf"];
	[tree setContent:[NSArray arrayWithObject:project]];
	NSTreeNode *root = [tree arrangedObjects];
	NSTreeNode *node = [[root childNodes] objectAtIndex:0];
	expect([[node childNodes] count] == 0, "notifications: the project node read its (no) children");
	Counter *onTree = [[[Counter alloc] init] autorelease], *onNode = [[[Counter alloc] init] autorelease];
	[tree addObserver:onTree forKeyPath:@"arrangedObjects" options:0 context:NULL];
	[node addObserver:onNode forKeyPath:@"childNodes" options:0 context:NULL];

	[[project mutableArrayValueForKey:@"children"] addObject:[[[Node alloc] initWithName:@"main.swift" group:NO] autorelease]];
	spin(0.1);
	expect([tree arrangedObjects] == root && [[root childNodes] objectAtIndex:0] == node && [[node childNodes] count] == 1,
	       "notifications: after the model change the root and the node are the same and have the child");
	expect(onTree->count == 1 && onNode->count == 1, "notifications: the model change posted arrangedObjects and childNodes once each");

	[tree rearrangeObjects];
	spin(0.1);
	expect([tree arrangedObjects] == root && [[root childNodes] objectAtIndex:0] == node && [[node childNodes] count] == 1,
	       "notifications: after -rearrangeObjects the root and the node are the same and have the child");
	expect(onTree->count == 2 && onNode->count == 2, "notifications: -rearrangeObjects posted one more of each");
	[tree removeObserver:onTree forKeyPath:@"arrangedObjects"];
	[node removeObserver:onNode forKeyPath:@"childNodes"];
}

// A holder whose roots array is changed in place through its indexed accessors.
@interface Holder : NSObject {
@public
	NSMutableArray *roots;
}
@end
@implementation Holder
- (NSMutableArray *)roots { return roots; }
- (void)setRoots:(NSMutableArray *)r
{
	[roots autorelease];
	roots = [r retain];
}
- (NSUInteger)countOfRoots { return [roots count]; }
- (id)objectInRootsAtIndex:(NSUInteger)i { return [roots objectAtIndex:i]; }
- (void)insertObject:(id)o inRootsAtIndex:(NSUInteger)i { [roots insertObject:o atIndex:i]; }
- (void)removeObjectFromRootsAtIndex:(NSUInteger)i { [roots removeObjectAtIndex:i]; }
@end

static void testContentArray(NSWindow *window)
{
	Navigator *navigator = [[[Navigator alloc] init] autorelease];
	navigator->treeNodes = YES;
	Holder *holder = [[[Holder alloc] init] autorelease];
	[holder setRoots:[NSMutableArray arrayWithObject:[[[Node alloc] initWithName:@"A" group:NO] autorelease]]];
	NSTreeController *tree = [[[NSTreeController alloc] initWithContent:nil] autorelease];
	[tree setChildrenKeyPath:@"children"];
	[tree setLeafKeyPath:@"isLeaf"];
	[tree bind:@"contentArray" toObject:holder withKeyPath:@"roots" options:nil];
	NSOutlineView *outline = makeOutline(window, navigator);
	[outline bind:@"content" toObject:tree withKeyPath:@"arrangedObjects" options:nil];

	checkRows(outline, window, "content array: first", @"A");
	[[holder mutableArrayValueForKey:@"roots"] addObject:[[[Node alloc] initWithName:@"B" group:NO] autorelease]];
	checkRows(outline, window, "content array: a root added in place through the KVC proxy", @"A,B");
	NSMutableArray *replacement = [NSMutableArray array];
	for (NSString *name in [NSArray arrayWithObjects:@"C", @"D", @"E", nil])
		[replacement addObject:[[[Node alloc] initWithName:name group:NO] autorelease]];
	[holder setRoots:replacement];
	checkRows(outline, window, "content array: the array replaced", @"C,D,E");
	[outline unbind:@"content"];
	[tree unbind:@"contentArray"];
	[[outline enclosingScrollView] removeFromSuperview];
}

int main(void)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 300)
		                                               styleMask:NSWindowStyleMaskTitled
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window orderFront:nil];
		testDataSource(window);
		testTreeController(window, YES, "rearrangeObjects");
		testTreeController(window, NO, "model change only");
		testNotifications();
		testContentArray(window);
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
