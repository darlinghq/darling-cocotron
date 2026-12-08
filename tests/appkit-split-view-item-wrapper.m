/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * The view of an NSSplitViewItem sits in a wrapper view, and the wrapper is the arranged subview of the split view of an
 * NSSplitViewController. Observed black-box on macOS 26.7.3 and Mac OS X 10.14.4 (x86_64; this test passes on both):
 * - the arranged subviews are the wrappers, never the item views; the item view is the only subview of its wrapper, fills
 *   it, and follows it when the split view is resized; the wrapper and the item view are constraint based;
 * - setCollapsed: on the item hides the wrapper (isSubviewCollapsed: is YES on it) and not the item view, and the item
 *   reports itself collapsed; setting it back shows the wrapper;
 * - hiding the item view does not collapse the item; hiding the wrapper does (the item reports itself collapsed);
 * - the controller is the delegate of its split view and answers splitView:canCollapseSubview: for a wrapper through
 *   the canCollapse of its item;
 * - after removeSplitViewItem: the item view stays in its wrapper and the wrapper leaves the split view; adding the item again
 *   puts a wrapper that holds the view into the split view.
 * Only public API. A window is needed. No ARC. Prints PASS/FAIL lines.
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

static void spin(void)
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
}

static NSSplitViewItem *makeItem(BOOL sidebar)
{
	NSViewController *controller = [[[NSViewController alloc] initWithNibName:nil bundle:nil] autorelease];
	controller.view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 300)] autorelease];
	return sidebar ? [NSSplitViewItem sidebarWithViewController:controller] : [NSSplitViewItem splitViewItemWithViewController:controller];
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];

		NSSplitViewController *split = [[[NSSplitViewController alloc] init] autorelease];
		NSSplitViewItem *first = makeItem(NO), *second = makeItem(NO), *third = makeItem(NO);
		[first setCanCollapse:YES];
		[split addSplitViewItem:first];
		[split addSplitViewItem:second];
		[split addSplitViewItem:third];

		NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 900, 400)
		                                                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
		                                                  backing:NSBackingStoreBuffered
		                                                    defer:NO] autorelease];
		[window setReleasedWhenClosed:NO];
		[window setContentViewController:split];
		[window setFrame:NSMakeRect(100, 100, 900, 400) display:YES];
		[window makeKeyAndOrderFront:nil];
		spin();

		NSSplitView *sv = [split splitView];
		NSView *firstView = [[first viewController] view], *secondView = [[second viewController] view];
		NSView *firstWrapper = [firstView superview], *secondWrapper = [secondView superview];

		// the hierarchy
		NSArray *arranged = [sv arrangedSubviews];
		BOOL wrapped = [arranged count] == 3;
		for (NSSplitViewItem *item in [split splitViewItems]) {
			NSView *view = [[item viewController] view], *wrapper = [view superview];
			wrapped = wrapped && ![arranged containsObject:view] && [arranged containsObject:wrapper] && [wrapper superview] == sv &&
			          [[wrapper subviews] count] == 1 && [[wrapper subviews] objectAtIndex:0] == view;
		}
		expect(wrapped, @"the arranged subviews are the wrappers, each holding only its item view");
		expect([firstWrapper isKindOfClass:[NSView class]] && ![firstWrapper isKindOfClass:[NSSplitView class]] && firstWrapper != sv,
		       @"the wrapper is a view of its own");
		expect(![firstWrapper translatesAutoresizingMaskIntoConstraints] && ![firstView translatesAutoresizingMaskIntoConstraints],
		       @"the wrapper and the item view are constraint based");
		expect(NSEqualRects([firstView frame], [firstWrapper bounds]) && NSEqualRects([secondView frame], [secondWrapper bounds]),
		       @"the item view fills its wrapper");
		expect(NSWidth([firstWrapper frame]) > 0 && NSWidth([secondWrapper frame]) > 0, @"the wrappers have room");

		[window setFrame:NSMakeRect(100, 100, 700, 400) display:YES];
		spin();
		expect(NSEqualRects([firstView frame], [firstWrapper bounds]) && NSEqualRects([secondView frame], [secondWrapper bounds]) &&
		       NSWidth([firstWrapper frame]) + NSWidth([secondWrapper frame]) + NSWidth([[[third viewController] view] superview].frame) <
		               700,
		       @"the item view follows its wrapper when the split view is resized");

		// the controller as the delegate
		expect([sv delegate] == split, @"the controller is the delegate of its split view");
		expect([split splitView:sv canCollapseSubview:firstWrapper] && ![split splitView:sv canCollapseSubview:secondWrapper],
		       @"canCollapseSubview: for a wrapper is the canCollapse of its item");

		// collapsing
		NSRect secondBefore = [secondWrapper frame];
		[first setCollapsed:YES];
		spin();
		expect([firstWrapper isHidden] && [sv isSubviewCollapsed:firstWrapper], @"setCollapsed:YES hides the wrapper");
		expect(![firstView isHidden] && [[firstView superview] superview] == sv, @"the item view is not hidden and stays in its wrapper");
		expect([first isCollapsed], @"the item reports itself collapsed");
		expect(NSWidth([secondWrapper frame]) > NSWidth(secondBefore), @"the others take the room of the collapsed item");
		[first setCollapsed:NO];
		spin();
		expect(![firstWrapper isHidden] && ![sv isSubviewCollapsed:firstWrapper] && ![first isCollapsed] && NSWidth([firstWrapper frame]) > 0,
		       @"setCollapsed:NO shows the wrapper again");

		// hiding views by hand
		[firstView setHidden:YES];
		spin();
		expect(![first isCollapsed] && ![firstWrapper isHidden] && ![sv isSubviewCollapsed:firstWrapper],
		       @"hiding the item view does not collapse the item");
		[firstView setHidden:NO];
		[firstWrapper setHidden:YES];
		spin();
		expect([first isCollapsed] && [sv isSubviewCollapsed:firstWrapper], @"hiding the wrapper collapses the item");
		[firstWrapper setHidden:NO];
		spin();
		expect(![first isCollapsed], @"showing the wrapper brings it back");

		// removing and adding an item
		[split removeSplitViewItem:second];
		spin();
		expect([secondView superview] == secondWrapper && [[secondWrapper subviews] count] == 1 && [secondWrapper superview] == nil &&
		       [[sv arrangedSubviews] count] == 2,
		       @"after removeSplitViewItem: the item view stays in its wrapper and the wrapper leaves the split view");
		[split insertSplitViewItem:second atIndex:1];
		spin();
		NSView *again = [secondView superview];
		expect([[sv arrangedSubviews] count] == 3 && [[sv arrangedSubviews] objectAtIndex:1] == again && [again superview] == sv &&
		       [[again subviews] count] == 1 && ![[sv arrangedSubviews] containsObject:secondView],
		       @"adding the item again puts a wrapper holding the view at its place");

		// the sidebar toggle hides the outermost wrapper of the sidebar view
		NSSplitViewController *side = [[[NSSplitViewController alloc] init] autorelease];
		NSSplitViewItem *sidebar = makeItem(YES), *main = makeItem(NO);
		[side addSplitViewItem:sidebar];
		[side addSplitViewItem:main];
		[window setContentViewController:side];
		[window setFrame:NSMakeRect(100, 100, 900, 400) display:YES];
		spin();
		NSView *outer = [[sidebar viewController] view];
		while ([outer superview] != [side splitView])
			outer = [outer superview];
		[side toggleSidebar:nil];
		spin();
		spin();
		expect([sidebar isCollapsed], @"toggleSidebar: collapses the sidebar item");
		expect([outer isHidden] || NSWidth([outer frame]) == 0, @"toggleSidebar: takes the outermost wrapper of the sidebar out of the layout");
		[side toggleSidebar:nil];
		spin();
		spin();
		expect(![sidebar isCollapsed] && ![outer isHidden] && NSWidth([outer frame]) > 0, @"toggleSidebar: again brings it back");

		[window orderOut:nil];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
