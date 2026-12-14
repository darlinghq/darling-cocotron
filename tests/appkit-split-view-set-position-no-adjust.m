/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * -[NSSplitView setPosition:ofDividerAtIndex:] never calls -adjustSubviews, not even in a subclass that overrides
 * it, and posts one NSSplitViewWillResizeSubviewsNotification and one NSSplitViewDidResizeSubviewsNotification
 * (the delegate's splitViewWillResizeSubviews: and splitViewDidResizeSubviews:) from inside the call when it
 * collapses a subview, brings it back, moves the divider or is given the position the divider already has
 * (macOS 26.1, probe x13c). Xcode's DVTSplitView overrides -adjustSubviews and
 * calls setPosition: from it, so a setPosition: that called -adjustSubviews would recurse until the stack
 * overflows. Checked on macOS 26.1: plain and Auto Layout split views, every step.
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

// Delegate constraints: the divider of subview i has at least 100 points before it (min of divider 0 = proposed + 100)
// and 100 after it (max of the last divider = proposed - 100); every subview may collapse.
// Instance variables are declared: the i386 (fragile) runtime cannot synthesize them.
@interface Delegate : NSObject <NSSplitViewDelegate> {
	int will, did;
}
- (int)will;
- (int)did;
- (void)reset;
@end
@implementation Delegate
- (int)will { return will; }
- (int)did { return did; }
- (void)reset { will = did = 0; }
- (BOOL)splitView:(NSSplitView *)sv canCollapseSubview:(NSView *)subview { return YES; }
- (CGFloat)splitView:(NSSplitView *)sv constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i
{
	return i == 0 ? proposed + 100 : proposed;
}
- (CGFloat)splitView:(NSSplitView *)sv constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i
{
	return i == (NSInteger)[[sv subviews] count] - 2 ? proposed - 100 : proposed;
}
- (void)splitViewWillResizeSubviews:(NSNotification *)n { will++; }
- (void)splitViewDidResizeSubviews:(NSNotification *)n { did++; }
@end

// Counts -adjustSubviews calls made while a setPosition:ofDividerAtIndex: is in progress.
@interface CountingSplitView : NSSplitView {
	int depth, calls;
}
- (int)calls;
@end
@implementation CountingSplitView
- (int)calls { return calls; }
- (void)setPosition:(CGFloat)p ofDividerAtIndex:(NSInteger)i
{
	depth++;
	[super setPosition:p ofDividerAtIndex:i];
	depth--;
}
- (void)adjustSubviews
{
	if (depth > 0)
		calls++;
	[super adjustSubviews];
}
@end

// Lays out with setPosition: from -adjustSubviews, as DVTSplitView does; a depth guard reports instead of crashing.
@interface ReentrantSplitView : NSSplitView {
	int depth, maxDepth;
	BOOL armed, flip;
}
- (int)maxDepth;
- (void)arm;
@end
@implementation ReentrantSplitView
- (int)maxDepth { return maxDepth; }
- (void)arm { armed = YES; }
- (void)adjustSubviews
{
	if (!armed || depth >= 20) {
		if (depth >= 20)
			maxDepth = depth;
		[super adjustSubviews];
		return;
	}
	depth++;
	if (depth > maxDepth)
		maxDepth = depth;
	flip = !flip;
	[self setPosition:flip ? 10 : 250 ofDividerAtIndex:0];
	depth--;
}
@end

static CGFloat width(NSView *v) { return NSWidth([v frame]); }

static void testThree(BOOL autolayout)
{
	NSString *tag = autolayout ? @"auto layout" : @"plain";
	Delegate *d = [[[Delegate alloc] init] autorelease];
	CountingSplitView *sv = [[[CountingSplitView alloc] initWithFrame:NSMakeRect(0, 0, 620, 100)] autorelease];
	[sv setVertical:YES];
	[sv setDelegate:d];
	for (int i = 0; i < 3; i++)
		[sv addSubview:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)] autorelease]];
	if (autolayout)
		[sv setTranslatesAutoresizingMaskIntoConstraints:NO];
	[sv adjustSubviews];
	NSView *a = [[sv subviews] objectAtIndex:0], *c = [[sv subviews] objectAtIndex:2];

	struct { CGFloat pos; int div; const char *name; BOOL coll0, coll2; int notes; } steps[] = {
		{ 10, 0, "collapse the first subview", YES, NO, 1 },
		{ 200, 0, "bring it back", NO, NO, 1 },
		{ 615, 1, "collapse the last subview", NO, YES, 1 },
		{ 100, 0, "no change of state", NO, YES, 1 },
		{ 100, 0, "the same position again", NO, YES, 1 },
	};
	for (int i = 0; i < 5; i++) {
		[d reset];
		int before = [sv calls];
		[sv setPosition:steps[i].pos ofDividerAtIndex:steps[i].div];
		NSString *what = [NSString stringWithUTF8String:steps[i].name];
		expect([sv calls] == before, [NSString stringWithFormat:@"%@: %@: no -adjustSubviews call (%d)", tag, what, [sv calls] - before]);
		expect([d will] == steps[i].notes && [d did] == steps[i].notes, [NSString stringWithFormat:@"%@: %@: will and did %d each (%d, %d)", tag, what, steps[i].notes, [d will], [d did]]);
		expect([sv isSubviewCollapsed:a] == steps[i].coll0 && [a isHidden] == steps[i].coll0 && [sv isSubviewCollapsed:c] == steps[i].coll2 && [c isHidden] == steps[i].coll2,
		       [NSString stringWithFormat:@"%@: %@: collapsed states %d and %d", tag, what, [sv isSubviewCollapsed:a], [sv isSubviewCollapsed:c]]);
	}
}

