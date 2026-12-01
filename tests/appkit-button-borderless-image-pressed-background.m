/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A pressed button without a border and without a background colour does not paint a background of its own:
 * where its image is transparent, what is behind the button shows through, in the highlighted state as when idle.
 * (GoPro Player's play button, a borderless image button of the default type over the video, showed a white square
 * while the pointer was down.)
 *
 * A borderless window with a dark grey background holds two borderless image buttons of the default type
 * (highlighted by pushing in, changing gray and changing background), whose image is a blue disc with
 * transparent corners: one directly in the content view and one inside a layer-backed view. Each is
 * highlighted, as a mouse down does, and the pixels of a corner of the button's frame (outside the disc)
 * and of the disc must be the window colour and the blue.
 *
 * Needs a display (X11 or Wayland) and PIXEL_GRAB, a command taking the window title and "label x y" triples
 * (window points, top-left origin) and printing "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TITLE "borderless-image-button-pressed"

static int failures;

static NSImage *discImage(void)
{
	NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(40, 40)];
	[image lockFocus];
	[[NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:1] setFill];
	[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(0, 0, 40, 40)] fill];
	[image unlockFocus];
	return [image autorelease];
}

static NSButton *makeButton(NSRect frame)
{
	NSButton *button = [[[NSButton alloc] initWithFrame:frame] autorelease];
	[button setImage:discImage()];
	[button setImagePosition:NSImageOnly];
	[button setImageScaling:NSImageScaleNone];
	[button setBordered:NO];
	[button setTitle:@""];
	return button;
}

static void readPixels(const char *grab, const char *labels[], const int xs[], const int ys[], unsigned values[], BOOL seen[], int n)
{
	char command[2048];
	int len = snprintf(command, sizeof command, "%s %s", grab, TITLE);
	for (int i = 0; i < n; i++)
		len += snprintf(command + len, sizeof command - len, " %s %d %d", labels[i], xs[i], ys[i]);
	FILE *pipe = popen(command, "r");
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[32];
		unsigned value;
		if (sscanf(line, "pixel %31s %x", label, &value) != 2)
			continue;
		for (int i = 0; i < n; i++)
			if (strcmp(label, labels[i]) == 0) {
				values[i] = value;
				seen[i] = YES;
			}
	}
	if (pipe != NULL)
		pclose(pipe);
}

static void expectPixel(const char *what, BOOL seen, unsigned value, unsigned expected)
{
	BOOL match = seen;
	for (int shift = 0; match && shift < 24; shift += 8)
		if (abs((int) ((value >> shift) & 0xFF) - (int) ((expected >> shift) & 0xFF)) > 8)
			match = NO;
	if (seen)
		printf("%s %s: %06X (expected %06X)\n", match ? "PASS" : "FAIL", what, value, expected);
	else
		printf("FAIL %s: no pixel read\n", what);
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
		const unsigned background = 0x202020, blue = 0x0000FF;
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 100)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@TITLE];
		[window setBackgroundColor:[NSColor colorWithSRGBRed:32 / 255.0 green:32 / 255.0 blue:32 / 255.0 alpha:1]];
		NSButton *plain = makeButton(NSMakeRect(20, 24, 52, 52));
		[[window contentView] addSubview:plain];
		NSView *layered = [[[NSView alloc] initWithFrame:NSMakeRect(150, 0, 150, 100)] autorelease];
		[layered setWantsLayer:YES];
		[[window contentView] addSubview:layered];
		NSButton *inLayer = makeButton(NSMakeRect(20, 24, 52, 52));
		[layered addSubview:inLayer];
		[window orderFront:nil];
		[window display];
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];

		// Frame corners in window points, top-left origin: the buttons span y 24..76 and x 20..72 and 170..222.
		const char *labels[] = {"plain-corner", "plain-disc", "layer-corner", "layer-disc"};
		const int xs[] = {23, 46, 173, 196}, ys[] = {27, 50, 27, 50};
		unsigned values[4];
		BOOL seen[4] = {NO, NO, NO, NO};

		readPixels(grab, labels, xs, ys, values, seen, 4);
		expectPixel("idle: a corner of the unbordered button shows the window", seen[0], values[0], background);
		expectPixel("idle: the disc of the unbordered button is blue", seen[1], values[1], blue);
		expectPixel("idle: a corner of the layer-backed unbordered button shows the window", seen[2], values[2], background);
		expectPixel("idle: the disc of the layer-backed unbordered button is blue", seen[3], values[3], blue);

		[plain highlight:YES];
		[inLayer highlight:YES];
		[plain setNeedsDisplay:YES];
		[inLayer setNeedsDisplay:YES];
		[window display];
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
		if (![[plain cell] isHighlighted] || ![[inLayer cell] isHighlighted]) {
			printf("FAIL the cells are not highlighted\n");
			failures++;
		}
		memset(seen, 0, sizeof seen);
		readPixels(grab, labels, xs, ys, values, seen, 4);
		expectPixel("pressed: a corner of the unbordered button still shows the window", seen[0], values[0], background);
		expectPixel("pressed: the disc of the unbordered button is blue", seen[1], values[1], blue);
		expectPixel("pressed: a corner of the layer-backed unbordered button still shows the window", seen[2], values[2], background);
		expectPixel("pressed: the disc of the layer-backed unbordered button is blue", seen[3], values[3], blue);
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
