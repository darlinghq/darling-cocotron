/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * CAMetalLayer: -nextDrawable on the main thread, with every drawable queued for
 * presentation, gets one back by compositing a queued present in place. That pass
 * must not display layers: on macOS the call only waits, and a delegate's
 * -displayLayer: that ran inside it would reenter the caller's own drawing (a
 * renderer in the middle of a frame, say). The layer is displayed by the next
 * regular display pass instead.
 *
 * Needs a display (Xvfb or a Wayland compositor) and a Metal device (any Vulkan
 * driver, e.g. lavapipe). Prints SKIP and exits 0 without a device.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/CABase.h>
#include <stdio.h>

static int failures;
static BOOL insideNextDrawable;
static int displaysInside, displaysOutside;

static void expect(BOOL ok, const char *what) {
	if (!ok) {
		fprintf(stderr, "FAIL: %s\n", what);
		failures++;
	}
}

@interface MetalView : NSView
@end

@implementation MetalView
- (CALayer *) makeBackingLayer {
	return [CAMetalLayer layer];
}

- (BOOL) wantsUpdateLayer {
	return YES;
}

- (void) displayLayer: (CALayer *) layer {
	if (insideNextDrawable)
		displaysInside++;
	else
		displaysOutside++;
}
@end

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}

		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 64, 48)
			styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
		[window setReleasedWhenClosed: NO];
		MetalView *view = [[MetalView alloc] initWithFrame: NSMakeRect(0, 0, 64, 48)];
		view.wantsLayer = YES;
		[window setContentView: view];
		CAMetalLayer *layer = (CAMetalLayer *) view.layer;
		expect([layer isKindOfClass: [CAMetalLayer class]], "the view is backed by its Metal layer");
		layer.device = device;
		layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
		layer.drawableSize = CGSizeMake(64, 48);
		layer.allowsNextDrawableTimeout = YES;
		// A layer drawn over the Metal layer keeps it off a plane of its own, so its
		// presents are composited by the layer context.
		CALayer *badge = [CALayer layer];
		badge.frame = CGRectMake(4, 4, 8, 8);
		badge.backgroundColor = CGColorGetConstantColor(kCGColorWhite);
		[layer addSublayer: badge];
		[window orderFront: nil];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];

		// Queue the whole pool for presentation, then ask for another drawable
		// while the layer is waiting to be displayed.
		for (int round = 0; round < 3; ++round) {
			NSMutableArray *held = [NSMutableArray array];
			for (NSUInteger i = 0; i < layer.maximumDrawableCount; ++i) {
				id<CAMetalDrawable> d = [layer nextDrawable];
				if (d)
					[held addObject: d];
			}
			for (id<CAMetalDrawable> d in held)
				[d present];
			[layer setNeedsDisplay];

			insideNextDrawable = YES;
			id<CAMetalDrawable> next = [layer nextDrawable];
			insideNextDrawable = NO;
			expect(next != nil, "nextDrawable returns a drawable once a queued present was composited");
			[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
		}

		expect(displaysInside == 0, "nextDrawable does not call the layer delegate's -displayLayer:");
		printf("displayLayer: inside nextDrawable %d, outside %d\n", displaysInside, displaysOutside);

		[window close];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
