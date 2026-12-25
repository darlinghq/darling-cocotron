/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * CAMetalLayer: presenting to a layer whose window is not on screen (never ordered
 * front, or ordered out again) does not block: on macOS the frames are dropped or
 * shown later, and the caller keeps getting drawables. On Wayland such a window has
 * no mapped surface, so the compositor never asks for its next frame, and a present
 * that waited for that would hang the caller.
 *
 * Needs a display (Xvfb or a Wayland compositor) and a Metal device (any Vulkan
 * driver, e.g. lavapipe). Prints SKIP and exits 0 without a device. A hang is
 * reported by the watchdog as a failure.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/CABase.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void present(CAMetalLayer *layer, int count, const char *what) {
	for (int i = 0; i < count; i++) {
		@autoreleasepool {
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			if (drawable == nil) {
				fprintf(stderr, "FAIL: %s: no drawable for frame %d\n", what, i);
				failures++;
				return;
			}
			[drawable present];
			[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
		}
	}
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}

		// a present that blocks does so in the calling thread
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 40 * NSEC_PER_SEC),
			dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
				fprintf(stderr, "FAIL: a present or -nextDrawable hangs\n");
				_exit(1);
			});

		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 64, 48)
			styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
		[window setReleasedWhenClosed: NO];
		NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 64, 48)];
		CAMetalLayer *layer = [CAMetalLayer layer];
		layer.device = device;
		layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
		layer.drawableSize = CGSizeMake(64, 48);
		host.layer = layer;
		host.wantsLayer = YES;
		[window setContentView: host];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];

		present(layer, 8, "never ordered front");

		[window makeKeyAndOrderFront: nil];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
		present(layer, 8, "on screen");

		// A Wayland compositor shows 60 frames a second: -nextDrawable keeps a render loop near that.
		const char *backend = getenv("DARLING_APPKIT_BACKEND");
		if (backend != NULL && strcmp(backend, "wayland") == 0) {
			CFTimeInterval start = CACurrentMediaTime();
			int frames = 0;
			while (CACurrentMediaTime() - start < 2) {
				@autoreleasepool {
					[[layer nextDrawable] present];
					frames++;
					[[NSRunLoop currentRunLoop] runUntilDate: [NSDate date]];
				}
			}
			const double rate = frames / (CACurrentMediaTime() - start);
			printf("render loop: %.0f frames a second\n", rate);
			if (rate > 150 || rate < 10) {
				fprintf(stderr, "FAIL: a render loop is not paced by the display\n");
				failures++;
			}
		}

		[window orderOut: nil];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
		present(layer, 8, "ordered out");

		[window makeKeyAndOrderFront: nil];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
		present(layer, 8, "on screen again");
		[window close];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
