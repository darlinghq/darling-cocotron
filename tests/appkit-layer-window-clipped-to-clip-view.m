/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A layer-backed view in a clip view shows only inside the clip view. The root layer of a view has a native
 * window of its own, which was cropped to the platform window but not to the clip views above the view, so a
 * layer-backed document wider than its clip view drew over what lies beside the clip view. GoPro Player's
 * timeline scrubber keeps a layer-backed document view in a clip view of a few hundred points.
 *
 * A borderless window of 300 x 100 points is yellow. A clip view of 100 points sits in the middle of it,
 * over a layer-backed document view of 300 points (a layer with red, green and blue thirds) that starts at
 * the clip view's left edge. Inside the clip view the point 50 into the document shows red; beside the clip view the
 * window shows yellow, not the green and blue thirds of the document. After the clip view is made 50 points
 * narrower, the point 25 beside its new right edge shows yellow too.
 * Not measured on macOS: the expected pixels follow from a clip view clipping its subviews.
 *
 * Needs a display (X11 or Wayland) and PIXEL_GRAB, a command taking the window title and
 * "label x y" triples (window points, top-left origin) and printing "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TITLE "layer-window-clipped-to-clip-view"

static int failures;

@interface YellowView : NSView
@end
@implementation YellowView
- (void)drawRect:(NSRect)rect
{
	[[NSColor yellowColor] setFill];
	NSRectFill([self bounds]);
}
@end

// A view of 300 x 100 points with a layer that has a red, a green and a blue sublayer of 100 points each:
// the layer paints all of its extent, whatever part of it the view's visible rect covers.
static NSView *thirdsView(void)
{
	NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)] autorelease];
	[view setWantsLayer:YES];
	CGFloat colors[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}};
	for (int i = 0; i < 3; i++) {
		CALayer *third = [CALayer layer];
		[third setFrame:CGRectMake(i * 100, 0, 100, 100)];
		CGColorRef color = CGColorCreateGenericRGB(colors[i][0], colors[i][1], colors[i][2], 1);
		[third setBackgroundColor:color];
		CGColorRelease(color);
		[[view layer] addSublayer:third];
	}
	return view;
}

static unsigned pixelAt(const char *grab, int x)
{
	char command[1024];
	snprintf(command, sizeof command, "%s %s probe %d 50", grab, TITLE, x);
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

static void expectPixel(const char *grab, int x, unsigned expected, const char *what)
{
	unsigned value = pixelAt(grab, x);
	BOOL match = value != 0xFFFFFFFF;
	for (int shift = 0; match && shift < 24; shift += 8)
		if (abs((int) ((value >> shift) & 0xFF) - (int) ((expected >> shift) & 0xFF)) > 8)
			match = NO;
	printf("%s %s: %06X (expected %06X)\n", match ? "PASS" : "FAIL", what, value, expected);
	if (!match)
		failures++;
}

static void settle(NSWindow *window)
{
	[window display];
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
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
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 100)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@TITLE];
		[window setContentView:[[[YellowView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)] autorelease]];
		NSClipView *clip = [[[NSClipView alloc] initWithFrame:NSMakeRect(100, 0, 100, 100)] autorelease];
		NSView *document = thirdsView();
		[clip setDocumentView:document];
		[[window contentView] addSubview:clip];
		[window orderFront:nil];
		settle(window);
		expectPixel(grab, 150, 0xFF0000, "inside the clip view the document shows");
		expectPixel(grab, 250, 0xFFFF00, "right of the clip view the window shows, not the document");
		expectPixel(grab, 50, 0xFFFF00, "left of the clip view the window shows");
		[clip setFrameSize:NSMakeSize(50, 100)];
		settle(window);
		expectPixel(grab, 125, 0xFF0000, "inside the narrower clip view the document shows");
		expectPixel(grab, 175, 0xFFFF00, "right of the narrower clip view the window shows, not the document");
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
