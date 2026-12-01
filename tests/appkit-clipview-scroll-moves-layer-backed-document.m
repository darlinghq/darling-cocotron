/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Scrolling a clip view moves a layer-backed document view on the screen. The root layer of a view has a
 * native window placed in window coordinates, which has to follow when the bounds origin of a view above it
 * changes (a scroll), not only when a frame changes; with the window left where it was, the view scrolled
 * but its picture did not. A timeline scrubber scrolls a layer-backed document view in a clip
 * view while a video plays, and the timeline stood still.
 *
 * A borderless window holds a clip view of 100 x 100 points, without a layer, over a layer-backed document
 * view of 300 points that draws red, green and blue thirds. The point in the middle of the clip view shows
 * red, and green after the clip view scrolled by 100 points.
 * Not measured on macOS: the expected pixels follow from the scroll offset.
 *
 * The same is checked without reading pixels, on the frame (in window points) of the native window of the
 * root layer, which is what the scroll has to move: for a layer-backed document view, and for a layer-backed
 * view below a document view without a layer. These checks need a display (X11 or Wayland) only.
 *
 * The pixel checks need PIXEL_GRAB too (they are skipped, with a SKIP line, without it): a command taking
 * the window title and "label x y" triples (window points, top-left origin) and printing "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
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

// The frame CALayerContext last gave the native window of a root layer; NSZeroRect without a context.
static NSRect contextFrame(NSView *view)
{
	id context = [[view layer] performSelector:NSSelectorFromString(@"_context")];
	Ivar ivar = context != nil ? class_getInstanceVariable([context class], "_frame") : NULL;
	if (ivar == NULL)
		return NSZeroRect;
	return NSRectFromCGRect(*(CGRect *) ((char *) context + ivar_getOffset(ivar)));
}

static void checkFrameX(NSView *view, CGFloat expected, const char *what)
{
	NSRect frame = contextFrame(view);
	BOOL match = frame.origin.x == expected && frame.size.width > 0;
	printf("%s %s: x %g width %g (expected x %g)\n", match ? "PASS" : "FAIL", what, frame.origin.x, frame.size.width,
	       expected);
	if (!match)
		failures++;
}

static NSWindow *clipWindow(const char *title, NSClipView *clip)
{
	NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 100, 100)
	                                               styleMask:NSWindowStyleMaskBorderless
	                                                 backing:NSBackingStoreBuffered
	                                                   defer:NO];
	[window setTitle:[NSString stringWithUTF8String:title]];
	[[window contentView] addSubview:clip];
	[window orderFront:nil];
	[window display];
	return window;
}

static void checkStructure(void)
{
	NSClipView *clip = [[[NSClipView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
	NSView *document = [[[ThirdsView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)] autorelease];
	[document setWantsLayer:YES];
	[clip setDocumentView:document];
	NSWindow *window = clipWindow(TITLE "-frames", clip);
	checkFrameX(document, 0, "the native window of a layer-backed document starts at the clip view's left edge");
	[clip scrollToPoint:NSMakePoint(100, 0)];
	checkFrameX(document, -100, "the native window of a layer-backed document moves with a scroll by 100 points");
	[window orderOut:nil];
	[window release];

	// The root layer is not the child of the clip view but one level further down.
	clip = [[[NSClipView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
	NSView *plain = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)] autorelease];
	NSView *inner = [[[ThirdsView alloc] initWithFrame:NSMakeRect(50, 0, 100, 100)] autorelease];
	[inner setWantsLayer:YES];
	[plain addSubview:inner];
	[clip setDocumentView:plain];
	window = clipWindow(TITLE "-nested-frames", clip);
	checkFrameX(inner, 50, "the native window of a layer-backed view below a plain document view is at its offset");
	[clip scrollToPoint:NSMakePoint(100, 0)];
	checkFrameX(inner, -50, "the native window of a layer-backed view below a plain document view moves with a scroll");
	[window orderOut:nil];
	[window release];
}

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
		checkStructure();
		const char *grab = getenv("PIXEL_GRAB");
		if (grab == NULL) {
			printf("SKIP pixel checks: PIXEL_GRAB is not set\n");
			printf("%s\n", failures ? "FAIL" : "PASS");
			return failures ? 1 : 0;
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
