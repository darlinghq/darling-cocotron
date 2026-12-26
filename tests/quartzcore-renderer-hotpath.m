/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Verifies QuartzCore CARenderer / CALayer / CALayerContext fast paths:
 *   1. Lazy CALayer _animations / _hasAnyAnimations and non-nil empty animationKeys.
 *   2. CALayerContext skips eager _textureId allocation on empty container layers.
 *   3. Flat background/border fast paths, rounded masks, geometryFlipped,
 *      bounds.origin scroll offset, sublayerTransform, transform rotation,
 *      and CABasicAnimation interpolation produce exact pixels.
 *   4. Masked layers clipped outside the viewport or parent scissor cull their
 *      entire subtree (0 _drawLayerContents calls while culled, 1 when visible).
 *   5. 100-frame 300-layer render benchmark measures wall time and bounded heap growth.
 *
 * No ARC.
 */
#define GL_GLEXT_PROTOTYPES
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach_time.h>
#include <malloc/malloc.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

@interface CALayer (HotpathPrivateProbe)
- (NSNumber *) _textureId;
- (BOOL) _drawLayerContents: (CGRect) bounds opacity: (CGFloat) opacity;
@end

@interface CALayerContext : NSObject
- (id) initWithFrame: (CGRect) rect;
- (void) setLayer: (CALayer *) layer;
- (CGLContextObj) glContext;
- (void) invalidate;
- (void) _drawLayerTree: (CALayer *) layer
                 inRect: (CGRect) rect
            topRowFirst: (BOOL) topRowFirst;
@end

enum { kW = 128, kH = 128 };
static int failures = 0;

static void check(const char *name, BOOL ok)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", name);
	if (!ok)
		failures++;
}

static double nowMs(void)
{
	static mach_timebase_info_data_t tb;
	if (tb.denom == 0)
		mach_timebase_info(&tb);
	return (double) mach_absolute_time() * (double) tb.numer / (double) tb.denom / 1e6;
}

static const GLubyte *px(const GLubyte *buf, int x, int y)
{
	return buf + 4 * (y * kW + x);
}

static BOOL isRGBA(const GLubyte *p, int r, int g, int b, int tol)
{
	return abs((int) p[0] - r) <= tol &&
	       abs((int) p[1] - g) <= tol &&
	       abs((int) p[2] - b) <= tol;
}

static CALayer *makeColorLayer(CGRect frame, CGFloat r, CGFloat g, CGFloat b, CGFloat a)
{
	CALayer *l = [CALayer layer];
	l.anchorPoint = CGPointZero;
	l.position = frame.origin;
	l.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
	CGColorRef c = CGColorCreateGenericRGB(r, g, b, a);
	l.backgroundColor = c;
	CGColorRelease(c);
	return l;
}

@interface CountingCustomLayer : CALayer
{
@public
	int drawCalls;
}
@end

@implementation CountingCustomLayer
- (BOOL) _drawLayerContents: (CGRect) bounds opacity: (CGFloat) opacity
{
	(void) bounds;
	(void) opacity;
	drawCalls++;
	return YES;
}
@end

