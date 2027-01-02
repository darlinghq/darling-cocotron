/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * CAMetalLayer: new drawables are made while other threads create textures on
 * the same device. Both use the device's one-shot command pool and its queue,
 * which have to be used by one thread at a time.
 *
 * Needs a display (Xvfb is enough) and a Metal device (any Vulkan driver,
 * e.g. lavapipe). Prints SKIP and exits 0 without a device.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdatomic.h>
#include <stdio.h>

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			printf("SKIP: no Metal device\n");
			return 0;
		}

		CAMetalLayer *layer = [CAMetalLayer layer];
		layer.device = device;
		layer.framebufferOnly = NO;

		static atomic_bool done;
		static atomic_int finished, failures;
		const int threads = 4;
		for (int t = 0; t < threads; t++) {
			[NSThread detachNewThreadWithBlock: ^{
				MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
					texture2DDescriptorWithPixelFormat: MTLPixelFormatBGRA8Unorm width: 64 height: 64 mipmapped: YES];
				uint32_t pixels[64 * 64] = { 0 };
				while (!atomic_load(&done)) @autoreleasepool {
					id<MTLTexture> texture = [device newTextureWithDescriptor: descriptor];
					if (!texture)
						atomic_fetch_add(&failures, 1);
					[texture replaceRegion: MTLRegionMake2D(0, 0, 64, 64) mipmapLevel: 0 withBytes: pixels bytesPerRow: 64 * 4];
					[texture release];
				}
				atomic_fetch_add(&finished, 1);
			}];
		}

		int drawables = 0;
		for (int i = 0; i < 400; i++) @autoreleasepool {
			layer.drawableSize = CGSizeMake(200 + i % 50, 100 + i % 30);
			if ([layer nextDrawable])
				drawables++;
		}
		atomic_store(&done, true);
		while (atomic_load(&finished) < threads)
			[NSThread sleepForTimeInterval: 0.01];

		if (drawables != 400 || atomic_load(&failures)) {
			printf("FAIL: %d drawables of 400, %d textures not made\n", drawables, atomic_load(&failures));
			return 1;
		}
		printf("PASS\n");
	}
	return 0;
}
