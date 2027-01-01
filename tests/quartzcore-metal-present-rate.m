// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Run in a window session with a Metal device.

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CABase.h>
#import <QuartzCore/CAMetalLayer.h>
#include <stdio.h>

static BOOL measure(CAMetalLayer* layer, id<MTLCommandQueue> queue, BOOL sync)
{
	layer.displaySyncEnabled = sync;
	const unsigned frames = 600;
	dispatch_semaphore_t last = dispatch_semaphore_create(0);
	const CFTimeInterval start = CACurrentMediaTime();
	for (unsigned i = 0; i < frames; ++i) {
		@autoreleasepool {
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			if (!drawable) {
				dispatch_release(last);
				return NO;
			}
			if (i + 1 == frames) {
				dispatch_retain(last);
				[drawable addPresentedHandler: ^(id<MTLDrawable> result) {
					dispatch_semaphore_signal(last);
					dispatch_release(last);
				}];
			}
			MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
			pass.colorAttachments[0].texture = drawable.texture;
			pass.colorAttachments[0].loadAction = MTLLoadActionClear;
			pass.colorAttachments[0].storeAction = MTLStoreActionStore;
			pass.colorAttachments[0].clearColor = MTLClearColorMake((i % 60) / 59.0, 0.5, 0.75, 1);
			id<MTLCommandBuffer> commands = [queue commandBuffer];
			[[commands renderCommandEncoderWithDescriptor: pass] endEncoding];
			[commands presentDrawable: drawable];
			[commands commit];
		}
	}
	const CFTimeInterval deadline = CACurrentMediaTime() + 3;
	BOOL complete = NO;
	while (!(complete = dispatch_semaphore_wait(last, DISPATCH_TIME_NOW) == 0) && CACurrentMediaTime() < deadline) {
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]];
	}
	if (complete) {
		printf("displaySyncEnabled %s, %u frames, %.2f frames per second\n",
		       sync ? "YES" : "NO", frames, frames / (CACurrentMediaTime() - start));
	}
	dispatch_release(last);
	return complete;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device || [NSScreen screens].count == 0) {
			puts("SKIP no Metal device or screen");
			return 77;
		}

		NSWindow* window = [[NSWindow alloc] initWithContentRect: NSMakeRect(10, 10, 320, 240)
			styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
		window.releasedWhenClosed = NO;
		NSView* view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 320, 240)];
		CAMetalLayer* layer = [[CAMetalLayer alloc] init];
		layer.device = device;
		layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
		layer.drawableSize = CGSizeMake(320, 240);
		view.layer = layer;
		view.wantsLayer = YES;
		window.contentView = view;
		[window orderFront: nil];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];

		id<MTLCommandQueue> queue = [device newCommandQueue];
		BOOL synced = measure(layer, queue, YES);
		BOOL unsynced = measure(layer, queue, NO);

		[window close];
		[queue release];
		[layer release];
		[view release];
		[window release];
		return synced && unsynced ? 0 : 1;
	}
}
