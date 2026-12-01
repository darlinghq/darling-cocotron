/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A view that overlaps a layer-backed sibling ordered below it is drawn above that sibling. On macOS the
 * views of a window are composited in one layer tree and the last subview is the top one; here the root
 * layer of a view has a native window of its own, which covers what the views without a layer draw in the
 * window's backing store, so such a view has to be layer-backed too. GoPro Player's timeline scrubber puts a
 * time label over a view that only sets its layer's background color to white: the label never showed.
 *
 * A borderless window with a red background holds, in a view without a layer, two pairs of overlapping
 * views of 100 x 100 points: a layer-backed white view with a black view added after it (the black one
 * must show), and a black view with a layer-backed white view added after it (the white one covers it).
 * Not measured on macOS: the expected pixels follow from the subview order.
 *
 * The structure behind the pixels is checked without reading any: the black view added after a layer-backed
 * sibling it overlaps (and its own subview) has a layer, the black view added before the layer-backed
 * sibling it overlaps, and a view that overlaps no layer-backed sibling, have none. These checks need a
 * display (X11 or Wayland) only.
 *
 * The pixel checks need PIXEL_GRAB too (they are skipped, with a SKIP line, without it): a command taking
 * the window title and "label x y" triples (window points, top-left origin) and printing "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TITLE "layer-backed-sibling-overlap"

static int failures;

@interface BlackView : NSView
@end
@implementation BlackView
- (void)drawRect:(NSRect)rect
{
	[[NSColor blackColor] setFill];
	NSRectFill(rect);
}
@end

static NSView *whiteLayerView(NSRect frame)
{
	NSView *view = [[[NSView alloc] initWithFrame:frame] autorelease];
	[view setWantsLayer:YES];
	[[view layer] setBackgroundColor:[[NSColor whiteColor] CGColor]];
	return view;
}

static void checkLayer(NSView *view, BOOL expected, const char *what)
{
	BOOL layered = [view layer] != nil;
	printf("%s %s: %s\n", layered == expected ? "PASS" : "FAIL", what, layered ? "layer-backed" : "no layer");
	if (layered != expected)
		failures++;
}

static void checkPixels(const char *grab)
{
	static const struct {
		const char *label;
		int x;
		unsigned expected;
		const char *what;
	} checks[] = {
		{"over", 50, 0x000000, "a view added after a layer-backed sibling it overlaps shows above it"},
		{"under", 150, 0xFFFFFF, "a layer-backed sibling added after a view it overlaps covers it"},
	};
	char command[1024];
	snprintf(command, sizeof command, "%s %s over 50 50 under 150 50", grab, TITLE);
	FILE *pipe = popen(command, "r");
	unsigned values[2];
	BOOL seen[2] = {NO, NO};
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[32];
		unsigned value;
		if (sscanf(line, "pixel %31s %x", label, &value) != 2)
			continue;
		for (int i = 0; i < 2; i++)
			if (strcmp(label, checks[i].label) == 0) {
				values[i] = value;
				seen[i] = YES;
			}
	}
	if (pipe != NULL)
		pclose(pipe);
	for (int i = 0; i < 2; i++) {
		BOOL match = seen[i];
		for (int shift = 0; match && shift < 24; shift += 8)
			if (abs((int) ((values[i] >> shift) & 0xFF) - (int) ((checks[i].expected >> shift) & 0xFF)) > 8)
				match = NO;
		if (seen[i])
			printf("%s %s: %06X (expected %06X)\n", match ? "PASS" : "FAIL", checks[i].what, values[i],
			       checks[i].expected);
		else
			printf("FAIL %s: no pixel read\n", checks[i].what);
		if (!match)
			failures++;
	}
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@TITLE];
		[window setBackgroundColor:[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1]];
		NSView *container = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)] autorelease];
		[[window contentView] addSubview:container];
		NSView *firstWhite = whiteLayerView(NSMakeRect(0, 0, 100, 100));
		NSView *above = [[[BlackView alloc] initWithFrame:NSMakeRect(20, 20, 60, 60)] autorelease];
		NSView *aboveChild = [[[BlackView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)] autorelease];
		NSView *below = [[[BlackView alloc] initWithFrame:NSMakeRect(120, 20, 60, 60)] autorelease];
		// Added after both layer-backed siblings and overlapping neither: stays as it is.
		NSView *apart = [[[BlackView alloc] initWithFrame:NSMakeRect(120, 70, 60, 20)] autorelease];
		[container addSubview:firstWhite];
		[above addSubview:aboveChild];
		[container addSubview:above];
		[container addSubview:below];
		[container addSubview:whiteLayerView(NSMakeRect(100, 0, 100, 60))];
		[container addSubview:apart];
		[window orderFront:nil];
		[window display];
		checkLayer(above, YES, "a view added after a layer-backed sibling it overlaps");
		checkLayer(aboveChild, YES, "its subview");
		checkLayer(below, NO, "a view added before the layer-backed sibling it overlaps");
		checkLayer(apart, NO, "a view that overlaps no layer-backed sibling ordered below it");
		const char *grab = getenv("PIXEL_GRAB");
		if (grab == NULL) {
			printf("SKIP pixel checks: PIXEL_GRAB is not set\n");
			[window orderOut:nil];
			[window release];
			printf("%s\n", failures ? "FAIL" : "PASS");
			return failures ? 1 : 0;
		}
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
		checkPixels(grab);
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
