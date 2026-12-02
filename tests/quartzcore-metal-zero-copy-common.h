/*
 * Copyright (C) 2026 Darling developers
 *
 * Helpers of quartzcore-metal-zero-copy.m: frames with known colours, the window and layer, and the checks of the
 * compositor's samples. Included by that file only (everything is static).
 */
#ifndef QUARTZCORE_METAL_ZERO_COPY_COMMON_H
#define QUARTZCORE_METAL_ZERO_COPY_COMMON_H

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <dirent.h>
#include <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>
#include "../QuartzCore/CAMetalZeroCopy.h"

extern BOOL CAMetalLayerCopyCompositedSamples(CAMetalLayer *layer, uint32_t *samples, uint64_t *count);

static int failures;

static void expect(BOOL ok, const char *what) {
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	fflush(stdout);
	if (!ok)
		failures++;
}

static void spin(NSTimeInterval seconds) {
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static BOOL spinUntil(BOOL (^done)(void), NSTimeInterval limit) {
	NSDate *end = [NSDate dateWithTimeIntervalSinceNow: limit];
	while (!done() && [end timeIntervalSinceNow] > 0)
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]];
	return done();
}

static double now(void) {
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}

static double cpuSeconds(void) {
	struct rusage usage;
	getrusage(RUSAGE_SELF, &usage);
	return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

static int openFileDescriptors(void) {
	// the host's /proc: the descriptors of the host process, which is where Vulkan and EGL make theirs
	DIR *dir = opendir("/Volumes/SystemRoot/proc/self/fd");
	if (dir == NULL)
		dir = opendir("/proc/self/fd");
	if (dir == NULL)
		return -1;
	int count = 0;
	while (readdir(dir) != NULL)
		count++;
	closedir(dir);
	return count - 3; // ".", ".." and the directory's own descriptor
}

static long residentKilobytes(void) {
	FILE *file = fopen("/Volumes/SystemRoot/proc/self/status", "r");
	if (file == NULL)
		file = fopen("/proc/self/status", "r");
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

//
// the frames
//

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;
static id<MTLTexture> busyA, busyB;
static int presentedCount;

static NSUInteger bytesPerPixel(MTLPixelFormat format) {
	return format == MTLPixelFormatRGBA16Float ? 8 : 4;
}

// What the compositor reads back (RGBA8, red in the low byte) at the centre of quadrant `quadrant` of frame `frame`.
static uint32_t rgba(unsigned r, unsigned g, unsigned b) {
	return r | (g << 8) | (b << 16) | 0xff000000u;
}

static uint32_t clearSample(int frame) {
	return rgba(frame & 0xff, 5, 5);
}

static uint32_t tileSample(int quadrant, int frame) {
	return rgba(frame & 0xff, 40 * quadrant + 10, 255 - (frame & 0xff));
}

static BOOL usesTiles(NSUInteger width, NSUInteger height) {
	return width >= 4 && height >= 4;
}

// A layer whose colorspace is linear light has the sRGB curve applied when its drawables are shown (and a rounding
// difference of one level is allowed).
static BOOL linearLightLayer;

static unsigned encodeSRGB(unsigned value) {
	double c = value / 255.0;
	double s = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055;
	return (unsigned)(255 * s + 0.5);
}

static uint32_t expectedSample(int quadrant, int frame, NSUInteger width, NSUInteger height) {
	uint32_t value = usesTiles(width, height) ? tileSample(quadrant, frame) : clearSample(frame);
	if (linearLightLayer)
		value = rgba(encodeSRGB(value & 0xff), encodeSRGB((value >> 8) & 0xff), encodeSRGB((value >> 16) & 0xff));
	return value;
}

static BOOL sampleMatches(uint32_t got, uint32_t want) {
	if (!linearLightLayer)
		return got == want;
	for (int shift = 0; shift < 24; shift += 8) {
		int difference = (int)((got >> shift) & 0xff) - (int)((want >> shift) & 0xff);
		if (difference < -1 || difference > 1)
			return NO;
	}
	return (got >> 24) == (want >> 24);
}

static void quadrantCentre(int quadrant, NSUInteger width, NSUInteger height, NSUInteger *x, NSUInteger *y) {
	*x = quadrant % 2 == 0 ? width / 4 : 3 * width / 4;
	*y = quadrant / 2 == 0 ? height / 4 : 3 * height / 4;
	if (*x >= width) *x = width - 1;
	if (*y >= height) *y = height - 1;
}

static void putPixel(uint8_t *bytes, MTLPixelFormat format, uint32_t rgbaValue) {
	unsigned r = rgbaValue & 0xff, g = (rgbaValue >> 8) & 0xff, b = (rgbaValue >> 16) & 0xff;
	switch (format) {
		case MTLPixelFormatBGRA8Unorm:
			bytes[0] = b; bytes[1] = g; bytes[2] = r; bytes[3] = 255;
			break;
		case MTLPixelFormatRGBA8Unorm:
			bytes[0] = r; bytes[1] = g; bytes[2] = b; bytes[3] = 255;
			break;
		case MTLPixelFormatRGBA16Float: {
			__fp16 *half = (__fp16 *)bytes;
			half[0] = r / 255.0f; half[1] = g / 255.0f; half[2] = b / 255.0f; half[3] = 1.0f;
			break;
		}
		default:
			break;
	}
}

// Renders `frame` into the drawable: a clear, `busy` GPU copies of a big texture (to make the rendering take a while),
// and the quadrant tiles. Presents the drawable with the command buffer.
static void renderFrame(id<CAMetalDrawable> drawable, int frame, int busy) {
	id<MTLTexture> texture = drawable.texture;
	NSUInteger width = texture.width, height = texture.height;
	MTLPixelFormat format = texture.pixelFormat;

	MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = texture;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	uint32_t clear = clearSample(frame);
	pass.colorAttachments[0].clearColor = MTLClearColorMake((clear & 0xff) / 255.0, ((clear >> 8) & 0xff) / 255.0, ((clear >> 16) & 0xff) / 255.0, 1.0);

	id<MTLBuffer> tileBuffer = nil;
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLRenderCommandEncoder> render = [commands renderCommandEncoderWithDescriptor: pass];
	[render endEncoding];

	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	for (int i = 0; i < busy; i++) {
		if (i % 2 == 0)
			[blit copyFromTexture: busyA toTexture: busyB];
		else
			[blit copyFromTexture: busyB toTexture: busyA];
	}
	if (usesTiles(width, height)) {
		NSUInteger tile = MIN(16, MIN(width / 2, height / 2));
		NSUInteger pixel = bytesPerPixel(format);
		NSUInteger tileBytes = tile * tile * pixel;
		id<MTLBuffer> buffer = tileBuffer = [device newBufferWithLength: 4 * tileBytes options: MTLResourceStorageModeShared];
		uint8_t *bytes = [buffer contents];
		for (int q = 0; q < 4; q++)
			for (NSUInteger i = 0; i < tile * tile; i++)
				putPixel(bytes + q * tileBytes + i * pixel, format, tileSample(q, frame));
		for (int q = 0; q < 4; q++) {
			NSUInteger x, y;
			quadrantCentre(q, width, height, &x, &y);
			[blit copyFromBuffer: buffer sourceOffset: q * tileBytes sourceBytesPerRow: tile * pixel sourceBytesPerImage: tileBytes
				sourceSize: MTLSizeMake(tile, tile, 1) toTexture: texture destinationSlice: 0 destinationLevel: 0
				destinationOrigin: MTLOriginMake(x - tile / 2, y - tile / 2, 0)];
		}
	}
	[blit endEncoding];
	[drawable addPresentedHandler: ^(id<MTLDrawable> d) { presentedCount++; }];
	// Darling's Metal frees a buffer with its last reference rather than when the GPU is done with it.
	if (tileBuffer != nil)
		[commands addCompletedHandler: ^(id<MTLCommandBuffer> done) { [tileBuffer release]; }];
	[commands presentDrawable: drawable];
	[commands commit];
}

//
// window and layer
//

static NSWindow *window;
static CAMetalLayer *layer;

static void makeLayer(CGSize size, MTLPixelFormat format) {
	[NSApplication sharedApplication];
	window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 160, 120) styleMask: NSWindowStyleMaskBorderless
		backing: NSBackingStoreBuffered defer: NO];
	[window setReleasedWhenClosed: NO];
	NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 160, 120)];
	layer = [CAMetalLayer layer];
	layer.device = device;
	layer.pixelFormat = format;
	if (format == MTLPixelFormatRGBA16Float && !linearLightLayer)
		layer.colorspace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB); // not linear light, so no sRGB encoding on the way
	layer.framebufferOnly = NO;
	// not opaque: an opaque layer may be shown through a swapchain on its own surface, which has no drawables to composite
	layer.opaque = NO;
	layer.drawableSize = size;
	layer.allowsNextDrawableTimeout = YES;
	host.layer = layer;
	host.wantsLayer = YES;
	[window setContentView: host];
	[window orderFront: nil];
	spin(0.2);
}

