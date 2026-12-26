/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * CAMetalLayer: another thread goes on getting drawables while the main thread
 * is busy. Qt renders on a thread of its own and crashes on a nil drawable.
 * It gets no drawable of a frame that the GPU has not finished, so it does not
 * get ahead of a slow GPU.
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

static int failures;

static id<MTLBuffer> buffer;

static void encodeWork(id<MTLCommandBuffer> commands, int fills)
{
	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	for (int i = 0; i < fills; i++)
		[blit fillBuffer: buffer range: NSMakeRange(0, buffer.length) value: i];
	[blit endEncoding];
}

static CFTimeInterval timeWork(id<MTLCommandQueue> queue, int fills)
{
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	encodeWork(commands, fills);
	CFTimeInterval start = CACurrentMediaTime();
	[commands commit];
	[commands waitUntilCompleted];
	return CACurrentMediaTime() - start;
}

// The number of fills that take the GPU at least 100 ms, or 0 if it is too fast for that.
// The first commands can be slow for other reasons, so the time has to repeat.
static int slowWork(id<MTLCommandQueue> queue)
{
	for (int fills = 1; fills <= 8192; fills *= 2) @autoreleasepool {
		int slow = 0;
		while (slow < 3 && timeWork(queue, fills) >= 0.1)
			slow++;
		if (slow == 3)
			return fills;
	}
	return 0;
}

static void renderFrames(CAMetalLayer *layer, id<MTLCommandQueue> queue, int fills)
{
	const int count = layer.maximumDrawableCount;
	__block atomic_int unfinished = 0;
	const CFTimeInterval begin = CACurrentMediaTime();
	int most = 0;
	BOOL gotNil = NO;
	id<MTLCommandBuffer> last = nil;

	for (int i = 0; i < 12; i++) @autoreleasepool {
		CFTimeInterval start = CACurrentMediaTime();
		id<CAMetalDrawable> drawable = [layer nextDrawable];
		int waited = (CACurrentMediaTime() - start) * 1000;
		if (drawable == nil) {
			printf("FAIL: %d drawables, %d fills, frame %d: nil after %d ms\n", count, fills, i, waited);
			failures++;
			gotNil = YES;
			break;
		}
		most = MAX(most, atomic_load(&unfinished));

		id<MTLCommandBuffer> commands = [queue commandBuffer];
		if (fills)
			encodeWork(commands, fills);
		MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = drawable.texture;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		[[commands renderCommandEncoderWithDescriptor: pass] endEncoding];
		atomic_fetch_add(&unfinished, 1);
		[commands addCompletedHandler: ^(id<MTLCommandBuffer> done) {
			atomic_fetch_sub(&unfinished, 1);
		}];
		[commands presentDrawable: drawable];
		[commands commit];
		[last release];
		last = [commands retain];
	}
	[last waitUntilCompleted];
	[last release];
	// 12 frames of at least 100 ms
	if (fills && !gotNil && CACurrentMediaTime() - begin < 0.6)
		printf("note: the GPU work was too short, so this did not test a slow GPU\n");
	// A drawable comes back when its frame is finished, so there are never more unfinished frames than drawables.
	const BOOL ahead = fills && most > count;
	if (ahead)
		failures++;
	printf("%s: %d drawables, %d fills: at most %d unfinished frames\n", ahead || gotNil ? "FAIL" : "ok", count, fills, most);
	while (atomic_load(&unfinished) > 0)
		usleep(1000);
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
		id<MTLCommandQueue> queue = [device newCommandQueue];
		buffer = [device newBufferWithLength: 32 << 20 options: MTLResourceStorageModePrivate];
		const int fills = slowWork(queue);
		if (fills == 0)
			printf("note: the GPU is too fast for the part with slow frames\n");
		for (NSUInteger count = 2; count <= 3; count++) {
			NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 64, 48)
				styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
			[window setReleasedWhenClosed: NO];
			CAMetalLayer *layer = [CAMetalLayer layer];
			layer.device = device;
			layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
			// Not the size of the view, so that Darling does not present through a swapchain.
			layer.drawableSize = CGSizeMake(100, 80);
			layer.maximumDrawableCount = count;
			window.contentView.layer = layer;
			window.contentView.wantsLayer = YES;
			[window orderFrontRegardless];
			[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];

			// The main thread runs no run loop until all frames are made.
			dispatch_semaphore_t done = dispatch_semaphore_create(0);
			[NSThread detachNewThreadWithBlock: ^{
				renderFrames(layer, queue, 0);
				if (fills)
					renderFrames(layer, queue, fills);
				dispatch_semaphore_signal(done);
			}];
			dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
			[window close];
		}
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
