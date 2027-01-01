/*
 * Copyright (C) 2026 Lubos Dolezel
 * Copyright (C) 2026 Marco Rolappe
 *
 * Who owns -[CALayer contents] of a layer an NSView has: AppKit, which makes the bitmap the view drew the contents of
 * the layer it made itself (the default backing layer), or the client, for every other layer. The layer of a
 * layer-hosting view (-setLayer:, with -setWantsLayer: before or after), a layer made by an overridden
 * -makeBackingLayer, and the layer of a view whose -wantsUpdateLayer is YES (-updateLayer sets its contents) keep the
 * contents the client gave them when the view is displayed again.
 *
 * Each case puts a view in an on-screen window, gives its layer a red image as contents (or lets -updateLayer do), and
 * redisplays the view, whose -drawRect: draws green:
 *   backing layer         the contents are no longer the client's image (AppKit replaced them with the view's drawing)
 *   hosted layer, both orders of -setLayer: and -setWantsLayer:, a custom backing layer, wantsUpdateLayer:
 *                         the contents are still red
 * Behaviour observed on macOS 10.14.4 and 26.7.3 (the same on both); needs a display. No ARC.
 *
 * A view without a -drawRect: of its own draws nothing, so on its default backing layer too the contents are the
 * client's: set before or after the window is shown, they survive a redisplay of the view, a resize, -[NSWindow
 * display], a dirty superview, -lockFocus drawing and a subview whose text reaches past it. What -lockFocus drawing
 * without client contents left behind does not survive a redisplay. Behaviour observed on macOS 15.8.3.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static CGImageRef makeImage(CGFloat r, CGFloat g, CGFloat b)
{
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, 40, 20, 8, 0, space, kCGImageAlphaPremultipliedLast);
	CGContextSetRGBFillColor(context, r, g, b, 1);
	CGContextFillRect(context, CGRectMake(0, 0, 40, 20));
	CGImageRef image = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	CGColorSpaceRelease(space);
	return image;
}

// The pixel at the center of the layer's contents as 0xRRGGBBAA, or 0 when the contents are not an image
static unsigned centerPixel(CALayer *layer)
{
	CGImageRef image = (CGImageRef) [layer contents];
	if (image == NULL || CFGetTypeID(image) != CGImageGetTypeID())
		return 0;
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	unsigned char rgba[4] = { 0, 0, 0, 0 };
	CGContextRef context = CGBitmapContextCreate(rgba, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
	CGContextDrawImage(context, CGRectMake(-(CGFloat) CGImageGetWidth(image) / 2, -(CGFloat) CGImageGetHeight(image) / 2,
	                                       CGImageGetWidth(image), CGImageGetHeight(image)), image);
	CGContextRelease(context);
	CGColorSpaceRelease(space);
	return (rgba[0] << 24) | (rgba[1] << 16) | (rgba[2] << 8) | rgba[3];
}

static void expect(const char *name, BOOL ok, unsigned pixel)
{
	printf("%s %s (center %08X)\n", ok ? "PASS" : "FAIL", name, pixel);
	if (!ok)
		failures++;
}

static CGImageRef red;

@interface OwnershipView : NSView
{
@public
	int drawRectCalls, updateLayerCalls;
	BOOL updates, customBacking;
}
@end

@implementation OwnershipView
- (void) drawRect: (NSRect) rect
{
	drawRectCalls++;
	[[NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1] set];
	NSRectFill([self bounds]);
}
- (BOOL) wantsUpdateLayer
{
	return updates;
}
- (void) updateLayer
{
	updateLayerCalls++;
	[[self layer] setContents: (id) red];
}
- (CALayer *) makeBackingLayer
{
	return customBacking ? [CALayer layer] : [super makeBackingLayer];
}
@end

static NSWindow *window;
static NSView *root;

static void begin(void)
{
	window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
	                                     styleMask: NSWindowStyleMaskTitled
	                                       backing: NSBackingStoreBuffered
	                                         defer: NO];
	root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
	[root setWantsLayer: YES];
	[window setContentView: root];
	[window makeKeyAndOrderFront: nil];
	spin(0.5);
}

static void finish(void)
{
	[window orderOut: nil];
	[window close];
	window = nil;
	root = nil;
	spin(0.2);
}

static void redisplay(OwnershipView *view)
{
	[view setNeedsDisplay: YES];
	[window displayIfNeeded];
	spin(0.5);
}

static void lockFocusAndDraw(NSView *view)
{
	[view lockFocus];
	[[NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1] set];
	NSRectFill([view bounds]);
	[view unlockFocus];
	[window flushWindow];
	spin(0.3);
}

// A plain NSView, which has no -drawRect: of its own, on its default backing layer
static NSView *addPlainView(void)
{
	NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
	[view setWantsLayer: YES];
	[root addSubview: view];
	spin(0.3);
	return view;
}

static void expectKept(const char *name, NSView *view)
{
	spin(0.5);
	expect(name, [[view layer] contents] == (id) red, centerPixel([view layer]));
}

static void plainViewCases(void)
{
	NSView *view;

	window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
	                                     styleMask: NSWindowStyleMaskTitled
	                                       backing: NSBackingStoreBuffered
	                                         defer: NO];
	root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
	[root setWantsLayer: YES];
	[window setContentView: root];
	view = [[NSView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
	[view setWantsLayer: YES];
	[root addSubview: view];
	[[view layer] setContents: (id) red];
	[window makeKeyAndOrderFront: nil];
	[window display];
	expectKept("plain view: contents set before the window is shown are kept", view);
	finish();

	begin();
	view = addPlainView();
	[[view layer] setContents: (id) red];
	[view setNeedsDisplay: YES];
	[window displayIfNeeded];
	expectKept("plain view: -setNeedsDisplay: keeps the client's contents", view);
	finish();

	begin();
	view = addPlainView();
	[[view layer] setContents: (id) red];
	[view setFrameSize: NSMakeSize(90, 40)];
	[window displayIfNeeded];
	expectKept("plain view: a resize keeps the client's contents", view);
	finish();

	begin();
	view = addPlainView();
	[[view layer] setContents: (id) red];
	[window display];
	expectKept("plain view: -[NSWindow display] keeps the client's contents", view);
	finish();

	begin();
	view = addPlainView();
	[[view layer] setContents: (id) red];
	[root setNeedsDisplay: YES];
	[window displayIfNeeded];
	expectKept("plain view: a dirty superview keeps the client's contents", view);
	finish();

	begin();
	view = addPlainView();
	[[view layer] setContents: (id) red];
	lockFocusAndDraw(view);
	expectKept("plain view: -lockFocus drawing keeps the client's contents", view);
	finish();

	begin();
	view = addPlainView();
	NSTextField *label = [NSTextField labelWithString: @"ffff"];
	[label setFont: [NSFont fontWithName: @"Times-Italic" size: 30] ?: [NSFont systemFontOfSize: 30]];
	[label setFrame: NSMakeRect(10, 0, 30, 35)];
	[view addSubview: label];
	spin(0.3);
	[[view layer] setContents: (id) red];
	[view setNeedsDisplay: YES];
	[label setNeedsDisplay: YES];
	[window displayIfNeeded];
	expectKept("plain view: an overhanging subview keeps the client's contents", view);
	finish();

	begin();
	view = addPlainView();
	lockFocusAndDraw(view);
	[view setNeedsDisplay: YES];
	[window displayIfNeeded];
	spin(0.5);
	expect("plain view: -lockFocus drawing is gone after a redisplay", centerPixel([view layer]) != 0x00FF00FF,
	       centerPixel([view layer]));
	finish();
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		red = makeImage(1, 0, 0);
		OwnershipView *view;

		begin();
		view = [[OwnershipView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
		[view setWantsLayer: YES];
		[root addSubview: view];
		spin(0.3);
		[[view layer] setContents: (id) red];
		redisplay(view);
		expect("backing layer: redisplay replaces the contents the client set",
		       [[view layer] contents] != (id) red && view->drawRectCalls > 0, centerPixel([view layer]));
		finish();

		begin();
		view = [[OwnershipView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
		[view setLayer: [CALayer layer]];
		[view setWantsLayer: YES];
		[root addSubview: view];
		spin(0.3);
		[[view layer] setContents: (id) red];
		redisplay(view);
		expect("hosted layer (-setLayer: then -setWantsLayer:) keeps the client's contents",
		       centerPixel([view layer]) == 0xFF0000FF, centerPixel([view layer]));
		finish();

		begin();
		view = [[OwnershipView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
		[view setWantsLayer: YES];
		[view setLayer: [CALayer layer]];
		[root addSubview: view];
		spin(0.3);
		[[view layer] setContents: (id) red];
		redisplay(view);
		expect("hosted layer (-setWantsLayer: then -setLayer:) keeps the client's contents",
		       centerPixel([view layer]) == 0xFF0000FF, centerPixel([view layer]));
		finish();

		begin();
		view = [[OwnershipView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
		view->customBacking = YES;
		[view setWantsLayer: YES];
		[root addSubview: view];
		spin(0.3);
		[[view layer] setContents: (id) red];
		redisplay(view);
		expect("custom backing layer (-makeBackingLayer) keeps the client's contents",
		       centerPixel([view layer]) == 0xFF0000FF, centerPixel([view layer]));
		finish();

		begin();
		view = [[OwnershipView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
		view->updates = YES;
		[view setWantsLayer: YES];
		[root addSubview: view];
		spin(0.3);
		redisplay(view);
		expect("wantsUpdateLayer: -updateLayer's contents are kept and -drawRect: is not called",
		       centerPixel([view layer]) == 0xFF0000FF && view->updateLayerCalls > 0 && view->drawRectCalls == 0,
		       centerPixel([view layer]));
		finish();

		plainViewCases();
	}
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures ? 1 : 0;
}
