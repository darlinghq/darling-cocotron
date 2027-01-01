// Copyright (C) 2026 Lubos Dolezel
//
// -[CALayer setContentsChanged] tells a layer that the IOSurface (or image) it already shows was
// written to in place: the next render shows the new pixels, even when the writer did not lock the
// surface, so its seed did not move. Software that hands a layer one surface and redraws into it
// (a frame stream) calls it after each frame. The method is declared in public WebKit sources
// (Source/WebCore/PAL/pal/spi/cocoa/QuartzCoreSPI.h), where it is used this way.
// Needs a GL-capable backend (Wayland or X11). Exit 0: correct.
#define GL_GLEXT_PROTOTYPES 1
#import <AppKit/AppKit.h>
#import <IOSurface/IOSurface.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#define SIZE 8

@interface CALayer (ContentsChanged)
- (void)setContentsChanged;
@end

static int failures;

static void fill(IOSurfaceRef surface, uint8_t r, uint8_t g, uint8_t b)
{
	uint8_t *base = IOSurfaceGetBaseAddress(surface);
	size_t stride = IOSurfaceGetBytesPerRow(surface);
	for (int y = 0; y < SIZE; y++) {
		for (int x = 0; x < SIZE; x++) {
			uint8_t *p = base + y * stride + x * 4;
			p[0] = b;
			p[1] = g;
			p[2] = r;
			p[3] = 255;
		}
	}
}

static BOOL shows(CARenderer *renderer, uint8_t r, uint8_t g, uint8_t b)
{
	[renderer render];
	glFinish();
	uint8_t got[4] = {0};
	glReadPixels(SIZE / 2, SIZE / 2, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, got);
	printf("pixel %u %u %u\n", got[0], got[1], got[2]);
	return abs(got[0] - r) <= 4 && abs(got[1] - g) <= 4 && abs(got[2] - b) <= 4;
}

#define CHECK(cond, what) do { if (!(cond)) { printf("FAIL: %s\n", what); failures++; } } while (0)

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSRect frame = NSMakeRect(0, 0, SIZE, SIZE);
		NSWindow *window = [[NSWindow alloc] initWithContentRect:frame styleMask:NSBorderlessWindowMask
			backing:NSBackingStoreBuffered defer:NO];
		NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame:frame];
		[window setContentView:view];
		[view release];
		NSOpenGLContext *context = [view openGLContext];
		if (context == nil || [context CGLContextObj] == NULL) {
			puts("FAIL: no OpenGL context");
			return 2;
		}
		[view lockFocus];
		glViewport(0, 0, SIZE, SIZE);
		glMatrixMode(GL_PROJECTION);
		glLoadIdentity();
		glOrtho(0, SIZE, 0, SIZE, -1, 1);
		glMatrixMode(GL_MODELVIEW);
		glLoadIdentity();
		glPixelStorei(GL_PACK_ALIGNMENT, 1);

		NSDictionary *properties = @{
			(id) kIOSurfaceWidth: @SIZE,
			(id) kIOSurfaceHeight: @SIZE,
			(id) kIOSurfaceBytesPerElement: @4,
			(id) kIOSurfacePixelFormat: @((uint32_t) 'BGRA'),
		};
		IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef) properties);
		CHECK(surface != NULL, "IOSurfaceCreate");
		if (surface == NULL)
			return 1;
		IOSurfaceLock(surface, 0, NULL);
		fill(surface, 240, 20, 10);
		IOSurfaceUnlock(surface, 0, NULL);

		CALayer *layer = [CALayer layer];
		layer.anchorPoint = CGPointZero;
		layer.position = CGPointZero;
		layer.bounds = CGRectMake(0, 0, SIZE, SIZE);
		layer.contents = (id) surface;

		CARenderer *renderer = [CARenderer rendererWithCGLContext:[context CGLContextObj] options:nil];
		renderer.bounds = CGRectMake(0, 0, SIZE, SIZE);
		renderer.layer = layer;
		CHECK(shows(renderer, 240, 20, 10), "the layer shows its surface");

		// Written without a lock: the seed stays as it was.
		uint32_t seed = IOSurfaceGetSeed(surface);
		fill(surface, 10, 200, 30);
		CHECK(IOSurfaceGetSeed(surface) == seed, "an unlocked write keeps the seed");

		CHECK([layer respondsToSelector:@selector(setContentsChanged)], "CALayer responds to setContentsChanged");
		if ([layer respondsToSelector:@selector(setContentsChanged)]) {
			[layer setContentsChanged];
			CHECK(shows(renderer, 10, 200, 30), "after setContentsChanged the layer shows the new pixels");
		}
		layer.contents = nil;
		CFRelease(surface);
		[view unlockFocus];
	}
	if (failures == 0)
		puts("PASS: setContentsChanged shows pixels written into the layer's surface");
	return failures ? 1 : 0;
}
