/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * NSOutlineView keyboard navigation, as the Human Interface Guidelines for
 * outline views describe it: Right Arrow expands the selected item, Left
 * Arrow collapses it and, when it is already collapsed (or a leaf), selects
 * its parent; Option with the arrow expands or collapses the children too.
 * Behaviour checked on macOS 26.7.3 and Mac OS X 10.14.4: Option+Right on an
 * item that is already expanded changes nothing, and NSOutlineView does not
 * implement moveRight:/moveLeft: (the keys are handled in keyDown:).
 * Only public API is used. No display needed. No ARC. Prints PASS/FAIL lines.
 *
 *   A            (expandable)
 *     A1         (expandable)
 *       A1a
 *     A2
 *   B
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

// Instance variables are declared: the i386 (fragile) runtime cannot synthesize them.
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
}
@property(retain) NSArray *roots;
@end
@implementation Source
@synthesize roots;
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
@end

static void press(NSOutlineView *ov, unichar key, NSEventModifierFlags flags)
{
	NSString *s = [NSString stringWithFormat:@"%C", key];
	NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
	                         modifierFlags:flags | NSEventModifierFlagFunction | NSEventModifierFlagNumericPad
	                             timestamp:0 windowNumber:0 context:nil
	                            characters:s charactersIgnoringModifiers:s
	                             isARepeat:NO keyCode:key == NSRightArrowFunctionKey ? 124 : 123];
	[ov keyDown:e];
}

static void selectItem(NSOutlineView *ov, id item)
{
	[ov selectRowIndexes:[NSIndexSet indexSetWithIndex:[ov rowForItem:item]] byExtendingSelection:NO];
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];

		Node *a1a = node(@"A1a", nil), *a2 = node(@"A2", nil), *b = node(@"B", nil);
		Node *a1 = node(@"A1", [NSArray arrayWithObject:a1a]);
		Node *a = node(@"A", [NSArray arrayWithObjects:a1, a2, nil]);
		Source *source = [[[Source alloc] init] autorelease];
		source.roots = [NSArray arrayWithObjects:a, b, nil];

		NSOutlineView *ov = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
		NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
		[ov addTableColumn:column];
		[ov setOutlineTableColumn:column];
		[ov setDataSource:source];
		[ov reloadData];

		selectItem(ov, a);
		press(ov, NSRightArrowFunctionKey, 0);
		expect([ov isItemExpanded:a], "Right expands the selected item");
		expect([ov numberOfRows] == 4 && ![ov isItemExpanded:a1], "Right expands one level only");
		expect([ov selectedRow] == 0, "Right keeps the selection on the item");

		press(ov, NSRightArrowFunctionKey, 0);
		expect([ov isItemExpanded:a] && [ov numberOfRows] == 4, "Right on an expanded item changes nothing");

		selectItem(ov, b);
		press(ov, NSRightArrowFunctionKey, 0);
		expect([ov numberOfRows] == 4 && [ov selectedRow] == [ov rowForItem:b], "Right on a leaf changes nothing");

		selectItem(ov, a);
		press(ov, NSLeftArrowFunctionKey, 0);
		expect(![ov isItemExpanded:a] && [ov numberOfRows] == 2, "Left collapses the selected expanded item");
		expect([ov selectedRow] == 0, "Left on an expanded item keeps the selection");

		press(ov, NSLeftArrowFunctionKey, 0);
		expect([ov selectedRow] == 0 && [ov numberOfRows] == 2, "Left on a collapsed top-level item changes nothing");

		[ov expandItem:a];
		selectItem(ov, a1);
		press(ov, NSLeftArrowFunctionKey, 0);
		expect([ov selectedRow] == [ov rowForItem:a], "Left on a collapsed item selects its parent");

		selectItem(ov, a2);
		press(ov, NSLeftArrowFunctionKey, 0);
		expect([ov selectedRow] == [ov rowForItem:a] && [ov isItemExpanded:a], "Left on a leaf selects its parent without collapsing it");

		[ov collapseItem:a];
		selectItem(ov, a);
		press(ov, NSRightArrowFunctionKey, NSEventModifierFlagOption);
		expect([ov isItemExpanded:a] && [ov isItemExpanded:a1] && [ov numberOfRows] == 5, "Option+Right expands the children too");

		selectItem(ov, a);
		press(ov, NSLeftArrowFunctionKey, NSEventModifierFlagOption);
		expect(![ov isItemExpanded:a] && ![ov isItemExpanded:a1], "Option+Left collapses the children too");

		// a nested expanded item collapses and stays selected (it does not also jump to its parent)
		[ov expandItem:a];
		selectItem(ov, a);
		press(ov, NSRightArrowFunctionKey, NSEventModifierFlagOption);
		expect([ov isItemExpanded:a] && ![ov isItemExpanded:a1], "Option+Right on an expanded item leaves it and its children as they are");
		[ov expandItem:a1];
		selectItem(ov, a1);
		press(ov, NSLeftArrowFunctionKey, 0);
		expect(![ov isItemExpanded:a1] && [ov selectedRow] == [ov rowForItem:a1], "Left on an expanded nested item collapses it and keeps it selected");

		// several rows, none expanded: Left leaves the selection alone
		NSMutableIndexSet *two = [NSMutableIndexSet indexSetWithIndex:[ov rowForItem:a1]];
		[two addIndex:[ov rowForItem:a2]];
		[ov selectRowIndexes:two byExtendingSelection:NO];
		press(ov, NSLeftArrowFunctionKey, 0);
		expect([[ov selectedRowIndexes] isEqualToIndexSet:two], "Left on several collapsed rows changes nothing");
		[ov collapseItem:a];

		selectItem(ov, a);
		expect(![ov respondsToSelector:@selector(moveRight:)] && ![ov respondsToSelector:@selector(moveLeft:)],
		       "the outline view does not implement moveRight: and moveLeft:");

		[ov deselectAll:nil];
		press(ov, NSRightArrowFunctionKey, 0);
		press(ov, NSLeftArrowFunctionKey, 0);
		expect([ov numberOfRows] == 2 && [ov selectedRow] == -1, "no selection: the arrows do nothing");

		[ov selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
		[ov expandItem:a];
		[ov selectRowIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)] byExtendingSelection:NO];
		press(ov, NSLeftArrowFunctionKey, 0);
		expect(![ov isItemExpanded:a], "several selected rows: Left collapses the expanded ones");

		[ov setDataSource:nil];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