static void renderAndRead(CARenderer *renderer, GLubyte *out)
{
	glMatrixMode(GL_PROJECTION);
	glLoadIdentity();
	glOrtho(0, kW, 0, kH, -1, 1);
	glMatrixMode(GL_MODELVIEW);
	glLoadIdentity();
	[renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
	[renderer render];
	[renderer endFrame];
	glFinish();
	glReadPixels(0, 0, kW, kH, GL_RGBA, GL_UNSIGNED_BYTE, out);
}

static void testLayerAnimationsAndEmptyTextures(void)
{
	CALayer *plain = [CALayer layer];
	NSArray *keys = [plain animationKeys];
	check("layer-animationKeys-nonnil-empty", keys != nil && [keys count] == 0);
	check("layer-animationForKey-nil-when-empty", [plain animationForKey: @"opacity"] == nil);

	/* Empty container layers rendered via CALayerContext must not eagerly allocate GL textures,
	 * while sibling layers with contents must allocate their GL texture cleanly. */
	CALayerContext *layerCtx = [[CALayerContext alloc] initWithFrame: CGRectMake(0, 0, kW, kH)];
	check("layer-context-created", layerCtx != nil && [layerCtx glContext] != NULL);
	if (layerCtx == nil || [layerCtx glContext] == NULL) {
		[layerCtx invalidate];
		[layerCtx release];
		return;
	}

	CGLContextObj ctxObj = [layerCtx glContext];
	CGLSetCurrentContext(ctxObj);
	GLuint ctxFbo = 0, ctxRbo = 0;
	glGenFramebuffers(1, &ctxFbo);
	glBindFramebuffer(GL_FRAMEBUFFER, ctxFbo);
	glGenRenderbuffers(1, &ctxRbo);
	glBindRenderbuffer(GL_RENDERBUFFER, ctxRbo);
	glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, kW, kH);
	glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, ctxRbo);
	check("layer-context-fbo-complete", glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);

	CALayer *ctxRoot = makeColorLayer(CGRectMake(0, 0, kW, kH), 0, 0, 0, 1);
	CALayer *emptyContainer = [CALayer layer];
	emptyContainer.anchorPoint = CGPointZero;
	emptyContainer.position = CGPointMake(10, 10);
	emptyContainer.bounds = CGRectMake(0, 0, 40, 40);
	[ctxRoot addSublayer: emptyContainer];

	const uint32_t pix = 0xFF00FF00;
	CGColorSpaceRef imgCS = CGColorSpaceCreateDeviceRGB();
	CGContextRef bmp = CGBitmapContextCreate((void *) &pix, 1, 1, 8, 4, imgCS,
	                                         kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
	CGImageRef img = CGBitmapContextCreateImage(bmp);
	CALayer *imageLayer = [CALayer layer];
	imageLayer.anchorPoint = CGPointZero;
	imageLayer.position = CGPointMake(60, 10);
	imageLayer.bounds = CGRectMake(0, 0, 20, 20);
	imageLayer.contents = (id) img;
	[ctxRoot addSublayer: imageLayer];

	[layerCtx setLayer: ctxRoot];
	[layerCtx _drawLayerTree: ctxRoot inRect: CGRectMake(0, 0, kW, kH) topRowFirst: NO];
	glFinish();

	check("empty-container-layer-no-gl-texture-id", [emptyContainer _textureId] == nil);
	check("contents-layer-allocates-gl-texture-id", [imageLayer _textureId] != nil);

	glBindFramebuffer(GL_FRAMEBUFFER, 0);
	glDeleteRenderbuffers(1, &ctxRbo);
	glDeleteFramebuffers(1, &ctxFbo);
	CGLSetCurrentContext(NULL);
	[layerCtx invalidate];
	[layerCtx release];
	CGImageRelease(img);
	CGContextRelease(bmp);
	CGColorSpaceRelease(imgCS);
}

