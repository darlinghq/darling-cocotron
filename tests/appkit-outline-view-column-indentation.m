/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * How the outline column of an NSOutlineView with autoresizesOutlineColumn
 * changes its width when items expand and collapse. The widths were measured
 * on macOS 26.7.3 through the public API; the test passes there too:
 * - each level the deepest shown item gains or loses changes the width by
 *   indentationPerLevel, whatever the cells contain;
 * - a width set in between is kept, and the minimum and maximum width hold;
 * - no value is put into a data cell, so a view-based outline view may have
 *   object values that do not adopt NSCopying;
 * - without autoresizesOutlineColumn the width stays.
 *
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

// A path of up to four levels: "a", "a.a", ... Not NSCopying, unlike a string.
@interface Node : NSObject {
@public
	NSString *path;
	NSMutableArray *children;
}
@end
@implementation Node
+ (Node *)nodeWithPath:(NSString *)path
{
	Node *node = [[[Node alloc] init] autorelease];
	node->path = [path copy];
	node->children = [[NSMutableArray alloc] init];
	if ([path length] < 7)
		for (NSString *name in @[@"a", @"b"])
			[node->children addObject:[Node nodeWithPath:[path length] ? [NSString stringWithFormat:@"%@.%@", path, name] : name]];
	return node;
}
- (void)dealloc
{
	[path release];
	[children release];
	[super dealloc];
}
@end

@interface CellSource : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
	Node *root;
}
@end
@implementation CellSource
- (id)init
{
	if ((self = [super init]))
		root = [[Node nodeWithPath:@""] retain];
	return self;
}
- (void)dealloc
{
	[root release];
	[super dealloc];
}
- (void)replaceItems
{
	[root autorelease];
	root = [[Node nodeWithPath:@""] retain];
}
- (Node *)node:(id)item
{
	return item ? item : root;
}
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
	return [[self node:item]->children count];
}
- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
	return [[self node:item]->children objectAtIndex:index];
}
- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
	return [[self node:item]->children count] > 0;
}
- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{
	return @"a name that is a lot wider than the column it is shown in";
}
@end

@interface ViewSource : CellSource
@end
@implementation ViewSource
- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{
	return item;
}
- (NSView *)outlineView:(NSOutlineView *)outlineView viewForTableColumn:(NSTableColumn *)column item:(id)item
{
	return [[[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 50, 17)] autorelease];
}
@end

static const char *mode;
static NSWindow *window;
static NSOutlineView *tree;
static NSTableColumn *name;
static CellSource *source;

static void start(BOOL views, CGFloat width, CGFloat maxWidth)
{
	[tree setDataSource:nil];
	[tree setDelegate:nil];
	[source release];
	source = views ? [[ViewSource alloc] init] : [[CellSource alloc] init];

	NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)] autorelease];
	tree = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)] autorelease];
	name = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
	[name setMinWidth:20];
	[name setMaxWidth:maxWidth];
	[name setWidth:width];
	[tree setColumnAutoresizingStyle:NSTableViewNoColumnAutoresizing];
	[tree addTableColumn:name];
	[tree setOutlineTableColumn:name];
	[tree setIndentationPerLevel:20];
	[tree setAutoresizesOutlineColumn:YES];
	[scroll setDocumentView:tree];
	[window setContentView:scroll];
	[tree setDataSource:source];
	[tree setDelegate:source];
	[tree reloadData];
}

static Node *find(NSString *path)
{
	for (NSInteger row = 0; row < [tree numberOfRows]; row++) {
		Node *node = [tree itemAtRow:row];
		if ([node->path isEqual:path])
			return node;
	}
	printf("FAIL no row for %s\n", [path UTF8String]);
	failures++;
	return nil;
}

static void checkWidth(CGFloat expected, const char *when)
{
	char what[200];
	snprintf(what, sizeof what, "%s, %s: the outline column is %g points wide (got %g)", mode, when, expected, [name width]);
	expect(fabs([name width] - expected) < 0.01, what);
}