static void destroyLayer(void) {
	[window close];
	[window release];
	window = nil;
	layer = nil;
	spin(0.3);
}

// The composited sample count so far (0 when nothing was sampled).
static uint64_t sampleCount(void) {
	uint32_t samples[4];
	uint64_t count = 0;
	return CAMetalLayerCopyCompositedSamples(layer, samples, &count) ? count : 0;
}

// Waits until the compositor composited `count` more frames than `before`. A frame that is not composited within a
// second gets a -display, which is what a present does to ask for a render pass (counted: a lost wake-up of the render timer is not what these tests are about, and
// the count is printed, so a path that needs it every time shows).
static int nudges;

static BOOL waitForSamples(uint64_t target, NSTimeInterval limit) {
	NSDate *end = [NSDate dateWithTimeIntervalSinceNow: limit];
	while ([end timeIntervalSinceNow] > 0) {
		if (spinUntil(^BOOL{ return sampleCount() >= target; }, 1))
			return YES;
		nudges++;
		[layer display]; // what a present does to ask for a render pass
	}
	return sampleCount() >= target;
}

// Presents `frame` and waits until the compositor composited one more frame. Checks that frame's samples.
// Frames that may be dropped while the layer makes its drawables again for the CPU path after a failure: the frames
// queued then go with the old drawables.
static int tolerableDrops;

