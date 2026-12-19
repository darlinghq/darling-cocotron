/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * -[NSSplitView setPosition:ofDividerAtIndex:] collapses and expands subviews
 * the way the NSSplitViewDelegate and Cocoa split view documentation
 * describe: a subview the delegate lets collapse
 * (splitView:canCollapseSubview:) collapses when the divider goes past the
 * midpoint of the room it needs, which is its minimum as the delegate
 * constrains the divider, and comes back when the divider leaves that zone;
 * short of the midpoint the divider stops at the minimum. A collapsed subview
 * takes no room, so the room of its divider, minPossiblePositionOfDividerAtIndex:
 * and maxPossiblePositionOfDividerAtIndex: are those of the visible neighbour.
 * Checked on Mac OS X 10.14.4 (macOS 26.7.3 differs in the room around a
 * collapsed middle subview): at exactly the midpoint the subview comes back,
 * and with the first subview collapsed minPossiblePositionOfDividerAtIndex: is
 * the start of the room, not the delegate's minimum. The divider rectangle
 * checks use Darling's -dividerRectAtIndex: and -dividerIndexAtPoint:.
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

// The delegate: the first subview collapses and needs 100 points (collapsibleFirst), or the
// second collapses and needs 100 points (collapsibleSecond).
// Instance variables are declared: the i386 (fragile) runtime cannot synthesize them.
@interface Delegate : NSObject <NSSplitViewDelegate> {
	BOOL collapsibleFirst, collapsibleSecond;
}
@property BOOL collapsibleFirst, collapsibleSecond;
@end
@implementation Delegate
@synthesize collapsibleFirst, collapsibleSecond;
- (BOOL)splitView:(NSSplitView *)sv canCollapseSubview:(NSView *)subview
{
	NSView *first = [[sv subviews] objectAtIndex:0];
	return subview == first ? collapsibleFirst : collapsibleSecond;
}
- (CGFloat)splitView:(NSSplitView *)sv constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i
{
	return collapsibleFirst ? proposed + 100 : proposed;
}
- (CGFloat)splitView:(NSSplitView *)sv constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i
{
	return collapsibleSecond ? proposed - 100 : proposed;
}
@end

@interface NSSplitView (Private)
- (NSUInteger)dividerIndexAtPoint:(NSPoint)point;
- (NSRect)dividerRectAtIndex:(NSInteger)index;
- (CGFloat)positionOfDividerAtIndex:(NSInteger)index;
@end

static CGFloat len(NSView *v, BOOL vertical) { return vertical ? NSWidth([v frame]) : NSHeight([v frame]); }
static CGFloat start(NSView *v, BOOL vertical) { return vertical ? NSMinX([v frame]) : NSMinY([v frame]); }

static NSSplitView *makeSplit(BOOL vertical, NSArray *lengths)
{
	NSSplitView *sv = [[[NSSplitView alloc] initWithFrame:vertical ? NSMakeRect(0, 0, 400, 100) : NSMakeRect(0, 0, 100, 400)] autorelease];
	[sv setVertical:vertical];
	for (NSNumber *n in lengths) {
		CGFloat l = [n doubleValue];
		[sv addSubview:[[[NSView alloc] initWithFrame:vertical ? NSMakeRect(0, 0, l, 100) : NSMakeRect(0, 0, 100, l)] autorelease]];
	}
	[sv adjustSubviews];
	return sv;
}

