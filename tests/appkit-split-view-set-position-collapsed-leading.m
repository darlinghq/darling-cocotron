/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * -[NSSplitView setPosition:ofDividerAtIndex:] with a collapsed (hidden)
 * subview before the divider. A collapsed subview takes no room and its
 * frame keeps the place it had, so the divider sits where the subview would
 * start, not at the edge of that old frame. Moving the divider next to it
 * must not move or shrink the subview on the other side of the divider (it
 * used to get a negative width, or be pushed along by the collapsed subview's
 * old position).
 *
 * Only public API is used; the layout is that of -adjustSubviews, which
 * keeps a divider for a collapsed subview. No display needed. No ARC.
 * Prints PASS/FAIL lines.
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

static CGFloat len(NSView *v, BOOL vertical) { return vertical ? NSWidth([v frame]) : NSHeight([v frame]); }
static CGFloat minEdge(NSView *v, BOOL vertical) { return vertical ? NSMinX([v frame]) : NSMinY([v frame]); }

static NSSplitView *makeSplit(BOOL vertical, NSInteger count, NSArray *hiddenIndexes)
{
	NSRect frame = vertical ? NSMakeRect(0, 0, 400, 100) : NSMakeRect(0, 0, 100, 400);
	NSSplitView *sv = [[[NSSplitView alloc] initWithFrame:frame] autorelease];
	[sv setVertical:vertical];
	for (NSInteger i = 0; i < count; i++) {
		NSView *v = [[[NSView alloc] initWithFrame:vertical ? NSMakeRect(0, 0, 100, 100) : NSMakeRect(0, 0, 100, 100)] autorelease];
		[sv addSubview:v];
	}
	[sv adjustSubviews];
	for (NSNumber *n in hiddenIndexes)
		[[[sv subviews] objectAtIndex:[n integerValue]] setHidden:YES];
	[sv adjustSubviews];
	return sv;
}

static BOOL sameFrames(NSArray *a, NSArray *b)
{
	for (NSUInteger i = 0; i < [a count]; i++)
		if (!NSEqualRects([[a objectAtIndex:i] rectValue], [[b objectAtIndex:i] rectValue]))
			return NO;
	return YES;
}

static NSArray *frames(NSSplitView *sv)
{
	NSMutableArray *r = [NSMutableArray array];
	for (NSView *v in [sv subviews])
		[r addObject:[NSValue valueWithRect:[v frame]]];
	return r;
}

static void testOrientation(BOOL vertical)
{
	NSString *tag = vertical ? @"vertical" : @"horizontal";

	// pane 0, collapsed pane 1, pane 2: the divider after the collapsed pane
	NSSplitView *sv = makeSplit(vertical, 3, @[ @1 ]);
	NSArray *before = frames(sv);
	CGFloat t = [sv dividerThickness];
	NSView *p0 = [[sv subviews] objectAtIndex:0], *p2 = [[sv subviews] objectAtIndex:2];
	CGFloat edge = minEdge(p0, vertical) + len(p0, vertical) + t;   // pane 1 would start here, so does its divider
	expect(minEdge(p2, vertical) == edge + t, [NSString stringWithFormat:@"%@: layout has pane 2 one divider past the collapsed pane's divider", tag]);

	CGFloat positions[] = { edge, edge - 30, edge - 200 };
	for (NSUInteger i = 0; i < 3; i++) {
		BOOL raised = NO;
		@try { [sv setPosition:positions[i] ofDividerAtIndex:1]; } @catch (NSException *e) { raised = YES; }
		expect(!raised && [[[sv subviews] objectAtIndex:1] isHidden] && sameFrames(before, frames(sv)),
		       [NSString stringWithFormat:@"%@: setPosition %g at or before the collapsed pane's divider leaves every pane alone", tag, positions[i]]);
	}

	// a position far past the end: nothing ends up with a negative length or outside the split view
	[sv setPosition:1000 ofDividerAtIndex:1];
	BOOL sane = YES;
	for (NSView *v in [sv subviews])
		if (len(v, vertical) < 0 || minEdge(v, vertical) < 0 || minEdge(v, vertical) + len(v, vertical) > 400)
			sane = NO;
	expect(sane, [NSString stringWithFormat:@"%@: setPosition past the end gives no negative or outside frame (%@)", tag, frames(sv)]);

	// a collapsed first pane: the later divider moves as it does without it
	sv = makeSplit(vertical, 3, @[ @0 ]);
	NSView *q1 = [[sv subviews] objectAtIndex:1], *q2 = [[sv subviews] objectAtIndex:2];
	CGFloat e1 = minEdge(q1, vertical) + len(q1, vertical);
	CGFloat total = len(q1, vertical) + len(q2, vertical);
	[sv setPosition:e1 + 10 ofDividerAtIndex:1];
	expect(minEdge(q1, vertical) + len(q1, vertical) == e1 + 10 &&
	       len(q1, vertical) + len(q2, vertical) == total,
	       [NSString stringWithFormat:@"%@: collapsed first pane: divider 1 moves by 10 and the panes keep their total", tag]);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		testOrientation(YES);
		testOrientation(NO);
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
