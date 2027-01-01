// CFLAGS: -framework AppKit
/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * A subview that comes back with -[NSSplitView setPosition:ofDividerAtIndex:] never gets a size without a length across
 * the split axis on the way: a -setFrameSize: override sees every size, and a nested split view in the subview, laid
 * out at a height of 0, would lose the proportions of its own subviews.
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

@interface Delegate : NSObject <NSSplitViewDelegate>
@end
@implementation Delegate
- (BOOL)splitView:(NSSplitView *)sv canCollapseSubview:(NSView *)subview
{
	return subview == [[sv subviews] objectAtIndex:0];
}
- (CGFloat)splitView:(NSSplitView *)sv constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i
{
	return proposed + 100;
}
@end

// Instance variables are declared: the i386 (fragile) runtime cannot synthesize them.
@interface SizeRecorder : NSView {
@public
	NSSize smallest;
	int calls;
}
@end
@implementation SizeRecorder
- (void)setFrameSize:(NSSize)size
{
	calls++;
	smallest.width = MIN(smallest.width, size.width);
	smallest.height = MIN(smallest.height, size.height);
	[super setFrameSize:size];
}
@end

static NSView *makeView(Class cls, CGFloat width, CGFloat height)
{
	return [[[cls alloc] initWithFrame:NSMakeRect(0, 0, width, height)] autorelease];
}

static void test(BOOL vertical)
{
	NSString *tag = vertical ? @"vertical" : @"horizontal";
	Delegate *d = [[[Delegate alloc] init] autorelease];
	NSSplitView *sv = (NSSplitView *)makeView([NSSplitView class], vertical ? 601 : 300, vertical ? 300 : 601);
	[sv setVertical:vertical];
	[sv setDelegate:d];
	SizeRecorder *pane = (SizeRecorder *)makeView([SizeRecorder class], 300, 300);
	[sv addSubview:pane];
	[sv addSubview:makeView([NSView class], 300, 300)];
	[sv adjustSubviews];

	// Split across the other axis, with subviews of unequal length.
	NSSplitView *inner = (NSSplitView *)makeView([NSSplitView class], NSWidth([pane bounds]), NSHeight([pane bounds]));
	[inner setVertical:!vertical];
	CGFloat length = (vertical ? NSHeight([inner bounds]) : NSWidth([inner bounds])) - [inner dividerThickness];
	for (int i = 0; i < 2; i++) {
		CGFloat part = i == 0 ? 100 : length - 100;
		[inner addSubview:vertical ? makeView([NSView class], NSWidth([inner bounds]), part) : makeView([NSView class], part, NSHeight([inner bounds]))];
	}
	[inner setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
	[pane addSubview:inner];
	[inner adjustSubviews];
	NSView *first = [[inner subviews] objectAtIndex:0];
	CGFloat before = vertical ? NSHeight([first frame]) : NSWidth([first frame]);
	expect(before == 100, [NSString stringWithFormat:@"%@: the nested first subview starts with a length of 100 (%g)", tag, before]);

	[sv setPosition:20 ofDividerAtIndex:0];
	expect([sv isSubviewCollapsed:pane], [NSString stringWithFormat:@"%@: the first subview collapses", tag]);

	pane->smallest = NSMakeSize(1e6, 1e6);
	pane->calls = 0;
	[sv setPosition:310 ofDividerAtIndex:0];
	expect(![sv isSubviewCollapsed:pane] && pane->calls > 0, [NSString stringWithFormat:@"%@: the subview comes back and is sized", tag]);
	CGFloat cross = vertical ? pane->smallest.height : pane->smallest.width;
	expect(cross == 300, [NSString stringWithFormat:@"%@: every size it gets spans the split view across the axis (smallest %g)", tag, cross]);
	CGFloat after = vertical ? NSHeight([first frame]) : NSWidth([first frame]);
	expect(after == before, [NSString stringWithFormat:@"%@: the nested first subview keeps its length (%g)", tag, after]);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		test(YES);
		test(NO);
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
