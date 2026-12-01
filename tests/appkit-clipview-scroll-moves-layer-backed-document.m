/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Scrolling a clip view moves a layer-backed document view on the screen. The root layer of a view has a
 * native window placed in window coordinates, which has to follow when the bounds origin of a view above it
 * changes (a scroll), not only when a frame changes; with the window left where it was, the view scrolled
 * but its picture did not. GoPro Player's timeline scrubber scrolls a layer-backed document view in a clip
 * view while a video plays, and the timeline stood still.
 *
 * A borderless window holds a clip view of 100 x 100 points, without a layer, over a layer-backed document
 * view of 300 points that draws red, green and blue thirds. The point in the middle of the clip view shows
 * red, and green after the clip view scrolled by 100 points.
 * Not measured on macOS: the expected pixels follow from the scroll offset.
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

#define TITLE "clipview-scroll-layer-backed-document"

static int failures;

@interface ThirdsView : NSView
@end
@implementation ThirdsView
- (void)drawRect:(NSRect)rect
{
	NSColor *colors[3] = {[NSColor redColor], [NSColor greenColor], [NSColor blueColor]};
	for (int i = 0; i < 3; i++) {
		[colors[i] setFill];
		NSRectFill(NSMakeRect(i * 100, 0, 100, 100));
	}
}
@end

static unsigned pixelAt(const char *grab)
{
	char command[1024];
	snprintf(command, sizeof command, "%s %s middle 50 50", grab, TITLE);
	FILE *pipe = popen(command, "r");
	unsigned value = 0xFFFFFFFF;
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[32];
		unsigned v;
		if (sscanf(line, "pixel %31s %x", label, &v) == 2 && strcmp(label, "middle") == 0)
			value = v;
	}
	if (pipe != NULL)
		pclose(pipe);
	return value;
}

static void checkMiddle(const char *grab, unsigned expected, const char *what)
{
	unsigned value = pixelAt(grab);
	BOOL match = value != 0xFFFFFFFF;
	for (int shift = 0; match && shift < 24; shift += 8)
		if (abs((int) ((value >> shift) & 0xFF) - (int) ((expected >> shift) & 0xFF)) > 8)
			match = NO;
	printf("%s %s: %06X (expected %06X)\n", match ? "PASS" : "FAIL", what, value, expected);
	if (!match)
		failures++;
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
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 100, 100)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@TITLE];
		NSClipView *clip = [[[NSClipView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
		NSView *document = [[[ThirdsView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)] autorelease];
		[document setWantsLayer:YES];
		[clip setDocumentView:document];
		[[window contentView] addSubview:clip];
		[window orderFront:nil];
		[window display];
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
		checkMiddle(grab, 0xFF0000, "the first third of a layer-backed document shows in the clip view");
		[clip scrollToPoint:NSMakePoint(100, 0)];
		[window display];
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
		checkMiddle(grab, 0x00FF00, "after scrolling by 100 points the second third shows");
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
