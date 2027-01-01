/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * Collapsing the items of an NSSplitViewController, as the NSSplitViewItem
 * and NSSplitViewController documentation describe it:
 * - -[NSSplitViewItem setCollapsed:] collapses an item: the wrapper view of the item's view
 *   (the arranged subview of the split view, see appkit-split-view-item-wrapper.m) is hidden
 *   and the others take its room; setting it back brings the wrapper back;
 * - an item that canCollapse collapses when the user drags the divider past
 *   its minimum thickness (the controller answers
 *   splitView:canCollapseSubview:), and isCollapsed then says so;
 * - -toggleSidebar: collapses the first sidebar item or brings it back;
 * - an item that is collapsed when the controller's view loads starts hidden.
 *
 * Only public API is used. No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
	if (!ok)
		failures++;
}

static NSViewController *controllerWithView(void)
{
	NSViewController *controller = [[[NSViewController alloc] initWithNibName:nil bundle:nil] autorelease];
	controller.view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
	return controller;
}

static NSSplitViewController *makeController(NSSplitViewItem *sidebar, NSSplitViewItem *content)
{
	NSSplitViewController *split = [[[NSSplitViewController alloc] initWithNibName:nil bundle:nil] autorelease];
	[split addSplitViewItem:sidebar];
	[split addSplitViewItem:content];
	(void) split.view;
		NSSplitView *sv = split.splitView;
	[sv setFrame:NSMakeRect(0, 0, 600, 300)];
	[sv adjustSubviews];
	return split;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];

		NSViewController *sidebarController = controllerWithView(), *contentController = controllerWithView();
		NSSplitViewItem *sidebar = [NSSplitViewItem sidebarWithViewController:sidebarController];
		NSSplitViewItem *content = [NSSplitViewItem splitViewItemWithViewController:contentController];
		NSSplitViewController *split = makeController(sidebar, content);
		(void) split.view;
	NSSplitView *sv = split.splitView;
		NSView *sidebarView = [sidebarController.view superview], *contentView = [contentController.view superview];
		CGFloat t = [sv dividerThickness];

		expect([split splitView:sv canCollapseSubview:sidebarView] && ![split splitView:sv canCollapseSubview:contentView],
		       @"the controller lets a canCollapse item collapse, and no other");

		[sidebar setCollapsed:YES];
		expect([sidebarView isHidden] && [sv isSubviewCollapsed:sidebarView] && ![sidebarController.view isHidden], @"setCollapsed:YES hides the wrapper of the item's view and not the view");
		// the controller's thin divider is hidden when no pane is left on one side of it
		// (appkit-split-view-private-messages.m)
		expect(NSWidth([contentView frame]) == 600 && NSMinX([contentView frame]) == 0, @"the other item takes the room");

		[sidebar setCollapsed:NO];
		expect(![sidebarView isHidden] && NSWidth([sidebarView frame]) > 0 && NSWidth([sidebarView frame]) + NSWidth([contentView frame]) == 600 - t,
		       @"setCollapsed:NO brings the wrapper back");

		[split toggleSidebar:nil];
		expect([sidebar isCollapsed] && [sidebarView isHidden], @"toggleSidebar: collapses the sidebar");
		[split toggleSidebar:nil];
		expect(![sidebar isCollapsed] && ![sidebarView isHidden], @"toggleSidebar: brings it back");

		// dragging the divider past the sidebar's minimum (140) collapses it
		[sv setPosition:200 ofDividerAtIndex:0];
		expect(NSWidth([sidebarView frame]) == 200, @"a position inside the room moves the divider");
		[sv setPosition:10 ofDividerAtIndex:0];
		expect([sidebarView isHidden] && [sidebar isCollapsed],
		       @"dragging the divider past the minimum collapses the item, and the item knows");
		[sv setPosition:50 ofDividerAtIndex:0];
		expect([sidebarView isHidden] && [sidebar isCollapsed], @"short of the midpoint of the minimum it stays collapsed");
		[sv setPosition:80 ofDividerAtIndex:0];
		expect(![sidebarView isHidden] && ![sidebar isCollapsed] && NSWidth([sidebarView frame]) == 140,
		       @"past the midpoint it comes back at its minimum thickness");
		[sv setPosition:595 ofDividerAtIndex:0];
		expect(![contentView isHidden] && ![content isCollapsed], @"an item that cannot collapse does not");

		// collapsed before the view loads
		NSViewController *c1 = controllerWithView(), *c2 = controllerWithView();
		NSSplitViewItem *i1 = [NSSplitViewItem sidebarWithViewController:c1], *i2 = [NSSplitViewItem splitViewItemWithViewController:c2];
		[i1 setCollapsed:YES];
		expect([i1 isCollapsed], @"collapsing an item that is not in a split view yet is kept");
		NSSplitViewController *late = makeController(i1, i2);
		expect([[c1.view superview] isHidden] && [late.splitView isSubviewCollapsed:[c1.view superview]],
		       @"an item collapsed before it is added starts with its wrapper hidden");
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
