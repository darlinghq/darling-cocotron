/*
 * Copyright (C) 2026 Darling contributors
 *
 * CALayer.mask: the alpha channel of the mask layer (with its sublayers) decides which part of a layer
 * shows. The mask is in the coordinates of the layer and applies to its background, contents, border and
 * sublayers, also outside of its bounds. Checked with CARenderer and with -renderInContext:.
 *
 * Everything here is public API, so the same program runs on macOS:
 *   clang -framework Foundation -framework CoreGraphics -framework QuartzCore -framework OpenGL quartzcore-layer-mask.m
 *
 * No ARC, no window.
 */
#define GL_GLEXT_PROTOTYPES
#define GL_SILENCE_DEPRECATION
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>

// Declared in the macOS SDK; not in Darling's CARenderer yet.
@interface NSObject (UpdateRect)
- (void) addUpdateRect: (CGRect) rect;
@end

enum { W = 64, H = 64 };
static int failures;
static CGLContextObj gl;

static CALayer *box(CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
	CALayer *layer = [CALayer layer];
	const CGFloat parts[4] = {r, g, b, a};
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGColorRef color = CGColorCreate(space, parts);
	layer.anchorPoint = CGPointZero;
	layer.position = CGPointMake(x, y);
	layer.bounds = CGRectMake(0, 0, w, h);
	layer.backgroundColor = color;
	CGColorRelease(color);
	CGColorSpaceRelease(space);
	return layer;
}

/* Rows from the bottom, RGBA. */
static void renderWithCARenderer(CALayer *layer, unsigned char *out) {
	CALayer *root = [CALayer layer];
	root.anchorPoint = CGPointZero;
	root.bounds = CGRectMake(0, 0, W, H);
	[root addSublayer: layer];
	CARenderer *renderer = [CARenderer rendererWithCGLContext: gl options: nil];
	[CATransaction begin];
	[CATransaction setDisableActions: YES];
	renderer.layer = root;
	renderer.bounds = root.bounds;
	[CATransaction commit];
	[CATransaction flush];
	glViewport(0, 0, W, H);
	glMatrixMode(GL_PROJECTION);
	glLoadIdentity();
	glOrtho(0, W, 0, H, -1, 1);
	glMatrixMode(GL_MODELVIEW);
	glLoadIdentity();
	glClearColor(0, 0, 0, 0);
	glClear(GL_COLOR_BUFFER_BIT);
	[renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
	if ([renderer respondsToSelector: @selector(addUpdateRect:)])
		[(id) renderer addUpdateRect: root.bounds];
	[renderer render];
	[renderer endFrame];
	glFinish();
	glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, out);
	[layer removeFromSuperlayer];
	renderer.layer = nil;
}

