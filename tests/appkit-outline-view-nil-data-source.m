/*
 * An outline view whose data source and delegate were set to nil has no items:
 * -isExpandable: answers NO for an item it was given earlier, and expanding,
 * collapsing and reloading raise nothing. An application that tears an outline
 * view down by clearing the data source and the delegate and then reloading
 * does this with the items it had expanded.
 *
 * QUIRK test: the documentation does not say what an outline view without a
 * data source answers. This test passes unchanged on macOS 26.7.3 and 10.14.4
 * (x86_64 and i386), which is the evidence for the behaviour.
 *
 * The test expands an item of a data source, then
 * - clears the data source and the delegate and reloads;
 * - asks -isExpandable: for the item, which is a plain string and no tree node;
 * - expands the item, with and without its children, and collapses it, with
 *   and without its children;
 * - reloads the item and the data.
 * None raises, nothing is expandable and the view has no rows. A data source
 * that provides items gives the rows and the expansion again.
 *
 * The bound case pins that the change leaves the tree controller path as it
 * was: an outline view whose "content" is bound to the arrangedObjects of an
 * NSTreeController, with no data source, gets a group node that is expandable,
 * a leaf node that is not, and the rows of the expanded group.
 *
 * No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define EXPECT(condition, what) do { \
	BOOL ok_ = (condition); \
	printf("%s %s\n", ok_ ? "PASS" : "FAIL", what); \
	if (!ok_) failures++; \
} while (0)

// One group with two leaves.
@interface TreeSource : NSObject
@end
@implementation TreeSource
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
	if (item == nil)
		return 1;
	return [item isEqual:@"group"] ? 2 : 0;
}
- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
	if (item == nil)
		return @"group";
	return index == 0 ? @"first" : @"second";
}
- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
	return [item isEqual:@"group"];
}
@end

// Runs one call of the outline view and reports whether it raised.
static BOOL raises(NSOutlineView *outlineView, SEL selector, id argument)
{
	@try {
		[outlineView performSelector:selector withObject:argument];
	} @catch (NSException *e) {
		printf("     %s raised %s\n", sel_getName(selector), [[e name] UTF8String]);
		return YES;
	}
	return NO;
}

// -isExpandable: answers NO, and raises nothing.
static BOOL answersNo(NSOutlineView *outlineView, id item)
{
	@try {
		return ![outlineView isExpandable:item];
	} @catch (NSException *e) {
		printf("     isExpandable: raised %s\n", [[e name] UTF8String]);
		return NO;
	}
}

// "content" bound to an NSTreeController, no data source: the group "a" (one
// child) and the leaf "b" are the top-level nodes.
static void testBoundContent(void)
{
	NSArray *content = [NSArray arrayWithObjects:
		[NSDictionary dictionaryWithObjectsAndKeys:@"a", @"name",
			[NSArray arrayWithObject:[NSDictionary dictionaryWithObject:@"a1" forKey:@"name"]], @"children", nil],
		[NSDictionary dictionaryWithObject:@"b" forKey:@"name"], nil];
	NSTreeController *tree = [[[NSTreeController alloc] initWithContent:nil] autorelease];
	[tree setChildrenKeyPath:@"children"];
	[tree setContent:content];
	[tree rearrangeObjects];

	NSOutlineView *outlineView = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)] autorelease];
	NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
	[outlineView addTableColumn:column];
	[outlineView setOutlineTableColumn:column];
	[outlineView bind:@"content" toObject:tree withKeyPath:@"arrangedObjects" options:nil];

	NSArray *nodes = [[tree arrangedObjects] childNodes];
	EXPECT([nodes count] == 2, "bound: the tree controller has two top-level nodes");
	if ([nodes count] != 2)
		return;
	id group = [nodes objectAtIndex:0];
	id leaf = [nodes objectAtIndex:1];
	EXPECT([outlineView numberOfRows] == 2, "bound: the two top-level nodes are the rows");
	EXPECT([outlineView isExpandable:group], "bound: a node with children is expandable");
	EXPECT(![outlineView isExpandable:leaf], "bound: a leaf node is not expandable");
	[outlineView expandItem:group];
	EXPECT([outlineView isItemExpanded:group], "bound: the group is expanded");
	EXPECT([outlineView numberOfRows] == 3, "bound: the expanded group shows its child");
	[outlineView expandItem:leaf];
	EXPECT(![outlineView isItemExpanded:leaf], "bound: a leaf does not expand");
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];

		TreeSource *source = [[[TreeSource alloc] init] autorelease];
		NSOutlineView *outlineView = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)] autorelease];
		NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
		[outlineView addTableColumn:column];
		[outlineView setOutlineTableColumn:column];
		[outlineView setDataSource:source];
		[outlineView setDelegate:source];

		EXPECT([outlineView isExpandable:@"group"], "the data source's group is expandable");
		[outlineView expandItem:@"group"];
		EXPECT([outlineView isItemExpanded:@"group"], "the group is expanded");
		EXPECT([outlineView numberOfRows] == 3, "the group and its two leaves are the rows");

		[outlineView setDataSource:nil];
		[outlineView setDelegate:nil];
		EXPECT(answersNo(outlineView, @"group"), "without a data source nothing is expandable (no raise)");
		EXPECT(answersNo(outlineView, @"first"), "without a data source a leaf is not expandable (no raise)");

		EXPECT(!raises(outlineView, @selector(reloadData), nil), "reloadData raises nothing without a data source");
		EXPECT([outlineView numberOfRows] == 0, "there are no rows without a data source");
		EXPECT(!raises(outlineView, @selector(expandItem:), @"group"), "expandItem: raises nothing without a data source");
		EXPECT(![outlineView isItemExpanded:@"group"], "the group is not expanded without a data source");
		EXPECT(!raises(outlineView, @selector(collapseItem:), @"group"), "collapseItem: raises nothing without a data source");
		EXPECT(!raises(outlineView, @selector(reloadItem:), @"group"), "reloadItem: raises nothing without a data source");

		@try {
			[outlineView expandItem:@"group" expandChildren:YES];
			[outlineView collapseItem:@"group" collapseChildren:YES];
			EXPECT(YES, "expanding and collapsing with the children raises nothing");
		} @catch (NSException *e) {
			printf("     raised %s\n", [[e name] UTF8String]);
			EXPECT(NO, "expanding and collapsing with the children raises nothing");
		}

		[outlineView setDataSource:source];
		[outlineView setDelegate:source];
		EXPECT([outlineView isExpandable:@"group"], "a data source gives the expandable group again");
		[outlineView expandItem:@"group"];
		EXPECT([outlineView numberOfRows] == 3, "a data source gives the rows again");

		testBoundContent();
	}
	printf("%s\n", failures ? "FAILED" : "PASSED");
	return failures ? 1 : 0;
}