int main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	[NSApplication sharedApplication];

	testLayerAnimationsAndEmptyTextures();

	CGLPixelFormatAttribute attrs[] = {0};
	CGLPixelFormatObj format = NULL;
	GLint screens = 0;
	CGLContextObj glCtx = NULL;
	BOOL okCGL = CGLChoosePixelFormat(attrs, &format, &screens) == kCGLNoError &&
	             CGLCreateContext(format, NULL, &glCtx) == kCGLNoError &&
	             CGLSetCurrentContext(glCtx) == kCGLNoError;
	check("cgl-context-ready", okCGL);
	if (!okCGL) {
		if (glCtx != NULL) CGLReleaseContext(glCtx);
		if (format != NULL) CGLReleasePixelFormat(format);
		[pool drain];
		return 1;
	}

	GLuint fbo = 0, rbo = 0;
	glGenFramebuffers(1, &fbo);
	glBindFramebuffer(GL_FRAMEBUFFER, fbo);
	glGenRenderbuffers(1, &rbo);
	glBindRenderbuffer(GL_RENDERBUFFER, rbo);
	glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, kW, kH);
	glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, rbo);
	BOOL okFBO = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
	check("offscreen-fbo-complete", okFBO);
	if (!okFBO) {
		glBindFramebuffer(GL_FRAMEBUFFER, 0);
		glDeleteRenderbuffers(1, &rbo);
		glDeleteFramebuffers(1, &fbo);
		CGLSetCurrentContext(NULL);
		CGLReleaseContext(glCtx);
		CGLReleasePixelFormat(format);
		[pool drain];
		return 1;
	}
	glViewport(0, 0, kW, kH);
	glPixelStorei(GL_PACK_ALIGNMENT, 1);

	CARenderer *renderer = [[CARenderer alloc] initWithCGLContext: glCtx options: nil];
	GLubyte *buf = calloc(4, kW * kH);

	/* 1. Flat background & border + bounds.origin + geometryFlipped + transform rotation + sublayerTransform */
	CALayer *root = makeColorLayer(CGRectMake(0, 0, kW, kH), 0, 0, 0, 1);
	renderer.layer = root;

	CALayer *flatBox = makeColorLayer(CGRectMake(10, 10, 40, 30), 0, 1, 0, 1);
	CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
	flatBox.borderColor = red;
	flatBox.borderWidth = 4;
	[root addSublayer: flatBox];

	/* Container with bounds.origin=(50,50) shifts child at (60,60) -> (10,10) in container. */
	CALayer *scroll = makeColorLayer(CGRectMake(60, 10, 50, 50), 0.1, 0.1, 0.1, 1);
	scroll.bounds = CGRectMake(50, 50, 50, 50);
	scroll.masksToBounds = YES;
	CALayer *scrolledChild = makeColorLayer(CGRectMake(60, 60, 20, 20), 0, 0, 1, 1);
	[scroll addSublayer: scrolledChild];
	[root addSublayer: scroll];

	/* Rotated 90 deg around center (x,y) -> (-y, x): a (20x6) bar rotated 90 deg around center at (30, 80). */
	CALayer *rot = makeColorLayer(CGRectMake(20, 77, 20, 6), 1, 1, 0, 1);
	rot.anchorPoint = CGPointMake(0.5, 0.5);
	rot.position = CGPointMake(30, 80);
	rot.transform = CATransform3DMakeRotation(M_PI_2, 0, 0, 1);
	[root addSublayer: rot];

	/* sublayerTransform 2x scale around center of (80, 80, 20, 20) moves 10x10 child from (0,0) -> (70,70)..(90,90). */
	CALayer *subScaleContainer = makeColorLayer(CGRectMake(80, 80, 20, 20), 0, 0, 0, 0);
	subScaleContainer.anchorPoint = CGPointMake(0.5, 0.5);
	subScaleContainer.position = CGPointMake(90, 90);
	subScaleContainer.sublayerTransform = CATransform3DMakeScale(2.0, 2.0, 1.0);
	CALayer *scaledChild = makeColorLayer(CGRectMake(0, 0, 10, 10), 0, 1, 1, 1);
	[subScaleContainer addSublayer: scaledChild];
	[root addSublayer: subScaleContainer];

	renderAndRead(renderer, buf);
	check("flat-border-outer-red", isRGBA(px(buf, 12, 12), 255, 0, 0, 8));
	check("flat-background-center-green", isRGBA(px(buf, 30, 25), 0, 255, 0, 8));
	check("scrolled-child-blue-inside-bounds-origin", isRGBA(px(buf, 80, 30), 0, 0, 255, 8));
	check("rotated-bar-yellow-vertical", isRGBA(px(buf, 30, 88), 255, 255, 0, 8) && isRGBA(px(buf, 38, 80), 0, 0, 0, 8));
	check("sublayer-transform-2x-cyan", isRGBA(px(buf, 75, 75), 0, 255, 255, 8));

	/* 1b. geometryFlipped: child at y=0 in flipped container lands at the top of container (y=114..120). */
	CALayer *flippedHost = makeColorLayer(CGRectMake(40, 100, 20, 20), 0, 0, 0, 1);
	flippedHost.geometryFlipped = YES;
	CALayer *flippedTop = makeColorLayer(CGRectMake(0, 0, 20, 6), 1, 0.5, 0, 1);
	[flippedHost addSublayer: flippedTop];
	[root addSublayer: flippedHost];
	renderAndRead(renderer, buf);
	check("geometry-flipped-child-at-top",
	      isRGBA(px(buf, 50, 117), 255, 128, 0, 10) && isRGBA(px(buf, 50, 103), 0, 0, 0, 8));

	/* 2. Rounded masksToBounds still renders rounded corners cleanly. */
	CALayer *roundedClip = makeColorLayer(CGRectMake(60, 65, 24, 24), 1, 0, 1, 1);
	roundedClip.masksToBounds = YES;
	roundedClip.cornerRadius = 10;
	[root addSublayer: roundedClip];
	renderAndRead(renderer, buf);
	check("rounded-mask-center-magenta", isRGBA(px(buf, 72, 77), 255, 0, 255, 8));
	check("rounded-mask-corner-clipped", isRGBA(px(buf, 60, 65), 0, 0, 0, 8));

	/* 3. Offscreen / scissor-culled masked subtree skips _drawLayerContents entirely until moved in. */
	CALayer *offscreenMask = makeColorLayer(CGRectMake(500, 500, 40, 40), 0, 0, 0, 1);
	offscreenMask.masksToBounds = YES;
	CountingCustomLayer *customChild = [[CountingCustomLayer alloc] init];
	customChild.anchorPoint = CGPointZero;
	customChild.position = CGPointZero;
	customChild.bounds = CGRectMake(0, 0, 40, 40);
	[offscreenMask addSublayer: customChild];
	[root addSublayer: offscreenMask];

	customChild->drawCalls = 0;
	renderAndRead(renderer, buf);
	check("culled-offscreen-mask-skips-subtree-draw", customChild->drawCalls == 0);

	/* Clipped inside parent's scissor on screen. */
	CALayer *onscreenMask = makeColorLayer(CGRectMake(10, 100, 20, 20), 0, 0, 0, 1);
	onscreenMask.masksToBounds = YES;
	offscreenMask.position = CGPointMake(30, 0);
	[offscreenMask removeFromSuperlayer];
	[onscreenMask addSublayer: offscreenMask];
	[root addSublayer: onscreenMask];
	customChild->drawCalls = 0;
	renderAndRead(renderer, buf);
	check("culled-parent-scissor-skips-subtree-draw", customChild->drawCalls == 0);

	/* Move back inside visible scissor -> draws once. */
	offscreenMask.position = CGPointMake(0, 0);
	customChild->drawCalls = 0;
	renderAndRead(renderer, buf);
	check("visible-mask-draws-subtree-once", customChild->drawCalls == 1);

	/* 4. Active CABasicAnimation on opacity still interpolates correctly. */
	CALayer *animLayer = makeColorLayer(CGRectMake(95, 100, 20, 20), 1, 1, 1, 1);
	CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath: @"opacity"];
	fade.fromValue = [NSNumber numberWithDouble: 0.0];
	fade.toValue = [NSNumber numberWithDouble: 0.5];
	fade.duration = 1000.0;
	fade.beginTime = CACurrentMediaTime() - 500.0;
	fade.removedOnCompletion = NO;
	[animLayer addAnimation: fade forKey: @"opacity"];
	[root addSublayer: animLayer];
	renderAndRead(renderer, buf);
	const GLubyte *ap = px(buf, 105, 110);
	check("animated-opacity-interpolated", ap[0] > 40 && ap[0] < 160);
	[animLayer removeAllAnimations];

	/* 5. Benchmark 100 frames of a 300-layer tree (200 visible + 100 clipped-out). */
	CALayer *benchRoot = makeColorLayer(CGRectMake(0, 0, kW, kH), 0, 0, 0, 1);
	renderer.layer = benchRoot;
	for (int i = 0; i < 200; i++) {
		CALayer *v = makeColorLayer(CGRectMake((i * 7) % 100, (i * 11) % 100, 16, 16), 0.2, 0.4, 0.8, 1);
		if ((i & 3) == 0) {
			v.borderColor = red;
			v.borderWidth = 1;
		}
		[benchRoot addSublayer: v];
	}
	CALayer *offBucket = makeColorLayer(CGRectMake(600, 0, 50, 50), 0, 0, 0, 1);
	offBucket.masksToBounds = YES;
	[benchRoot addSublayer: offBucket];
	for (int i = 0; i < 98; i++) {
		CALayer *h = makeColorLayer(CGRectMake(0, 0, 20, 20), 0.5, 0.5, 0.5, 1);
		[offBucket addSublayer: h];
	}

	/* Warm once before timing/heap delta. */
	renderAndRead(renderer, buf);

	malloc_statistics_t stBefore, stAfter;
	malloc_zone_statistics(NULL, &stBefore);
	double t0 = nowMs();
	for (int f = 0; f < 100; f++) {
		[renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
		[renderer render];
		[renderer endFrame];
	}
	glFinish();
	double elapsedMs = nowMs() - t0;
	malloc_zone_statistics(NULL, &stAfter);
	size_t heapDelta = stAfter.size_in_use > stBefore.size_in_use
	                   ? (stAfter.size_in_use - stBefore.size_in_use) : 0;
	printf("BENCH qc-render-100x300-ms=%.2f heap-delta=%zu\n", elapsedMs, heapDelta);
	check("bench-bounded-heap-delta", heapDelta < 1024 * 1024);

	free(buf);
	[customChild release];
	[renderer release];
	CGColorRelease(red);
	glBindFramebuffer(GL_FRAMEBUFFER, 0);
	glDeleteRenderbuffers(1, &rbo);
	glDeleteFramebuffers(1, &fbo);
	CGLSetCurrentContext(NULL);
	CGLReleaseContext(glCtx);
	CGLReleasePixelFormat(format);
	[pool drain];
	printf("RESULT %s (%d failures)\n", failures == 0 ? "ALL PASS" : "FAILED", failures);
	return failures == 0 ? 0 : 1;
}
