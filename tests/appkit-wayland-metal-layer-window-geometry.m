/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The size of a window does not depend on what its subviews show beyond its content area. xdg-shell lets a toplevel
 * name its window geometry; when it does not, the geometry is the bounding box of its surface and all of its subsurfaces,
 * and a compositor lays the window out for that box and answers a change of it with a configure. A Metal layer is a
 * subsurface of the window, and a view that reaches past the content area (an auto-resized view that is a little too
 * tall, for instance) must not enlarge the window: each configure then followed the grown box, and the window grew
 * with every commit until it filled the output.
 *
 * The frame may include what AppKit adds around the content (the menu strip, which the main window gets once it is
 * shown), so what must be as asked is the size of the content view, and the frame must not change after that.
 *
 * The test shows a window with a main menu (shown in the window by default) and a Metal view that reaches 24 points
 * below, 16 points above and 30 points beyond the right edge of the content area, presents frames for a few seconds while the driver
 * (appkit-wayland-metal-layer-window-geometry.sh) focuses the window and moves a pointer over it, and checks that the
 * window keeps the size it was given. Without a driver, or on X11, it only checks that the size is stable.
 *
 * Needs a display and a Metal device (any Vulkan driver, e.g. lavapipe). Prints SKIP and exits 0 without a device.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;

@interface GeometryMetalView : NSView
@end

@implementation GeometryMetalView
- (CALayer *)makeBackingLayer
{
	CAMetalLayer *layer = [CAMetalLayer layer];
	layer.device = device;
	return layer;
}
@end

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void present(CAMetalLayer *layer)
{
	id<CAMetalDrawable> drawable = [layer nextDrawable];
	if (drawable == nil)
		return;
	MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = drawable.texture;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0.5, 0, 1);
	id<MTLCommandBuffer> buffer = [queue commandBuffer];
	[[buffer renderCommandEncoderWithDescriptor: pass] endEncoding];
	[buffer presentDrawable: drawable];
	[buffer commit];
	[buffer waitUntilCompleted];
}

int main(void)
{
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}
		queue = [device newCommandQueue];
		[NSApplication sharedApplication];

		NSMenu *menubar = [[NSMenu alloc] init];
		NSMenuItem *appItem = [[NSMenuItem alloc] initWithTitle: @"App" action: NULL keyEquivalent: @""];
		NSMenu *appMenu = [[NSMenu alloc] initWithTitle: @"App"];
		[appMenu addItemWithTitle: @"Quit" action: @selector(terminate:) keyEquivalent: @"q"];
		[appItem setSubmenu: appMenu];
		[menubar addItem: appItem];
		[NSApp setMainMenu: menubar];

		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 480, 360)
		                                               styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: NO];
		[window setTitle: @"metal-window-geometry"];
		NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 480, 360)];
		window.contentView = root;
		GeometryMetalView *metal = [[GeometryMetalView alloc] initWithFrame: NSMakeRect(0, -24, 510, 400)];
		metal.wantsLayer = YES;
		[root addSubview: metal];
		CAMetalLayer *layer = (CAMetalLayer *) metal.layer;
		if (![layer isKindOfClass: [CAMetalLayer class]]) {
			printf("FAIL: the view's layer is not a CAMetalLayer\n");
			return 1;
		}
		layer.drawableSize = CGSizeMake(510, 400);

		NSSize wanted = root.frame.size;
		[NSApp activateIgnoringOtherApps: YES];
		[window makeKeyAndOrderFront: nil];
		for (int i = 0; i < 10; i++) {
			present(layer);
			spin(0.1);
		}
		NSSize shown = [window frame].size;
		NSSize content = root.frame.size;
		printf("content %gx%g (frame %gx%g) once shown, %gx%g was asked for\n", content.width, content.height, shown.width,
		       shown.height, wanted.width, wanted.height);
		printf("READY\n");
		fflush(stdout);

		// the driver moves the pointer over the window during this time
		int failures = 0;
		if (!NSEqualSizes(content, wanted)) {
			printf("FAIL: the content is %gx%g, not the %gx%g it was given\n", content.width, content.height, wanted.width,
			       wanted.height);
			failures++;
		}
		NSSize largest = shown;
		NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 12];
		while ([end timeIntervalSinceNow] > 0) {
			present(layer);
			spin(0.05);
			NSSize now = [window frame].size;
			if (!NSEqualSizes(now, shown)) {
				if (now.height > largest.height)
					largest = now;
				if (failures == 0)
					printf("FAIL: the window is %gx%g now, it was %gx%g\n", now.width, now.height, shown.width, shown.height);
				failures++;
			}
		}
		if (failures == 0)
			printf("PASS: the window kept its size %gx%g\n", shown.width, shown.height);
		else
			printf("FAIL: the size changed %d times, up to %gx%g\n", failures, largest.width, largest.height);
		return failures == 0 ? 0 : 1;
	}
}