static void testTwoSubviews(void)
{
	Delegate *d = [[[Delegate alloc] init] autorelease];
	NSSplitView *sv = [[[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 601, 100)] autorelease];
	[sv setVertical:YES];
	[sv setDelegate:d];
	for (int i = 0; i < 2; i++)
		[sv addSubview:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)] autorelease]];
	[sv adjustSubviews];
	NSView *a = [[sv subviews] objectAtIndex:0], *b = [[sv subviews] objectAtIndex:1];
	CGFloat t = [sv dividerThickness];

	[sv setPosition:10 ofDividerAtIndex:0];
	expect([sv isSubviewCollapsed:a], @"two subviews: the first collapses");
	[sv setPosition:310 ofDividerAtIndex:0];
	expect(![sv isSubviewCollapsed:a] && width(a) == 310 && ![sv isSubviewCollapsed:b] && width(b) == 601 - 310 - t,
	       [NSString stringWithFormat:@"two subviews: the first comes back at 310 and the second stays (%g, %g, collapsed %d)", width(a), width(b), [sv isSubviewCollapsed:b]]);
}

// The controller reapplies its items' limits from splitViewDidResizeSubviews: with setPosition:, which posts the
// notification again: its guard must stop the re-entry, and the handler must have run (extra Did posts, divider at the limit).
@interface DidCounter : NSObject {
	int count;
}
- (int)count;
- (void)didResize:(NSNotification *)n;
@end
@implementation DidCounter
- (int)count { return count; }
- (void)didResize:(NSNotification *)n { count++; }
@end

static void testController(void)
{
	NSSplitViewController *c = [[[NSSplitViewController alloc] init] autorelease];
	NSSplitView *sv = [c splitView];
	(void)[c view];
	NSMutableArray *items = [NSMutableArray array];
	for (int i = 0; i < 3; i++) {
		NSViewController *vc = [[[NSViewController alloc] init] autorelease];
		[vc setView:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)] autorelease]];
		NSSplitViewItem *item = [NSSplitViewItem splitViewItemWithViewController:vc];
		[c addSplitViewItem:item];
		[items addObject:item];
	}
	[[items objectAtIndex:0] setMaximumThickness:150];
	[sv setFrame:NSMakeRect(0, 0, 620, 100)];
	[sv adjustSubviews];
	DidCounter *counter = [[[DidCounter alloc] init] autorelease];
	[[NSNotificationCenter defaultCenter] addObserver:counter selector:@selector(didResize:)
	                                             name:NSSplitViewDidResizeSubviewsNotification object:sv];
	[sv setPosition:250 ofDividerAtIndex:0];
	[[NSNotificationCenter defaultCenter] removeObserver:counter];
	NSView *first = [[sv subviews] objectAtIndex:0];
	expect(width(first) <= 150, [NSString stringWithFormat:@"controller: the first item is held to its maximum thickness (%g)", width(first)]);
	expect([counter count] > 1 && [counter count] < 20,
	       [NSString stringWithFormat:@"controller: its Did handler ran setPosition: again and the re-entry stopped (%d Did posts)", [counter count]]);
}

static void testReentrant(void)
{
	Delegate *d = [[[Delegate alloc] init] autorelease];
	ReentrantSplitView *sv = [[[ReentrantSplitView alloc] initWithFrame:NSMakeRect(0, 0, 601, 100)] autorelease];
	[sv setVertical:YES];
	[sv setDelegate:d];
	for (int i = 0; i < 2; i++)
		[sv addSubview:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)] autorelease]];
	[sv adjustSubviews];
	[sv arm];
	[sv adjustSubviews];
	// each call collapses or expands the first subview; if setPosition: called -adjustSubviews it would recurse to the guard
	expect([sv maxDepth] == 1, [NSString stringWithFormat:@"a subclass that calls setPosition: from -adjustSubviews is entered once (depth %d)", [sv maxDepth]]);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		testThree(NO);
		testThree(YES);
		testTwoSubviews();
		testController();
		testReentrant();
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
