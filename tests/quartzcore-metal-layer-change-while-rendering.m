/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * CAMetalLayer: a thread changes the layer's properties while the main thread
 * renders the window. A video player's output thread does this (mpv through
 * MoltenVK). In Darling the thread waited for the main thread's OpenGL context
 * with the lock of the drawables held, which the main thread waited for.
 *
 * Needs a display (Xvfb is enough) and a Metal device (any Vulkan driver,
 * e.g. lavapipe). Prints SKIP and exits 0 without a device.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdatomic.h>
#include <stdio.h>
#include <unistd.h>

// A change that waits for the main thread to finish a pass takes far less, a deadlock takes 10 s or more.
static const CFTimeInterval kLongest = 5;

// Returns NO when a thread waited for the other one for too long.
static BOOL changeWhileRendering(id<MTLDevice> device)
{
	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 64, 48)
		styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
	[window setReleasedWhenClosed: NO];
	CAMetalLayer *layer = [CAMetalLayer layer];
	layer.device = device;
	// Not the size of the view, so that Darling does not present through a swapchain.
	layer.drawableSize = CGSizeMake(100, 80);
	window.contentView.layer = layer;
	window.contentView.wantsLayer = YES;
	[window orderFrontRegardless];
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];

	__block atomic_bool done = false;
	__block CFTimeInterval longestChange = 0;
	[NSThread detachNewThreadWithBlock: ^{
		for (int i = 0; i < 20 && longestChange < kLongest; i++) @autoreleasepool {
			CFTimeInterval start = CACurrentMediaTime();
			layer.pixelFormat = i % 2 ? MTLPixelFormatBGRA8Unorm : MTLPixelFormatRGBA16Float;
			longestChange = MAX(longestChange, CACurrentMediaTime() - start);
		}
		atomic_store(&done, true);
	}];

	// Render all the time, but go back to the run loop between two passes.
	const CFTimeInterval begin = CACurrentMediaTime();
	CFTimeInterval longestPass = 0;
	while (!atomic_load(&done) && CACurrentMediaTime() - begin < 25) @autoreleasepool {
		CFTimeInterval start = CACurrentMediaTime();
		[window.contentView setNeedsDisplay: YES];
		[window display];
		longestPass = MAX(longestPass, CACurrentMediaTime() - start);
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.001]];
	}
	if (!atomic_load(&done)) {
		printf("FAIL: the thread is stuck; the longest pass took %.0f ms\n", longestPass * 1000);
		fflush(stdout);
		_exit(1); // the thread cannot be ended
	}
	[window close];
	[window release];
	if (longestChange > kLongest || longestPass > kLongest) {
		printf("FAIL: the longest change took %.0f ms, the longest pass %.0f ms\n", longestChange * 1000, longestPass * 1000);
		return NO;
	}
	return YES;
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}
		[NSApplication sharedApplication];
		// The threads can only block each other when they meet for the first time in a window's OpenGL context.
		for (int i = 0; i < 20; i++) @autoreleasepool {
			if (!changeWhileRendering(device)) {
				printf("in window %d\n", i + 1);
				return 1;
			}
		}
		printf("PASS\n");
	}
	return 0;
}
