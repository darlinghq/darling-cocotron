/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A layer-backed subtree is drawn where its views are in the window. The root layer of a tree (the one whose
 * superview has no layer) is hosted in a native window of its own, placed at the view's frame in window
 * coordinates, and the layers below it are placed at their views' frames. Adding up the positions of a layer and of
 * the layers above it, and the frame of the native window at the top, therefore gives the position of the view in the
 * window. This has to hold after a plain ancestor of a root layer view moves to another superview: the native
 * window of the root layer is made when the view gets its window, from the ancestors' transforms to the window,
 * which the move has changed.
 *
 * The cases: such an ancestor moved, and as controls a root layer container moved to another superview, its
 * frame origin changed, and a root layer container moved under a layer-backed view. All views are unflipped,
 * so the corner is the bottom left one in both the views and the layers. The expected values follow from the frames.
 *
 * The squares of the views that draw are also read from the screen. The pixel checks need PIXEL_GRAB (they print
 * SKIP without it, or when it gives no answer): a command taking the window title and "label x y" triples
 * (window points, top-left origin) and printing "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). The native window of a root layer is read from the context of the layer (a
 * private method and its frame variable, as in tests/appkit-clipview-scroll-moves-layer-backed-document.m).
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures, layersChecked, squaresChecked, pixelAnswers;

@interface CALayer (ContextAccess)
- (id)_context;
@end

@interface MarkerView : NSView {
	unsigned rgb;
}
- (id)initWithFrame:(NSRect)frame rgb:(unsigned)value;
- (unsigned)rgb;
@end
@implementation MarkerView
- (id)initWithFrame:(NSRect)frame rgb:(unsigned)value
{
	if ((self = [super initWithFrame:frame]))
		rgb = value;
	return self;
}
- (unsigned)rgb { return rgb; }
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)rect
{
	[[NSColor colorWithSRGBRed:((rgb >> 16) & 0xFF) / 255.0
	                     green:((rgb >> 8) & 0xFF) / 255.0
	                      blue:(rgb & 0xFF) / 255.0
	                     alpha:1] setFill];
	NSRectFill([self bounds]);
}
@end

// The frame CALayerContext last gave the native window of a root layer, in window points.
static BOOL contextFrame(CALayer *root, CGRect *frame)
{
	id context = [root _context];
	Ivar ivar = context != nil ? class_getInstanceVariable([context class], "_frame") : NULL;
	if (ivar == NULL)
		return NO;
	*frame = *(CGRect *) ((char *) context + ivar_getOffset(ivar));
	return YES;
}

// Where the bottom left corner of the layer is in the window: its place in each superlayer's bounds, then the
// frame of the native window of the root layer.
static BOOL layerOriginInWindow(CALayer *layer, CGPoint *origin)
{
	CGFloat x = 0, y = 0;
	for (CALayer *current = layer; current != nil; current = [current superlayer]) {
		CGPoint position = [current position], anchor = [current anchorPoint];
		CGRect bounds = [current bounds];
		CALayer *above = [current superlayer];
		x += position.x - anchor.x * bounds.size.width;
		y += position.y - anchor.y * bounds.size.height;
		if (above != nil) {
			x -= [above bounds].origin.x;
			y -= [above bounds].origin.y;
		} else {
			CGRect frame;
			if (!contextFrame(current, &frame))
				return NO;
			x += frame.origin.x;
			y += frame.origin.y;
		}
	}
	*origin = CGPointMake(x, y);
	return YES;
}

static void fail(const char *what, const char *detail)
{
	printf("FAIL %s: %s\n", what, detail);
	failures++;
}

static void checkLayers(NSView *view, const char *what)
{
	CGPoint actual;
	NSPoint expected = [view convertPoint:[view bounds].origin toView:nil];
	if ([view layer] == nil || !layerOriginInWindow([view layer], &actual)) {
		fail(what, "a view has no layer or its root layer has no native window");
	} else {
		layersChecked++;
		if (fabs(actual.x - expected.x) > 0.01 || fabs(actual.y - expected.y) > 0.01) {
			char detail[128];
			snprintf(detail, sizeof detail, "layer at (%g, %g) in the window, view at (%g, %g)", actual.x, actual.y,
			         expected.x, expected.y);
			fail(what, detail);
		}
	}
	for (NSView *child in [view subviews])
		checkLayers(child, what);
}

static void collectMarkers(NSView *view, NSMutableArray *markers)
{
	if ([view isKindOfClass:[MarkerView class]])
		[markers addObject:view];
	for (NSView *child in [view subviews])
		collectMarkers(child, markers);
}

