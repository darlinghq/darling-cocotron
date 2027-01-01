/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A layer-backed view that reaches past the window's content view does not cover the main menu strip. The root
 * layer of a view has a native window of its own, which stacks above everything the window frame draws, and it was
 * cropped to the platform window and the clip views above the view but not to the content area, so a view the layout
 * made taller than the content (a view kept at a 4:3 aspect in a window that is wider, which a tiling compositor
 * produces) hid the strip, and the title bar area, behind its pixels.
 *
 * A titled window with a main menu shows the strip above its content view. A layer-backed red view is 60 points
 * taller than the content view at the top and at the bottom. The point in the middle of the strip, right of the menu
 * items, does not show red, and the point 100 points into the content shows red. Not measured on macOS: there the
 * menu is not in the window, and the content view's frame bounds what its descendants show.
 *
 * Needs a display (X11 or Wayland) and PIXEL_GRAB, a command taking the window title and
 * "label x y" triples (window points, top-left origin) and printing "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). Prints SKIP without them, or when the window shows no strip. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TITLE "layer-window-clipped-to-content-view"

static int failures;

static unsigned pixelAt(const char *grab, int x, int y)
{
	char command[1024];
	snprintf(command, sizeof command, "%s %s probe %d %d", grab, TITLE, x, y);
	FILE *pipe = popen(command, "r");
	unsigned value = 0xFFFFFFFF;
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[32];
		unsigned v;
		if (sscanf(line, "pixel %31s %x", label, &v) == 2 && strcmp(label, "probe") == 0)
			value = v;
	}
	if (pipe != NULL)
		pclose(pipe);
	return value;
}

static BOOL isRed(unsigned value)
{
	return ((value >> 16) & 0xFF) > 0xE0 && ((value >> 8) & 0xFF) < 0x20 && (value & 0xFF) < 0x20;
}

static void expectRed(const char *grab, int x, int y, BOOL red, const char *what)
{
	unsigned value = pixelAt(grab, x, y);
	BOOL ok = value != 0xFFFFFFFF && isRed(value) == red;
	printf("%s %s: %06X (%s)\n", ok ? "PASS" : "FAIL", what, value, red ? "expected red" : "expected not red");
	if (!ok)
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
		NSMenu *menubar = [[NSMenu alloc] init];
		NSMenuItem *fileItem = [[NSMenuItem alloc] initWithTitle:@"File" action:NULL keyEquivalent:@""];
		[fileItem setSubmenu:[[NSMenu alloc] initWithTitle:@"File"]];
		[menubar addItem:fileItem];
		[NSApp setMainMenu:menubar];

		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
		                                               styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@TITLE];
		NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
		[window setContentView:content];
		[window makeKeyAndOrderFront:nil];
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];

		// The window system may have given the window another size: everything follows from the content size.
		NSSize size = [content bounds].size;
		int strip = (int) lround([window frame].size.height - size.height);
		if (strip < 1) {
			printf("SKIP the window shows no main menu strip\n");
			return 0;
		}
		NSView *tall = [[NSView alloc] initWithFrame:NSInsetRect([content bounds], 0, -60)];
		[tall setWantsLayer:YES];
		CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
		[[tall layer] setBackgroundColor:red];
		CGColorRelease(red);
		[content addSubview:tall];
		[window display];
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];

		int x = (int) size.width - 20;
		printf("content %gx%g, strip %d points\n", size.width, size.height, strip);
		expectRed(grab, x, strip + 100, YES, "inside the content the view shows");
		expectRed(grab, x, strip / 2, NO, "in the menu strip the window shows, not the view");
		[window orderOut:nil];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
