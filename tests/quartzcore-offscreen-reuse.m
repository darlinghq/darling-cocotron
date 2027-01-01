/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Rounded and masked layers are drawn through textures that later passes use again. Nothing that an
 * earlier pass drew may show in a later one: not within a frame, not in the next frame, not after the
 * drawable changes its size. Also prints how long a frame with many small rounded layers takes.
 *
 * No ARC.
 */
#define GL_GLEXT_PROTOTYPES
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>

@interface CALayerContext : NSObject
- (id) initWithFrame: (CGRect) rect;
- (void) setLayer: (CALayer *) layer;
- (CGLContextObj) glContext;
- (void) invalidate;
- (void) _drawLayerTree: (CALayer *) layer inRect: (CGRect) rect topRowFirst: (BOOL) topRowFirst;
@end

static int failures;

static double now(void)
{
	mach_timebase_info_data_t tb;
	mach_timebase_info(&tb);
	return mach_absolute_time() * (double) tb.numer / tb.denom / 1e6;
}

static CALayer *box(CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r, CGFloat g, CGFloat b, CGFloat radius)
{
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGFloat c[4] = {r, g, b, 1};
	CGColorRef color = CGColorCreate(space, c);
	CALayer *layer = [CALayer layer];
	layer.frame = CGRectMake(x, y, w, h);
	layer.backgroundColor = color;
	layer.cornerRadius = radius;
	layer.masksToBounds = radius > 0;
	CGColorRelease(color);
	CGColorSpaceRelease(space);
	return layer;
}

static int width, height;

static void draw(CALayerContext *context, CALayer *root)
{
	[CATransaction flush];
	[CATransaction setDisableActions: YES]; /* for the next changes */
	[context _drawLayerTree: root inRect: CGRectMake(0, 0, width, height) topRowFirst: NO];
	glFinish();
}

static void expect(int line, int x, int y, int r, int g, int b)
{
	GLubyte p[4] = {0};
	glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, p);
	if (abs(p[0] - r) > 2 || abs(p[1] - g) > 2 || abs(p[2] - b) > 2) {
		printf("FAIL line %d: (%d, %d) is %d %d %d, not %d %d %d\n", line, x, y, p[0], p[1], p[2], r, g, b);
		failures++;
	}
}
#define EXPECT(x, y, r, g, b) expect(__LINE__, x, y, r, g, b)

static CALayerContext *contextOfSize(int w, int h, CALayer *root)
{
	CALayerContext *context = [[CALayerContext alloc] initWithFrame: CGRectMake(0, 0, w, h)];
	width = w;
	height = h;
	[context setLayer: root];
	CGLSetCurrentContext([context glContext]);
	GLuint framebuffer, renderbuffer;
	glGenFramebuffers(1, &framebuffer);
	glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
	glGenRenderbuffers(1, &renderbuffer);
	glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
	glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, 1280, 800);
	glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
	return context;
}

int main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	[NSApplication sharedApplication];
	[CATransaction setDisableActions: YES];

	CALayer *root = box(0, 0, 200, 200, 1, 1, 1, 0);
	CALayerContext *context = contextOfSize(200, 200, root);

	/* A red layer that fills its box, then one at the same place that draws in a corner only. */
	CALayer *red = box(20, 20, 60, 60, 1, 0, 0, 10);
	[root addSublayer: red];
	draw(context, root);
	EXPECT(50, 50, 255, 0, 0);
	EXPECT(21, 21, 255, 255, 255);

	CALayer *part = box(20, 20, 60, 60, 0, 0, 0, 10);
	part.backgroundColor = NULL;
	[part addSublayer: box(0, 0, 30, 30, 0, 0, 1, 0)];
	[root replaceSublayer: red with: part];
	draw(context, root);
	EXPECT(35, 35, 0, 0, 255);
	EXPECT(65, 65, 255, 255, 255);

	/* Both in one frame, the second over the first's place moved aside. */
	red.position = CGPointMake(150, 50);
	[root insertSublayer: red below: part];
	draw(context, root);
	EXPECT(150, 50, 255, 0, 0);
	EXPECT(65, 65, 255, 255, 255);
	EXPECT(35, 35, 0, 0, 255);

	/* A rounded layer in a rounded one, partly outside. */
	CALayer *outer = box(20, 100, 80, 80, 0, 1, 0, 16);
	CALayer *inner = box(40, 40, 80, 80, 1, 0, 1, 16);
	[outer addSublayer: inner];
	[root addSublayer: outer];
	for (int i = 0; i < 3; i++)
		draw(context, root);
	EXPECT(40, 120, 0, 255, 0);
	EXPECT(80, 160, 255, 0, 255);
	EXPECT(110, 170, 255, 255, 255);
	EXPECT(61, 141, 0, 255, 0);

	/* A mask that covers half of a layer. */
	CALayer *masked = box(120, 120, 60, 60, 0, 0, 1, 0);
	masked.mask = box(0, 0, 30, 60, 0, 0, 0, 0);
	[root addSublayer: masked];
	for (int i = 0; i < 3; i++) {
		draw(context, root);
		EXPECT(135, 150, 0, 0, 255);
		EXPECT(165, 150, 255, 255, 255);
		EXPECT(150, 50, 255, 0, 0);
	}

	/* A turned layer reaches further than its frame did, and nothing of it stays. */
	red.transform = CATransform3DMakeRotation(M_PI / 4, 0, 0, 1);
	draw(context, root);
	EXPECT(150, 50 + 34, 255, 0, 0);
	EXPECT(150 + 27, 50 + 27, 255, 255, 255);
	red.transform = CATransform3DIdentity;
	draw(context, root);
	EXPECT(150, 50 + 34, 255, 255, 255);
	EXPECT(150, 50, 255, 0, 0);

	/* More sizes than textures are kept for, back and forth. */
	for (int i = 0; i < 12; i++) {
		int side = 180 + 5 * (i % 6);
		width = height = side;
		glViewport(0, 0, side, side);
		draw(context, root);
	}
	[context invalidate];
	[context release];

	/* The cost: 60 pictures of 32 points in a large drawable. */
	CALayer *big = box(0, 0, 1280, 800, 1, 1, 1, 0);
	for (int i = 0; i < 60; i++)
		[big addSublayer: box(10 + 60 * (i % 20), 10 + 60 * (i / 20), 32, 32, 0, 0.5, 0, 16)];
	context = contextOfSize(1280, 800, big);
	draw(context, big);
	EXPECT(26, 26, 0, 128, 0);
	EXPECT(11, 11, 255, 255, 255);
	double start = now();
	for (int i = 0; i < 20; i++)
		draw(context, big);
	printf("frame with 60 small rounded layers: %.2f ms\n", (now() - start) / 20);
	[context invalidate];
	[context release];

	puts(failures ? "FAIL" : "PASS");
	[pool release];
	return failures != 0;
}