// Reads the screen at a corner of every MarkerView below the view and compares it with the colour the view draws.
static void checkPixels(NSWindow *window, NSView *root, const char *what)
{
	const char *grab = getenv("PIXEL_GRAB");
	NSMutableArray *markers = [NSMutableArray array];
	collectMarkers(root, markers);
	if (grab == NULL || [markers count] == 0)
		return;
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.5]];
	NSMutableString *command = [NSMutableString stringWithFormat:@"%s '%@'", grab, [window title]];
	CGFloat height = [[window contentView] bounds].size.height;
	for (NSUInteger i = 0; i < [markers count]; i++) {
		NSView *view = [markers objectAtIndex:i];
		NSRect bounds = [view bounds];
		NSPoint point = [view convertPoint:NSMakePoint(bounds.origin.x + 1.5,
		                                               bounds.origin.y + fmin(1.5, bounds.size.height / 2))
		                            toView:nil];
		[command appendFormat:@" m%lu %d %d", (unsigned long) i, (int) floor(point.x), (int) floor(height - point.y)];
	}
	unsigned seen[64];
	BOOL got[64] = {NO};
	int answers = 0;
	FILE *pipe = popen([command UTF8String], "r");
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		unsigned index, value;
		if (sscanf(line, "pixel m%u %x", &index, &value) == 2 && index < 64) {
			seen[index] = value;
			got[index] = YES;
			answers++;
		}
	}
	if (pipe != NULL)
		pclose(pipe);
	pixelAnswers += answers;
	for (NSUInteger i = 0; i < [markers count] && i < 64 && answers > 0; i++) {
		unsigned expected = [(MarkerView *) [markers objectAtIndex:i] rgb];
		BOOL match = got[i];
		for (int shift = 0; match && shift < 24; shift += 8)
			if (abs((int) ((seen[i] >> shift) & 0xFF) - (int) ((expected >> shift) & 0xFF)) > 12)
				match = NO;
		squaresChecked++;
		if (!match) {
			NSRect frame = [[markers objectAtIndex:i] frame];
			char detail[160];
			snprintf(detail, sizeof detail, "square %lu (frame %g,%g %gx%g) shows %06X, expected %06X", (unsigned long) i,
			         frame.origin.x, frame.origin.y, frame.size.width, frame.size.height, got[i] ? seen[i] : 0xFFFFFFu,
			         expected);
			fail(what, detail);
		}
	}
}

static NSView *plainView(NSRect frame, BOOL wantsLayer)
{
	NSView *view = [[[NSView alloc] initWithFrame:frame] autorelease];
	[view setWantsLayer:wantsLayer];
	return view;
}

static NSView *marker(NSRect frame, unsigned rgb)
{
	return [[[MarkerView alloc] initWithFrame:frame rgb:rgb] autorelease];
}

// A bar with a child of its own and a square further right, offset from the container's corner.
static void addChildren(NSView *container)
{
	NSView *bar = marker(NSMakeRect(8, 4, 100, 20), 0xFF0000);
	[bar addSubview:marker(NSMakeRect(3, 2, 10, 9), 0x0000FF)];
	[container addSubview:bar];
	[container addSubview:marker(NSMakeRect(300, 40, 60, 60), 0x00AA00)];
}

static int windowCount;

static NSWindow *makeWindow(void)
{
	NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 1000, 700)
	                                               styleMask:NSWindowStyleMaskBorderless
	                                                 backing:NSBackingStoreBuffered
	                                                   defer:NO];
	[window setTitle:[NSString stringWithFormat:@"layer-backed-subtree-origin-%d", ++windowCount]];
	[window setBackgroundColor:[NSColor whiteColor]];
	return window;
}

static void show(NSWindow *window)
{
	[window orderFront:nil];
	[window display];
}

static void verifyTree(NSWindow *window, NSView *root, const char *what)
{
	[window display];
	checkLayers(root, what);
	checkPixels(window, root, what);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];

		// A plain ancestor of a root layer container moves to another superview, the container's frame as it was.
		NSWindow *window = makeWindow();
		NSView *ancestor = plainView(NSMakeRect(0, 0, 900, 600), NO);
		NSView *destination = plainView(NSMakeRect(200, 100, 700, 500), NO);
		NSView *container = plainView(NSMakeRect(374, 50, 500, 300), YES);
		addChildren(container);
		[ancestor addSubview:container];
		[[window contentView] addSubview:ancestor];
		[[window contentView] addSubview:destination];
		show(window);
		verifyTree(window, container, "before the ancestor moves");
		[destination addSubview:ancestor];
		verifyTree(window, container, "plain ancestor moved to another superview");
		[window orderOut:nil];
		[window release];

		// A root layer container moves to a superview at another place.
		window = makeWindow();
		NSView *home = plainView(NSMakeRect(0, 0, 600, 600), NO);
		NSView *away = plainView(NSMakeRect(300, 40, 600, 600), NO);
		container = plainView(NSMakeRect(20, 10, 500, 300), YES);
		addChildren(container);
		[home addSubview:container];
		[[window contentView] addSubview:home];
		[[window contentView] addSubview:away];
		show(window);
		[away addSubview:container];
		verifyTree(window, container, "container moved to a superview at another place");
		[window orderOut:nil];
		[window release];

		// The frame origin of a root layer container changes after its subviews were attached.
		window = makeWindow();
		container = plainView(NSMakeRect(0, 0, 500, 300), YES);
		addChildren(container);
		[[window contentView] addSubview:container];
		show(window);
		[container setFrameOrigin:NSMakePoint(374, 50)];
		verifyTree(window, container, "root layer container moved with setFrameOrigin:");
		[window orderOut:nil];
		[window release];

		// A root layer container moves under a layer-backed view, which makes its layer a sublayer.
		window = makeWindow();
		NSView *wrapper = plainView(NSMakeRect(100, 20, 800, 600), YES);
		container = plainView(NSMakeRect(274, 30, 500, 300), YES);
		addChildren(container);
		[[window contentView] addSubview:wrapper];
		[[window contentView] addSubview:container];
		show(window);
		[wrapper addSubview:container];
		verifyTree(window, wrapper, "root layer container moved under a layer-backed view");
		[window orderOut:nil];
		[window release];
	}
	if (getenv("PIXEL_GRAB") == NULL)
		printf("SKIP pixel checks: PIXEL_GRAB is not set\n");
	else if (pixelAnswers == 0)
		printf("SKIP pixel checks: PIXEL_GRAB gave no answer\n");
	if (layersChecked == 0)
		fail("layers", "none was checked");
	printf("checked %d layers and %d squares on the screen\n", layersChecked, squaresChecked);
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
