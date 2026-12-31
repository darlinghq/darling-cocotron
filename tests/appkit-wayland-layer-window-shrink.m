/*
 * Copyright (C) 2026 Darling Developers
 *
 * Licensed under the MIT license, the same as the rest of this project.
 *
 * A window with a layer-backed content view is resized, and drawing the view takes a while. Until the new picture is
 * there, the one before has to stay on the screen, cropped to the window's new size. With Wayland, layers are shown on a
 * surface of their own, and that was taken away when the window became smaller: the window was empty until it was drawn.
 *
 * The view is filled with one color, another one for each size. The pixels are read in -drawRect:, when nothing new is
 * drawn yet, and again when it is. The same is done with an OpenGL view that its program draws some time after the window
 * has its new size: until then the part of the picture that is left shows, and nothing beyond the window.
 * Not measured on macOS: there a window and its layers change on the screen together.
 *
 * Needs a display and PIXEL_GRAB, a command that takes the window title and "label x y" triples (window points, top-left
 * origin) and prints "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <OpenGL/gl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define TITLE "layer-window-shrink"

static int failures;
static const char *grab;

static unsigned pixelAt(int x, int y)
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

static BOOL sameColor(unsigned a, unsigned b)
{
	for (int shift = 0; shift < 24; shift += 8)
		if (abs((int) ((a >> shift) & 0xFF) - (int) ((b >> shift) & 0xFF)) > 8)
			return NO;
	return a != 0xFFFFFFFF && b != 0xFFFFFFFF;
}

static void expectPixel(const char *when, int x, int y, unsigned expected, BOOL shown)
{
	unsigned value = pixelAt(x, y);
	BOOL ok = value != 0xFFFFFFFF && sameColor(value, expected) == shown;
	printf("%s %s: at %d,%d %06X (expected %s%06X)\n", ok ? "PASS" : "FAIL", when, x, y, value, shown ? "" : "not ",
	       expected);
	if (!ok)
		failures++;
}

@interface SlowView : NSView
{
@public
	unsigned color, before;
	const char *step; // the pixels are read in the next drawing
	NSSize old;
}
@end
@implementation SlowView
- (void)drawRect:(NSRect)rect
{
	if (step != NULL) {
		const char *when = step;
		step = NULL;
		usleep(400000);
		NSSize size = [self bounds].size;
		int width = MIN(size.width, old.width), height = MIN(size.height, old.height);
		char text[128];
		snprintf(text, sizeof text, "%s, while it is drawn", when);
		expectPixel(text, 25, 5, before, YES);
		expectPixel(text, width - 5, height - 5, before, YES);
	}
	[[NSColor colorWithDeviceRed:((color >> 16) & 0xFF) / 255. green:((color >> 8) & 0xFF) / 255.
	                        blue:(color & 0xFF) / 255. alpha:1] setFill];
	NSRectFill([self bounds]);
}
@end

@interface StripView : NSView
@end
@implementation StripView
- (void)drawRect:(NSRect)rect
{
	[[NSColor yellowColor] setFill];
	NSRectFill([self bounds]);
}
@end

// Draws only when it is told to.
@interface GLView : NSOpenGLView
@end
@implementation GLView
- (void)drawRect:(NSRect)rect
{
}
- (void)paint:(unsigned)color
{
	[[self openGLContext] makeCurrentContext];
	glClearColor(((color >> 16) & 0xFF) / 255., ((color >> 8) & 0xFF) / 255., (color & 0xFF) / 255., 1);
	glClear(GL_COLOR_BUFFER_BIT);
	[[self openGLContext] flushBuffer];
}
@end

static void run(double seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void expectOutside(const char *step, NSSize old, int width, int height, unsigned color)
{
	if (height < old.height)
		expectPixel(step, 25, height + 5, color, NO);
	if (width < old.width)
		expectPixel(step, width + 5, 5, color, NO);
}

static void resize(NSWindow *window, SlowView *view, const char *step, int width, int height, unsigned color)
{
	NSRect frame = [window frame];
	view->old = [view bounds].size;
	view->before = view->color;
	view->color = color;
	view->step = step;
	[view setNeedsDisplay:YES];
	[window setFrame:NSMakeRect(NSMinX(frame), NSMaxY(frame) - height, width, height) display:YES];
	run(1);
	if (view->step != NULL) {
		printf("FAIL %s: not drawn\n", step);
		failures++;
	}
	expectPixel(step, 25, 5, color, YES);
	expectPixel(step, width - 5, height - 5, color, YES);
	expectOutside(step, view->old, width, height, view->before);
}

static void resizeGL(NSWindow *window, GLView *view, const char *step, int width, int height, unsigned before,
                     unsigned color)
{
	NSRect frame = [window frame];
	char text[128];
	snprintf(text, sizeof text, "OpenGL, %s, not drawn yet", step);
	[window setFrame:NSMakeRect(NSMinX(frame), NSMaxY(frame) - height, width, height) display:YES];
	run(0.5);
	expectPixel(text, 5, 5, 0xFFFF00, YES);
	expectPixel(text, 25, 5, before, YES);
	expectPixel(text, MIN(width, NSWidth(frame)) - 5, MIN(height, NSHeight(frame)) - 5, before, YES);
	expectOutside(text, frame.size, width, height, before);
	snprintf(text, sizeof text, "OpenGL, %s", step);
	// The first one can still have the old size. A picture is only cropped after some of one size.
	for (int i = 0; i < 6; i++) {
		[view paint:color];
		run(0.1);
	}
	expectPixel(text, 25, 5, color, YES);
	expectPixel(text, width - 5, height - 5, color, YES);
	expectOutside(text, frame.size, width, height, color);
}

int main(void)
{
	@autoreleasepool {
		setvbuf(stdout, NULL, _IONBF, 0);
		[NSApplication sharedApplication];
		grab = getenv("PIXEL_GRAB");
		if (grab == NULL) {
			printf("SKIP PIXEL_GRAB is not set\n");
			return 0;
		}
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@TITLE];
		SlowView *view = [[[SlowView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
		view->color = 0x0000FF;
		[view setWantsLayer:YES];
		[window setContentView:view];
		[window orderFront:nil];
		run(1);
		expectPixel("first picture", 25, 5, 0x0000FF, YES);

		resize(window, view, "lower", 300, 100, 0x00FF00);
		resize(window, view, "higher", 300, 160, 0xFF0000);
		resize(window, view, "higher again", 300, 220, 0x0000FF);
		resize(window, view, "a bit lower", 300, 200, 0x00FF00);
		resize(window, view, "narrower", 200, 200, 0xFF0000);
		resize(window, view, "narrower and lower", 100, 80, 0x0000FF);
		resize(window, view, "wider and lower", 250, 60, 0x00FF00);

		// The strip on the left is drawn by the window itself, which shows its new size at once.
		StripView *strip = [[[StripView alloc] initWithFrame:[view frame]] autorelease];
		GLView *gl = [[[GLView alloc] initWithFrame:NSMakeRect(20, 0, NSWidth([view frame]) - 20, NSHeight([view frame]))
		                                pixelFormat:[NSOpenGLView defaultPixelFormat]] autorelease];
		[gl setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
		[strip addSubview:gl];
		[window setContentView:strip];
		[window display];
		run(0.3);
		[gl paint:0x0000FF];
		run(0.3);
		expectPixel("OpenGL, first picture", 25, 5, 0x0000FF, YES);
		resizeGL(window, gl, "higher", 250, 200, 0x0000FF, 0x00FF00);
		resizeGL(window, gl, "lower", 250, 100, 0x00FF00, 0xFF0000);
		resizeGL(window, gl, "narrower", 150, 100, 0xFF0000, 0x0000FF);
		resizeGL(window, gl, "lower again", 150, 50, 0x0000FF, 0x00FF00);

		[window orderOut:nil];
		run(0.5);
		// The window is not found any more, or another color is there.
		unsigned value = pixelAt(25, 5);
		printf("%s hidden: %06X\n", sameColor(value, 0x00FF00) ? "FAIL" : "PASS", value);
		failures += sameColor(value, 0x00FF00);
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