static void testFirstCollapses(BOOL vertical)
{
	NSString *tag = vertical ? @"vertical" : @"horizontal";
	Delegate *d = [[[Delegate alloc] init] autorelease];
	d.collapsibleFirst = YES;
	NSSplitView *sv = makeSplit(vertical, @[ @150, @241 ]);
	[sv setDelegate:d];
	NSView *a = [[sv subviews] objectAtIndex:0], *b = [[sv subviews] objectAtIndex:1];
	CGFloat t = [sv dividerThickness], total = len(a, vertical) + len(b, vertical);

	[sv setPosition:200 ofDividerAtIndex:0];
	expect(len(a, vertical) == 200 && start(b, vertical) == 200 + t && len(b, vertical) == total - 200,
	       [NSString stringWithFormat:@"%@: a position inside the room moves the divider", tag]);

	[sv setPosition:60 ofDividerAtIndex:0];
	expect(![sv isSubviewCollapsed:a] && len(a, vertical) == 100,
	       [NSString stringWithFormat:@"%@: short of the midpoint of the minimum the divider stops at the minimum (%g)", tag, len(a, vertical)]);

	[sv setPosition:40 ofDividerAtIndex:0];
	expect([sv isSubviewCollapsed:a] && start(b, vertical) == t && len(b, vertical) == total,
	       [NSString stringWithFormat:@"%@: past the midpoint the first subview collapses and the second takes its room", tag]);

	// its divider is at the start of the split view, drawn and grabbed there, not where the subview used to end
	NSRect rect = [sv dividerRectAtIndex:0];
	NSPoint inside = vertical ? NSMakePoint(NSMidX(rect), 50) : NSMakePoint(50, NSMidY(rect));
	expect((vertical ? NSMinX(rect) : NSMinY(rect)) == 0 && [sv positionOfDividerAtIndex:0] == 0 && [sv dividerIndexAtPoint:inside] == 0,
	       [NSString stringWithFormat:@"%@: the divider of the collapsed first subview is at the start and can be grabbed (%@)", tag, NSStringFromRect(rect)]);

	// QUIRK test: with the first subview collapsed the minimum is the start of the room, not the delegate's 100
	expect([sv minPossiblePositionOfDividerAtIndex:0] == 0 && [sv maxPossiblePositionOfDividerAtIndex:0] == total,
	       [NSString stringWithFormat:@"%@: collapsed first subview: min %g and max %g", tag,
	        [sv minPossiblePositionOfDividerAtIndex:0], [sv maxPossiblePositionOfDividerAtIndex:0]]);

	[sv setPosition:30 ofDividerAtIndex:0];
	expect([sv isSubviewCollapsed:a] && len(b, vertical) == total, [NSString stringWithFormat:@"%@: it stays collapsed", tag]);
	[sv setPosition:50 ofDividerAtIndex:0];
	// QUIRK test: exactly at the midpoint the subview comes back (observed); at its minimum (our choice, not observed)
	expect(![sv isSubviewCollapsed:a] && len(a, vertical) == 100, [NSString stringWithFormat:@"%@: at the midpoint it comes back", tag]);

	[sv setPosition:60 ofDividerAtIndex:0];
	expect(![sv isSubviewCollapsed:a] && len(a, vertical) == 100 && start(b, vertical) == 100 + t && len(b, vertical) == total - 100,
	       [NSString stringWithFormat:@"%@: leaving the zone brings it back at its minimum", tag]);
}

static void testSecondCollapses(BOOL vertical)
{
	NSString *tag = vertical ? @"vertical" : @"horizontal";
	Delegate *d = [[[Delegate alloc] init] autorelease];
	d.collapsibleSecond = YES;
	NSSplitView *sv = makeSplit(vertical, @[ @291, @100 ]);
	[sv setDelegate:d];
	NSView *a = [[sv subviews] objectAtIndex:0], *b = [[sv subviews] objectAtIndex:1];
	CGFloat t = [sv dividerThickness], total = len(a, vertical) + len(b, vertical);

	[sv setPosition:200 ofDividerAtIndex:0];
	expect(len(a, vertical) == 200 && len(b, vertical) == total - 200, [NSString stringWithFormat:@"%@: a position inside the room moves the divider", tag]);

	[sv setPosition:350 ofDividerAtIndex:0];
	expect([sv isSubviewCollapsed:b] && ![sv isSubviewCollapsed:a] && len(a, vertical) == total && start(a, vertical) == 0,
	       [NSString stringWithFormat:@"%@: past the midpoint the second subview collapses (first is %g long)", tag, len(a, vertical)]);

	[sv setPosition:300 ofDividerAtIndex:0];
	expect(![sv isSubviewCollapsed:b] && len(a, vertical) == total - 100 && start(b, vertical) == total - 100 + t && len(b, vertical) == 100,
	       [NSString stringWithFormat:@"%@: leaving the zone brings it back at its minimum (%g, %g)", tag, len(a, vertical), len(b, vertical)]);
}

static void testRoomAroundCollapsed(BOOL vertical)
{
	NSString *tag = vertical ? @"vertical" : @"horizontal";
	NSSplitView *sv = makeSplit(vertical, @[ @100, @100, @100 ]);
	NSView *p0 = [[sv subviews] objectAtIndex:0], *p1 = [[sv subviews] objectAtIndex:1], *p2 = [[sv subviews] objectAtIndex:2];
	CGFloat t = [sv dividerThickness];

	[p1 setHidden:YES];
	[sv adjustSubviews];
	// divider 0 is next to the collapsed subview: the first can only shrink
	expect([sv minPossiblePositionOfDividerAtIndex:0] == 0 && [sv maxPossiblePositionOfDividerAtIndex:0] == len(p0, vertical),
	       [NSString stringWithFormat:@"%@: room of the divider before a collapsed subview: %g to %g", tag,
	        [sv minPossiblePositionOfDividerAtIndex:0], [sv maxPossiblePositionOfDividerAtIndex:0]]);
	// divider 1 is next to it on the other side: the third can only shrink
	CGFloat edge = len(p0, vertical) + t;
	expect([sv minPossiblePositionOfDividerAtIndex:1] == edge && [sv maxPossiblePositionOfDividerAtIndex:1] == edge + len(p2, vertical),
	       [NSString stringWithFormat:@"%@: room of the divider after a collapsed subview: %g to %g, expected %g to %g", tag,
	        [sv minPossiblePositionOfDividerAtIndex:1], [sv maxPossiblePositionOfDividerAtIndex:1], edge, edge + len(p2, vertical)]);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		for (int v = 1; v >= 0; v--) {
			testFirstCollapses(v);
			testSecondCollapses(v);
			testRoomAroundCollapsed(v);
		}
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
