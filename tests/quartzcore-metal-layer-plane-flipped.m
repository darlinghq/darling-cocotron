/*
 * Copyright (C) 2026 Marco Rolappe
 *
 * geometryFlipped moves a layer's sublayers, not its drawable: the top rows of a
 * Metal drawable stay at the visual top (observed on macOS 26.1, see
 * quartzcore-metal-layer-flipped-opaque.m). A flipped view's Metal layer with
 * nothing in it can therefore be shown on a native surface of its own, as an
 * unflipped one is. Darling's layout does not follow the flipping of a parent
 * for the surface, so with sublayers it stays composited.
 *
 * A layer inside a flipped parent is placed from the parent's top, and gets a
 * surface as well.
 *
 * This test checks, for the content view being a flipped view, and for a Metal
 * layer added to the layer of a flipped view,
 * - which way the layer is shown (the private -presentsThroughSwapchain of
 *   Darling's CAMetalLayer);
 * - that the drawable's top half is on screen above its bottom half, if
 *   PLANE_GRAB names a screen reader (see quartzcore-metal-layer-plane.m).
 *
 * Needs a display and a Metal device; prints SKIP and exits 0 without a device,
 * or where no layer gets a surface at all.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;
static int failures;

@interface MetalView : NSView
@end

@implementation MetalView
- (BOOL)isFlipped
{
	return YES;
}

- (CALayer *)makeBackingLayer
{
	CAMetalLayer *layer = [CAMetalLayer layer];
	layer.device = device;
	layer.framebufferOnly = NO;
	return layer;
}
@end

@interface FlippedView : NSView
@end

@implementation FlippedView
- (BOOL)isFlipped
{
	return YES;
}
@end

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// presents drawables whose top half is red and bottom half blue
static void present(CAMetalLayer *layer)
{
	NSUInteger width = layer.drawableSize.width, height = layer.drawableSize.height;
	MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatBGRA8Unorm
	                                                                                     width: width height: height mipmapped: NO];
	descriptor.storageMode = MTLStorageModeShared;
	id<MTLTexture> source = [device newTextureWithDescriptor: descriptor];
	uint32_t *pixels = (uint32_t *) malloc(width * height * 4);
	for (NSUInteger i = 0; i < width * height; i++)
		pixels[i] = i < width * (height / 2) ? 0xFFFF0000 : 0xFF0000FF;
	[source replaceRegion: MTLRegionMake2D(0, 0, width, height) mipmapLevel: 0 withBytes: pixels bytesPerRow: width * 4];
	free(pixels);

	for (int i = 0; i < 4; i++) {
		@autoreleasepool {
			spin(0.2);
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			if (drawable == nil)
				continue;
			id<MTLCommandBuffer> buffer = [queue commandBuffer];
			id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
			[blit copyFromTexture: source sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(0, 0, 0)
			           sourceSize: MTLSizeMake(width, height, 1) toTexture: drawable.texture
			     destinationSlice: 0 destinationLevel: 0 destinationOrigin: MTLOriginMake(0, 0, 0)];
			[blit endEncoding];
			[buffer presentDrawable: drawable];
			[buffer commit];
			[buffer waitUntilCompleted];
		}
	}
	spin(0.5);
	[source release];
}

static void checkPixels(const char *name)
{
	const char *grab = getenv("PLANE_GRAB");
	if (grab == NULL)
		return;
	char command[1024];
	snprintf(command, sizeof command, "%s flipped-test top 20 25 bottom 20 75", grab);
	FILE *pipe = popen(command, "r");
	char line[256];
	int seen = 0;
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[64];
		unsigned value;
		if (sscanf(line, "pixel %63s %x", label, &value) != 2)
			continue;
		unsigned expected = strcmp(label, "top") == 0 ? 0xFF0000 : 0x0000FF;
		BOOL match = value == expected;
		printf("%s %s %s: %06X (expected %06X)\n", match ? "PASS" : "FAIL", name, label, value, expected);
		failures += !match;
		seen++;
	}
	if (pipe != NULL)
		pclose(pipe);
	if (seen != 2) {
		printf("FAIL %s: %d of 2 pixels read\n", name, seen);
		failures++;
	}
}

static BOOL onSurface(CAMetalLayer *layer)
{
	SEL sel = @selector(presentsThroughSwapchain);
	if (![layer respondsToSelector: sel])
		return NO;
	return ((BOOL (*)(id, SEL)) [layer methodForSelector: sel])(layer, sel);
}

static void check(const char *name, CAMetalLayer *layer, BOOL expected)
{
	BOOL seen = onSurface(layer);
	printf("%s %s: path %s (expected %s)\n", seen == expected ? "PASS" : "FAIL", name,
	       seen ? "surface" : "composited", expected ? "surface" : "composited");
	failures += seen != expected;
	checkPixels(name);
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}
		queue = [device newCommandQueue];

		[NSApplication sharedApplication];
		if ([[NSUserDefaults standardUserDefaults] boolForKey: @"CAMetalLayerForceOpenGL"]) {
			printf("SKIP: CAMetalLayerForceOpenGL is set\n");
			return 0;
		}
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
		                                               styleMask: NSWindowStyleMaskBorderless
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: NO];
		[window setTitle: @"flipped-test"];

		// an unflipped view first: whether any layer gets a surface here
		NSView *plain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
		CAMetalLayer *plainLayer = [CAMetalLayer layer];
		plainLayer.device = device;
		plainLayer.framebufferOnly = NO;
		plain.layer = plainLayer;
		plain.wantsLayer = YES;
		window.contentView = plain;
		[window orderFront: nil];
		spin(1);
		CGFloat scale = window.backingScaleFactor;
		plainLayer.drawableSize = CGSizeMake(200 * scale, 100 * scale);
		present(plainLayer);
		if (!onSurface(plainLayer)) {
			printf("SKIP: no layer gets a native surface here (scale %.2f)\n", scale);
			return 0;
		}

		MetalView *view = [[MetalView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
		view.wantsLayer = YES;
		window.contentView = view;
		spin(0.5);
		CAMetalLayer *layer = (CAMetalLayer *) view.layer;
		layer.drawableSize = CGSizeMake(200 * scale, 100 * scale);
		printf("info: geometryFlipped %d\n", layer.geometryFlipped);
		if (!layer.geometryFlipped)
			layer.geometryFlipped = YES;
		present(layer);
		check("flipped layer", layer, YES);

		CALayer *sublayer = [CALayer layer];
		sublayer.frame = CGRectMake(150, 10, 20, 20);
		sublayer.backgroundColor = CGColorCreateGenericRGB(0, 1, 0, 1);
		[layer addSublayer: sublayer];
		present(layer);
		check("flipped layer with a sublayer", layer, NO);

		// a Metal layer in the upper half of a flipped view, over white
		FlippedView *parent = [[FlippedView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
		parent.wantsLayer = YES;
		parent.layer.backgroundColor = CGColorCreateGenericRGB(1, 1, 1, 1);
		window.contentView = parent;
		spin(0.5);
		parent.layer.geometryFlipped = YES;
		CAMetalLayer *inner = [CAMetalLayer layer];
		inner.device = device;
		inner.framebufferOnly = NO;
		inner.frame = CGRectMake(0, 0, 200, 50);
		inner.drawableSize = CGSizeMake(200 * scale, 50 * scale);
		[parent.layer addSublayer: inner];
		present(inner);
		printf("info: parent geometryFlipped %d\n", parent.layer.geometryFlipped);
		BOOL surface = onSurface(inner);
		printf("%s layer in a flipped parent: path %s (expected surface)\n", surface ? "PASS" : "FAIL",
		       surface ? "surface" : "composited");
		failures += !surface;
		const char *grab = getenv("PLANE_GRAB");
		if (grab != NULL) {
			char command[1024], line[256];
			snprintf(command, sizeof command, "%s flipped-test top 20 12 bottom 20 37 below 20 75", grab);
			FILE *pipe = popen(command, "r");
			int seen = 0;
			while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
				char label[64];
				unsigned value;
				if (sscanf(line, "pixel %63s %x", label, &value) != 2)
					continue;
				unsigned expected = strcmp(label, "top") == 0 ? 0xFF0000 : strcmp(label, "bottom") == 0 ? 0x0000FF : 0xFFFFFF;
				printf("%s layer in a flipped parent %s: %06X (expected %06X)\n", value == expected ? "PASS" : "FAIL",
				       label, value, expected);
				failures += value != expected;
				seen++;
			}
			if (pipe != NULL)
				pclose(pipe);
			if (seen != 3) {
				printf("FAIL layer in a flipped parent: %d of 3 pixels read\n", seen);
				failures++;
			}
		}

		[window orderOut: nil];
		printf(failures ? "FAILED\n" : "OK\n");
		return failures ? 1 : 0;
	}
}
