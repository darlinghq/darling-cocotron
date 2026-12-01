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
 * Needs a display (X11 or Wayland) and PIXEL_GRAB, a command taking the window title and
 * "label x y" triples (window points, top-left origin) and printing "pixel <label> RRGGBB", such as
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
		const char *grab = getenv("PIXEL_GRAB");
		if (grab == NULL) {
			printf("SKIP PIXEL_GRAB is not set\n");
			return 0;
		}
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@TITLE];
		[window setBackgroundColor:[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1]];
		NSView *container = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)] autorelease];
		[[window contentView] addSubview:container];
		[container addSubview:whiteLayerView(NSMakeRect(0, 0, 100, 100))];
		[container addSubview:[[[BlackView alloc] initWithFrame:NSMakeRect(20, 20, 60, 60)] autorelease]];
		[container addSubview:[[[BlackView alloc] initWithFrame:NSMakeRect(120, 20, 60, 60)] autorelease]];
		[container addSubview:whiteLayerView(NSMakeRect(100, 0, 100, 100))];
		[window orderFront:nil];
		[window display];
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
		checkPixels(grab);
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