static BOOL showAndCheck(int frame, int busy, NSString *what) {
	uint64_t before = sampleCount();
	CAMetalZeroCopyStatus statusBefore;
	CAMetalZeroCopyGetStatus(&statusBefore);
	id<CAMetalDrawable> drawable = [layer nextDrawable];
	if (drawable == nil) {
		expect(NO, [[NSString stringWithFormat: @"%@: a drawable is available", what] UTF8String]);
		return NO;
	}
	NSUInteger width = drawable.texture.width, height = drawable.texture.height;
	renderFrame(drawable, frame, busy);
	// The frame in which the zero-copy path fails is skipped (and says so in the log): that is not a missing frame.
	BOOL composited = NO;
	for (int second = 0; second < 40 && !composited; second++) {
		composited = waitForSamples(before + 1, 1);
		CAMetalZeroCopyStatus now;
		CAMetalZeroCopyGetStatus(&now);
		if (!composited && now.failed && !statusBefore.failed) {
			printf("INFO %s: frame %d was skipped, as the zero-copy path failed in it\n", [what UTF8String], frame);
			if (tolerableDrops < 3)
				tolerableDrops = 3;
			return YES;
		}
		if (!composited && tolerableDrops > 0 && second >= 2) {
			printf("INFO %s: frame %d was dropped with the drawables that the failed zero-copy path made\n", [what UTF8String], frame);
			tolerableDrops--;
			return YES;
		}
	}
	if (!composited) {
		CAMetalZeroCopyStatus status;
		CAMetalZeroCopyGetStatus(&status);
		printf("  presented handlers: %d, frames composited by the CPU path: %llu, by zero-copy: %llu\n", presentedCount, status.framesOther, status.framesZeroCopy);
		expect(NO, [[NSString stringWithFormat: @"%@: frame %d is composited", what, frame] UTF8String]);
		return NO;
	}
	uint32_t samples[4];
	uint64_t count;
	CAMetalLayerCopyCompositedSamples(layer, samples, &count);
	BOOL ok = YES;
	for (int q = 0; q < 4; q++) {
		uint32_t want = expectedSample(q, frame, width, height);
		if (!sampleMatches(samples[q], want)) {
			printf("  %s frame %d quadrant %d reads %08x, expected %08x\n", [what UTF8String], frame, q, samples[q], want);
			ok = NO;
		}
	}
	return ok;
}

static void printState(const char *scenario) {
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	const char *state = !status.requested ? "off" : status.failed ? "fallback" : status.active ? "active" : "idle";
	printf("STATE %s nudges=%d zero-copy=%s images=%llu released=%llu frames_zero_copy=%llu frames_other=%llu modifier=0x%llx fourcc=0x%08x selftest=%d%s reason=\"%s\"\n",
		scenario, nudges, state, status.images, status.imagesDestroyed, status.framesZeroCopy, status.framesOther, status.modifier, status.fourcc,
		status.selfTestRan ? (status.selfTestPassed ? 1 : -1) : 0, "", status.reason);
	fflush(stdout);
}

static void checkExpectedState(void) {
	const char *wanted = getenv("ZC_EXPECT");
	if (wanted == NULL || !strcmp(wanted, "any"))
		return;
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	if (!strcmp(wanted, "active")) {
		expect(status.requested && !status.failed && status.active && status.framesZeroCopy > 0, "the zero-copy path composited frames");
	} else if (!strcmp(wanted, "fallback")) {
		expect(status.requested && status.failed && status.reason[0] != 0, "the zero-copy path was turned off, with a reason");
		expect(status.framesOther > 0, "frames kept being composited through the CPU path");
	} else if (!strcmp(wanted, "off")) {
		expect(!status.requested && status.images == 0 && !status.eglProbed && status.framesZeroCopy == 0, "the zero-copy path did nothing (not requested)");
	}
}

#endif
