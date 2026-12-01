/*
 * Copyright (C) 2026 Darling developers
 *
 * CAMetalLayer: the GL textures of the drawables that a resize replaces are deleted. A drawable's GL texture belongs to the
 * layer's GL context and is deleted when the last reference to the drawable goes, which happens on whichever thread lets go
 * of it, mostly one without that context current, where the delete does nothing. A layer resized over and over (a view
 * being dragged) then grows by the textures of three drawables per size, each a host copy of the frame (a 1280x720 one is
 * 3.6 MB on the CPU upload path), until the process runs out of memory.
 *
 * The test resizes a layer between two sizes 60 times, presenting a few frames at each, and compares the resident memory of
 * the process before and after the last 40 resizes. Run without DARLING_METAL_ZERO_COPY.
 *
 * Needs a display (Xvfb is enough) and a Metal device (any Vulkan driver, e.g. lavapipe). Prints SKIP without a device
 * or without a way to read the process's memory.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <stdio.h>

static void spin(NSTimeInterval seconds) {
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// Resident memory of the host process in kB (the guest has no /proc of its own), or -1.
static long residentKilobytes(void) {
	FILE *file = fopen("/Volumes/SystemRoot/proc/self/status", "r");
	if (file == NULL)
		return -1;
	char line[256];
	long kb = -1;
	while (fgets(line, sizeof line, file))
		if (sscanf(line, "VmRSS: %ld kB", &kb) == 1)
			break;
	fclose(file);
	return kb;
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil || residentKilobytes() < 0) {
			printf("SKIP: %s\n", device == nil ? "no Metal device" : "cannot read the process's memory");
			return 0;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 160, 120) styleMask: NSWindowStyleMaskBorderless
			backing: NSBackingStoreBuffered defer: NO];
		NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 160, 120)];
		CAMetalLayer *layer = [CAMetalLayer layer];
		layer.device = device;
		layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
		layer.drawableSize = CGSizeMake(1280, 720);
		layer.opaque = NO;
		host.layer = layer;
		host.wantsLayer = YES;
		[window setContentView: host];
		[window orderFront: nil];
		spin(0.3);

		long before = 0;
		for (int round = 0; round < 60; round++) {
			layer.drawableSize = round % 2 ? CGSizeMake(1281, 721) : CGSizeMake(1280, 720);
			for (int frame = 0; frame < 3; frame++) {
				@autoreleasepool {
					id<CAMetalDrawable> drawable = [layer nextDrawable];
					if (drawable == nil)
						continue;
					MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
					pass.colorAttachments[0].texture = drawable.texture;
					pass.colorAttachments[0].loadAction = MTLLoadActionClear;
					pass.colorAttachments[0].storeAction = MTLStoreActionStore;
					pass.colorAttachments[0].clearColor = MTLClearColorMake(round / 60.0, 0.5, 0.25, 1);
					id<MTLCommandBuffer> commands = [queue commandBuffer];
					[[commands renderCommandEncoderWithDescriptor: pass] endEncoding];
					[commands presentDrawable: drawable];
					[commands commit];
					spin(0.06);
				}
			}
			if (round == 19)
				before = residentKilobytes();
		}
		spin(0.3);
		long after = residentKilobytes();
		printf("INFO resident memory after 20 resizes %ld kB, after 60 resizes %ld kB (%ld kB more)\n", before, after, after - before);
		BOOL ok = after - before < 150 * 1024;
		printf("%s the textures of replaced drawables are deleted (less than 150 MB more over 40 resizes of a 3.6 MB-per-frame layer)\n", ok ? "PASS" : "FAIL");
		[window close];
		if (ok)
			printf("PASS\n");
		return ok ? 0 : 1;
	}
}