static void expand(NSString *path, CGFloat expected)
{
	[tree expandItem:find(path)];
	checkWidth(expected, [[@"expanded " stringByAppendingString:path] UTF8String]);
}

static void collapse(NSString *path, CGFloat expected)
{
	[tree collapseItem:find(path)];
	checkWidth(expected, [[@"collapsed " stringByAppendingString:path] UTF8String]);
}

static void reload(CGFloat expected)
{
	[tree reloadData];
	checkWidth(expected, "reloaded");
}

static void checkWidths(BOOL views)
{
	mode = views ? "view-based" : "cell-based";

	start(views, 120, 10000);
	checkWidth(120, "nothing expanded");
	expand(@"a", 140);
	expand(@"a.a", 160);
	expand(@"b", 160);
	expand(@"b.a", 160);
	collapse(@"a.a", 160); // b.a is as deep
	collapse(@"b.a", 140);
	collapse(@"a", 140);
	collapse(@"b", 120);

	// The items under a collapsed item keep their state and come back with it.
	start(views, 120, 10000);
	expand(@"a", 140);
	expand(@"a.a", 160);
	expand(@"a.a.a", 180);
	collapse(@"a", 120);
	expand(@"a", 180);
	[tree collapseItem:find(@"a") collapseChildren:YES];
	checkWidth(120, "collapsed a and its children");
	[tree expandItem:nil expandChildren:YES];
	checkWidth(180, "expanded everything");
	[tree collapseItem:nil collapseChildren:YES];
	checkWidth(120, "collapsed everything");

	start(views, 120, 10000);
	expand(@"a", 140);
	[name setWidth:300];
	expand(@"a.a", 320);
	collapse(@"a.a", 300);
	collapse(@"a", 280);

	start(views, 120, 130);
	expand(@"a", 130);
	expand(@"a.a", 130);
	collapse(@"a.a", 110);
	collapse(@"a", 90);

	start(views, 30, 10000);
	expand(@"a", 50);
	[name setWidth:25];
	collapse(@"a", 20);

	start(views, 120, 10000);
	[tree setAutoresizesOutlineColumn:NO];
	expand(@"a", 120);
	[tree setAutoresizesOutlineColumn:YES];
	[tree noteNumberOfRowsChanged];
	checkWidth(120, "autoresizing turned on");
	expand(@"a.a", 160);
	[tree setAutoresizesOutlineColumn:NO];
	collapse(@"a", 160);

	// A reload keeps the width, and the levels it shows are the least there is room for.
	start(views, 120, 10000);
	expand(@"a", 140);
	reload(140);
	expand(@"a.a", 160);
	collapse(@"a.a", 140);
	collapse(@"a", 140);

	start(views, 120, 10000);
	expand(@"a", 140);
	expand(@"a.a", 160);
	reload(160);
	collapse(@"a", 160);
	expand(@"a", 160);

	start(views, 120, 10000);
	expand(@"a", 140);
	collapse(@"a", 120);
	reload(120);
	expand(@"a", 140);
	collapse(@"a", 120);

	// Items that are new come back collapsed.
	start(views, 120, 10000);
	expand(@"a", 140);
	expand(@"a.a", 160);
	[source replaceItems];
	reload(160);
	expand(@"a", 160);
	expand(@"a.a", 160);
	expand(@"a.a.a", 180);
	collapse(@"a", 160);

	// Another indentation counts for the levels that come and go after it.
	start(views, 120, 10000);
	expand(@"a", 140);
	expand(@"a.a", 160);
	[tree setIndentationPerLevel:30];
	checkWidth(160, "changed indentation");
	collapse(@"a.a", 130);
	collapse(@"a", 100);
	expand(@"a", 130);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
		                                     styleMask:NSWindowStyleMaskTitled
		                                       backing:NSBackingStoreBuffered
		                                         defer:NO];
		checkWidths(NO);
		checkWidths(YES);
		printf(failures ? "FAIL %d checks failed\n" : "PASS all checks\n", failures);
	}
	return failures != 0;
}