static void renderInContext(CALayer *layer, unsigned char *out) {
	CALayer *root = [CALayer layer];
	root.anchorPoint = CGPointZero;
	root.bounds = CGRectMake(0, 0, W, H);
	[root addSublayer: layer];
	unsigned char *rows = calloc(W * H, 4);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(rows, W, H, 8, 4 * W, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
	[root renderInContext: context];
	CGContextRelease(context);
	CGColorSpaceRelease(space);
	for (int y = 0; y < H; y++)
		memcpy(out + 4 * W * y, rows + 4 * W * (H - 1 - y), 4 * W);
	free(rows);
	[layer removeFromSuperlayer];
}

typedef struct {
	int x, y, r, g, b;
} Pixel;

static void checkPixels(const char *name, CALayer *layer, int count, const Pixel *pixels) {
	unsigned char out[W * H * 4];
	for (int pass = 0; pass < 2; pass++) {
		if (pass == 0)
			renderWithCARenderer(layer, out);
		else
			renderInContext(layer, out);
		for (int i = 0; i < count; i++) {
			const Pixel *p = &pixels[i];
			const unsigned char *c = out + 4 * (W * p->y + p->x);
			BOOL ok = abs(c[0] - p->r) <= 3 && abs(c[1] - p->g) <= 3 && abs(c[2] - p->b) <= 3;
			if (!ok)
				failures++;
			printf("%s %s %s (%d,%d) got %d,%d,%d want %d,%d,%d\n", ok ? "PASS" : "FAIL",
			       pass == 0 ? "CARenderer" : "renderInContext", name, p->x, p->y, c[0], c[1], c[2], p->r, p->g, p->b);
		}
	}
}
#define CHECK(name, layer, ...) \
	do { \
		const Pixel pixels[] = {__VA_ARGS__}; \
		checkPixels(name, layer, sizeof(pixels) / sizeof(pixels[0]), pixels); \
	} while (0)

static void expect(const char *name, BOOL ok) {
	if (!ok)
		failures++;
	printf("%s %s\n", ok ? "PASS" : "FAIL", name);
}

int main(void) {
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	setbuf(stdout, NULL);
	CGLPixelFormatAttribute attributes[] = {kCGLPFAColorSize, (CGLPixelFormatAttribute) 32, (CGLPixelFormatAttribute) 0};
	CGLPixelFormatObj format = NULL;
	GLint n = 0;
	CGLChoosePixelFormat(attributes, &format, &n);
	if (format == NULL || CGLCreateContext(format, NULL, &gl) != kCGLNoError) {
		printf("SKIP no OpenGL context\n");
		return 77;
	}
	CGLSetCurrentContext(gl);
	GLuint framebuffer, renderbuffer;
	glGenFramebuffers(1, &framebuffer);
	glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
	glGenRenderbuffers(1, &renderbuffer);
	glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
	glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, W, H);
	glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);

	CALayer *layer = box(8, 8, 40, 40, 1, 0, 0, 1);
	CHECK("no-mask", layer, {12, 12, 255, 0, 0}, {40, 12, 255, 0, 0}, {60, 12, 0, 0, 0});

	// Only the alpha channel of the mask counts, not its color.
	layer.mask = box(0, 0, 20, 40, 0, 1, 0, 1);
	CHECK("part", layer, {12, 12, 255, 0, 0}, {26, 12, 255, 0, 0}, {30, 12, 0, 0, 0}, {40, 12, 0, 0, 0});

	layer.mask = box(0, 0, 40, 40, 0, 0, 0, 0.5);
	CHECK("alpha", layer, {12, 12, 128, 0, 0});

	layer.mask = box(0, 0, 40, 40, 0, 0, 0, 1);
	layer.mask.opacity = 0.5;
	CHECK("mask-opacity", layer, {12, 12, 128, 0, 0});

	layer.mask = box(0, 0, 40, 40, 0, 0, 0, 0);
	CHECK("clear", layer, {12, 12, 0, 0, 0});

	layer.mask = box(0, 0, 40, 40, 0, 0, 0, 1);
	layer.mask.hidden = YES;
	CHECK("hidden", layer, {12, 12, 0, 0, 0});

	// The sublayers of the mask belong to it.
	layer.mask = [CALayer layer];
	[layer.mask addSublayer: box(0, 0, 10, 40, 0, 0, 0, 1)];
	[layer.mask addSublayer: box(30, 0, 10, 40, 0, 0, 0, 1)];
	CHECK("mask-sublayers", layer, {12, 12, 255, 0, 0}, {28, 12, 0, 0, 0}, {42, 12, 255, 0, 0});

	// The mask applies to the sublayers, also where they leave the bounds, and to the border.
	layer = box(8, 8, 20, 20, 1, 0, 0, 1);
	[layer addSublayer: box(10, 10, 40, 10, 0, 0, 1, 1)];
	layer.mask = box(0, 0, 30, 40, 0, 0, 0, 1);
	CHECK("sublayers", layer, {10, 10, 255, 0, 0}, {20, 22, 0, 0, 255}, {34, 22, 0, 0, 255}, {42, 22, 0, 0, 0});

	layer = box(8, 8, 40, 40, 1, 0, 0, 1);
	layer.borderWidth = 4;
	CGColorRef green = CGColorCreateGenericRGB(0, 1, 0, 1);
	layer.borderColor = green;
	CGColorRelease(green);
	layer.mask = box(0, 0, 20, 40, 0, 0, 0, 1);
	CHECK("border", layer, {20, 20, 255, 0, 0}, {46, 20, 0, 0, 0});

	// The mask is in the coordinates of the bounds.
	layer = box(8, 8, 40, 40, 1, 0, 0, 1);
	layer.bounds = CGRectMake(100, 0, 40, 40);
	layer.mask = box(100, 0, 20, 40, 0, 0, 0, 1);
	CHECK("bounds-origin", layer, {12, 12, 255, 0, 0}, {40, 12, 0, 0, 0});

	// With what the layer clips itself.
	layer = box(8, 8, 40, 40, 1, 0, 0, 1);
	layer.masksToBounds = YES;
	layer.cornerRadius = 20;
	layer.mask = box(0, 0, 20, 40, 0, 0, 0, 1);
	CHECK("rounded", layer, {9, 9, 0, 0, 0}, {20, 28, 255, 0, 0}, {40, 28, 0, 0, 0});

	// Over other content, and one mask in another.
	layer = box(0, 0, 64, 64, 0, 0, 1, 1);
	CALayer *inner = box(8, 8, 40, 40, 1, 0, 0, 1);
	inner.mask = box(0, 0, 20, 40, 0, 0, 0, 1);
	[layer addSublayer: inner];
	CHECK("over", layer, {12, 12, 255, 0, 0}, {40, 12, 0, 0, 255}, {60, 12, 0, 0, 255});
	layer.mask = box(0, 0, 64, 20, 0, 0, 0, 1);
	CHECK("nested", layer, {12, 12, 255, 0, 0}, {40, 12, 0, 0, 255}, {12, 30, 0, 0, 0}, {40, 30, 0, 0, 0});

	// The sublayer transform applies to the mask too (macOS 26, not documented).
	layer = box(0, 0, 40, 40, 1, 0, 0, 1);
	layer.sublayerTransform = CATransform3DMakeTranslation(20, 0, 0);
	layer.mask = box(0, 0, 20, 40, 0, 0, 0, 1);
	CHECK("sublayer-transform", layer, {10, 10, 0, 0, 0}, {30, 10, 255, 0, 0});

	// A mask with an image whose upper half is opaque, alone and in a flipped layer.
	unsigned char *half = calloc(40 * 40, 4);
	memset(half, 255, 40 * 20 * 4);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(half, 40, 40, 8, 160, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
	CGImageRef image = CGBitmapContextCreateImage(context);
	for (int flipped = 0; flipped < 2; flipped++) {
		layer = box(8, 8, 40, 40, 1, 0, 0, 1);
		layer.geometryFlipped = flipped;
		layer.mask = box(0, 0, 40, 40, 0, 0, 0, 0);
		layer.mask.contents = (id) image;
		CHECK(flipped ? "image-flipped" : "image", layer, {12, 40, 255, 0, 0}, {12, 12, 0, 0, 0});
		CALayer *child = box(0, 0, 40, 40, 0, 0, 0, 0);
		child.contents = (id) image;
		layer.mask = box(0, 0, 40, 40, 0, 0, 0, 0);
		[layer.mask addSublayer: child];
		CHECK(flipped ? "image-in-mask-flipped" : "image-in-mask", layer, {12, 40, 255, 0, 0}, {12, 12, 0, 0, 0});
		expect("contentsAreFlipped of a mask", [layer.mask contentsAreFlipped] == flipped && [child contentsAreFlipped] == flipped);
	}
	CGImageRelease(image);
	CGContextRelease(context);
	CGColorSpaceRelease(space);
	free(half);

	layer = box(8, 8, 40, 40, 1, 0, 0, 1);
	layer.mask = box(0, 0, 20, 40, 0, 0, 0, 1);
	layer.mask = nil;
	CHECK("removed", layer, {40, 12, 255, 0, 0});

	// The layer is the superlayer of its mask, but does not list it.
	CALayer *mask = [CALayer layer], *other = [CALayer layer];
	layer.mask = mask;
	expect("superlayer of the mask", mask.superlayer == layer && layer.sublayers.count == 0);
	[mask removeFromSuperlayer];
	expect("mask removed from its superlayer", layer.mask == nil && mask.superlayer == nil);
	layer.mask = mask;
	[other addSublayer: mask];
	expect("mask moved to another layer", layer.mask == nil && mask.superlayer == other);
	[mask removeFromSuperlayer];
	layer.mask = mask;
	layer.mask = other;
	expect("mask replaced", mask.superlayer == nil && other.superlayer == layer);
	layer.mask = nil;
	expect("mask set to nil", other.superlayer == nil);
	layer.mask = mask;
	[layer addSublayer: mask];
	expect("mask made a sublayer", layer.mask == nil && mask.superlayer == layer && layer.sublayers.count == 1);
	layer.mask = other;
	layer.sublayers = [NSArray arrayWithObject: other];
	expect("mask set as the sublayers", layer.mask == nil && other.superlayer == layer && layer.sublayers.count == 1);
	// A mask that only the layer owns.
	mask = [CALayer new];
	layer.mask = mask;
	[mask release];
	[mask removeFromSuperlayer];
	expect("mask with one owner removed", layer.mask == nil);

	printf("%s\n", failures == 0 ? "OK" : "FAILED");
	[pool drain];
	return failures != 0;
}
