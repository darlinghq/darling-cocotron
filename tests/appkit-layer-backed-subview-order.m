/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A layer-backed view that gets a window by being added to a view, or that changes its place among its siblings, is shown
 * in that place: over the layer-backed siblings below it and under those above it. In Darling each of these views has a
 * native window, so the window has to be told of the order. No ARC.
 *
 * The check reads that order from Darling itself; it needs a display (X11 or Wayland).
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

@interface NSView (DarlingNativeWindow)
- (id)_layerContextSubWindow;
@end

@interface NSObject (DarlingNativeWindow)
- (NSArray *)orderedSubWindows;
@end

static int failures;

static void check(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

static NSView *layered(void)
{
	NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)] autorelease];
	[view setWantsLayer:YES];
	return view;
}

static BOOL inOrder(NSWindow *window, NSView *lower, NSView *upper)
{
	NSArray *order = [[window performSelector:@selector(_platformWindow)] orderedSubWindows];
	NSUInteger a = [order indexOfObjectIdenticalTo:[lower _layerContextSubWindow]];
	NSUInteger b = [order indexOfObjectIdenticalTo:[upper _layerContextSubWindow]];
	return a != NSNotFound && b != NSNotFound && a < b;
}

static NSComparisonResult reversed(id a, id b, void *context)
{
	NSArray *views = (NSArray *)context;
	NSUInteger i = [views indexOfObjectIdenticalTo:a], j = [views indexOfObjectIdenticalTo:b];
	return i > j ? NSOrderedAscending : i < j ? NSOrderedDescending : NSOrderedSame;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 100, 100)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window orderFront:nil];
		if (![[window performSelector:@selector(_platformWindow)] respondsToSelector:@selector(orderedSubWindows)]) {
			printf("SKIP the backend does not tell the order\n");
			return 77;
		}
		NSView *content = [window contentView], *a = layered(), *b = layered(), *c = layered();
		NSView *holder = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)] autorelease];
		[holder addSubview:c];
		[content addSubview:a];
		[content addSubview:b];
		check(inOrder(window, a, b), "a view added last is above its sibling");
		[content addSubview:a positioned:NSWindowAbove relativeTo:nil];
		check(inOrder(window, b, a), "a view added again above its sibling is above it");
		[content addSubview:holder positioned:NSWindowBelow relativeTo:nil];
		check(inOrder(window, c, b), "a view in one that was added below is below");
		[content setSubviews:@[ a, b, holder ]];
		check(inOrder(window, a, b) && inOrder(window, b, c), "-setSubviews: changes the order");
		[content sortSubviewsUsingFunction:reversed context:[NSArray arrayWithObjects:a, b, holder, nil]];
		check(inOrder(window, c, b) && inOrder(window, b, a), "-sortSubviewsUsingFunction:context: changes the order");
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "ALL PASSED");
	return failures ? 1 : 0;
}
