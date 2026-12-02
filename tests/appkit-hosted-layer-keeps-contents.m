/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A view whose layer was set with -setLayer: (SwiftUI's drawing view makes its own layer that way) keeps what that
 * layer draws. AppKit used to redisplay such a view into a bitmap of its own and make that bitmap the layer's
 * contents: a view whose drawing goes through its layer (its -drawRect: draws nothing) replaced the layer's
 * contents with a blank image, so SwiftUI's Text was never shown.
 *
 * The test puts two layer-backed views in an on-screen window and redisplays both:
 * - a view with a layer of its own that draws red in -drawInContext: and a -drawRect: that draws nothing: its
 *   layer's contents must be red after the layer displays and after the view is redisplayed;
 * - a view with the default backing layer and a -drawRect: that draws green: its layer's contents must still be
 *   green, as before.
 *
 * Needs a display (X11 or Wayland). No ARC.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

@interface HostedLayer : CALayer
@end

@implementation HostedLayer
- (void) drawInContext: (CGContextRef) context
{
	CGContextSetRGBFillColor(context, 1, 0, 0, 1);
	CGContextFillRect(context, [self bounds]);
}
@end

@interface HostedView : NSView
@end

@implementation HostedView
- (void) drawRect: (NSRect) rect
{
}
@end

@interface DrawnView : NSView
@end

@implementation DrawnView
- (void) drawRect: (NSRect) rect
{
	[[NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1] set];
	NSRectFill([self bounds]);
}
@end

// The pixel at the center of the layer's contents as 0xRRGGBBAA, or 0 when the layer has no contents image.
static unsigned centerPixel(CALayer *layer)
{
	CGImageRef image = (CGImageRef) [layer contents];
	if (image == NULL || CFGetTypeID(image) != CGImageGetTypeID())
		return 0;
	size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
	CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
	if (data == NULL)
		return 0;
	size_t bytesPerRow = CGImageGetBytesPerRow(image);
	const unsigned char *p = CFDataGetBytePtr(data) + (height / 2) * bytesPerRow + (width / 2) * 4;
	// premultiplied BGRA (little-endian ARGB)
	unsigned pixel = (p[2] << 24) | (p[1] << 16) | (p[0] << 8) | p[3];
	CFRelease(data);
	return pixel;
}

static void expect(const char *name, unsigned pixel, unsigned expected)
{
	BOOL ok = pixel == expected;
	printf("%s %s: %08X (expected %08X)\n", ok ? "PASS" : "FAIL", name, pixel, expected);
	if (!ok)
		failures++;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
		                                               styleMask: NSWindowStyleMaskTitled
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: NO];
		NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
		[root setWantsLayer: YES];

		// wantsLayer first, then the layer: the order SwiftUI's drawing view uses
		HostedView *hosted = [[HostedView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
		[hosted setWantsLayer: YES];
		[hosted setLayer: [HostedLayer layer]];
		[root addSubview: hosted];

		DrawnView *drawn = [[DrawnView alloc] initWithFrame: NSMakeRect(150, 10, 100, 50)];
		[drawn setWantsLayer: YES];
		[root addSubview: drawn];

		[window setContentView: root];
		[window makeKeyAndOrderFront: nil];
		spin(0.5);
		[hosted layer].bounds = CGRectMake(0, 0, 100, 50);

		// The layer draws itself, then the view is redisplayed: SwiftUI's update does both for every change
		[[hosted layer] setNeedsDisplay];
		[[hosted layer] displayIfNeeded];
		expect("hosted layer shows its own drawing", centerPixel([hosted layer]), 0xFF0000FF);
		[hosted setNeedsDisplay: YES];
		[drawn setNeedsDisplay: YES];
		[window displayIfNeeded];
		spin(0.5);

		expect("hosted layer keeps its drawing when the view is redisplayed", centerPixel([hosted layer]), 0xFF0000FF);
		expect("backing layer shows the view's drawRect:", centerPixel([drawn layer]), 0x00FF00FF);
	}
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures ? 1 : 0;
}
