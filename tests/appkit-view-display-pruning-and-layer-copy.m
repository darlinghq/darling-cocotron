/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Verifies two NSView display fast paths:
 *   1. Subtree display pruning via _hasDescendantNeedsDisplay: clean subtrees
 *      are skipped during _viewWillDrawDirty and displayIfNeeded* walks, while
 *      dynamic addSubview:, partial displayIfNeededInRect:, viewWillDraw/drawRect:
 *      re-dirtying, and displayIfNeededIgnoringOpacity with an empty-rect dirty
 *      child all preserve correctness.
 *   2. Layer-backed redraw copy path: partial-rect redraws copy previous layer
 *      contents with kCGBlendModeCopy (preserving premultiplied alpha), multi-rect
 *      unions spanning full bounds still preserve the untouched middle, and
 *      single-rect full-bounds redraws skip the redundant previous-image copy
 *      while still starting from a cleared bitmap.
 *
 * No ARC.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>

static int failures = 0;
static int totalNeedsDisplayChecks = 0;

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

@interface CountingView : NSView
{
@public
	int drawCount;
	int willDrawCount;
	NSView *dirtyInWillDraw;
	NSView *dirtyInDrawRect;
	BOOL didDirtyInDrawRect;
	BOOL throwOnDraw;
}
@end

@implementation CountingView
- (BOOL) needsDisplay
{
	totalNeedsDisplayChecks++;
	return [super needsDisplay];
}

- (void) viewWillDraw
{
	willDrawCount++;
	if (dirtyInWillDraw != nil) {
		NSView *target = dirtyInWillDraw;
		dirtyInWillDraw = nil;
		[target setNeedsDisplay: YES];
	}
	[super viewWillDraw];
}

- (void) drawRect: (NSRect) rect
{
	(void) rect;
	if (throwOnDraw) {
		throwOnDraw = NO;
		[NSException raise: @"TestDrawException" format: @"simulated draw failure"];
	}
	drawCount++;
	if (dirtyInDrawRect != nil && !didDirtyInDrawRect) {
		didDirtyInDrawRect = YES;
		[dirtyInDrawRect setNeedsDisplay: YES];
	}
}
@end

typedef enum {
	LayerModeInitial = 0,
	LayerModeRightGreen = 1,
	LayerModeDirtyYellow = 2,
	LayerModeSmallCyan = 3,
	LayerModeNoOp = 4
} LayerPaintMode;

@interface LayerPaintView : NSView
{
@public
	LayerPaintMode mode;
	int drawCount;
}
@end

@implementation LayerPaintView
- (void) drawRect: (NSRect) rect
{
	drawCount++;
	if (mode == LayerModeInitial) {
		[[NSColor colorWithDeviceRed: 1.0 green: 0.0 blue: 0.0 alpha: 0.5] set];
		NSRectFill(NSMakeRect(0, 0, 100, 100));
		[[NSColor colorWithDeviceRed: 0.0 green: 0.0 blue: 1.0 alpha: 1.0] set];
		NSRectFill(NSMakeRect(100, 0, 100, 100));
	} else if (mode == LayerModeRightGreen) {
		[[NSColor colorWithDeviceRed: 0.0 green: 1.0 blue: 0.0 alpha: 1.0] set];
		NSRectFill(NSMakeRect(100, 0, 100, 100));
	} else if (mode == LayerModeDirtyYellow) {
		[[NSColor colorWithDeviceRed: 1.0 green: 1.0 blue: 0.0 alpha: 1.0] set];
		NSRectFill(rect);
	} else if (mode == LayerModeSmallCyan) {
		[[NSColor colorWithDeviceRed: 0.0 green: 1.0 blue: 1.0 alpha: 1.0] set];
		NSRectFill(NSMakeRect(0, 0, 40, 40));
	}
}
@end

@interface ClippedGStateLayerView : LayerPaintView
@end

@implementation ClippedGStateLayerView
- (void) setUpGState
{
	CGContextRef ctx = [[NSGraphicsContext currentContext] graphicsPort];
	CGContextClipToRect(ctx, CGRectMake(0, 0, 100, 100));
}
@end

static void readPixelPremulRGBA(CGImageRef image, int x, int y, unsigned char out[4])
{
	out[0] = out[1] = out[2] = out[3] = 0;
	if (image == NULL)
		return;
	size_t w = CGImageGetWidth(image);
	size_t h = CGImageGetHeight(image);
	if (x < 0 || y < 0 || (size_t) x >= w || (size_t) y >= h)
		return;
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	unsigned char *buf = calloc(w * h, 4);
	CGContextRef ctx = CGBitmapContextCreate(buf, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
	CGContextSetBlendMode(ctx, kCGBlendModeCopy);
	CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image);
	/* CGBitmapContext row 0 is top (CGImage top), whereas AppKit unflipped y=0 is bottom */
	size_t row = (h - 1) - (size_t) y;
	const unsigned char *p = buf + (row * w + (size_t) x) * 4;
	out[0] = p[0];
	out[1] = p[1];
	out[2] = p[2];
	out[3] = p[3];
	CGContextRelease(ctx);
	CGColorSpaceRelease(cs);
	free(buf);
}

static void testPruning(void)
{
	NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 200)
	                                            styleMask: NSWindowStyleMaskTitled
	                                              backing: NSBackingStoreBuffered
	                                                defer: NO];
	CountingView *root = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)];
	[root setWantsLayer: YES];
	[win setContentView: root];
	[win orderFront: nil];

	CountingView *branches[20];
	CountingView *targetLeaf = nil;
	CountingView *siblingLeaf = nil;

	for (int b = 0; b < 20; b++) {
		branches[b] = [[CountingView alloc] initWithFrame: NSMakeRect(b * 20, 0, 20, 200)];
		[root addSubview: branches[b]];
		for (int l = 0; l < 20; l++) {
			CountingView *leaf = [[CountingView alloc] initWithFrame: NSMakeRect(0, l * 10, 20, 10)];
			[branches[b] addSubview: leaf];
			if (b == 19 && l == 19)
				targetLeaf = leaf;
			if (b == 0 && l == 0)
				siblingLeaf = leaf;
			[leaf release];
		}
		[branches[b] release];
	}

	/* Initial display clears all 421 views. */
	[root displayIfNeeded];

	/* 1. Single dirty leaf in a 421-view tree should prune clean branches. */
	totalNeedsDisplayChecks = 0;
	targetLeaf->drawCount = 0;
	siblingLeaf->drawCount = 0;
	[targetLeaf setNeedsDisplay: YES];
	[root displayIfNeeded];
	printf("INFO single-leaf-checks=%d\n", totalNeedsDisplayChecks);
	check("pruning-target-leaf-drawn", targetLeaf->drawCount == 1 && siblingLeaf->drawCount == 0);
	check("pruning-skips-clean-subtrees", totalNeedsDisplayChecks <= 100);

	/* Benchmark 200 single-leaf displayIfNeeded cycles. */
	double t0 = nowMs();
	for (int i = 0; i < 200; i++) {
		[targetLeaf setNeedsDisplay: YES];
		[root displayIfNeeded];
	}
	double pruneMs = nowMs() - t0;
	printf("BENCH pruning-200x421-ms=%.2f\n", pruneMs);

	/* 2. Dynamic addSubview: of a pre-dirty leaf and of a container holding a dirty grandchild. */
	CountingView *freshLeaf = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
	[branches[5] addSubview: freshLeaf];
	[root displayIfNeeded];
	check("dynamic-add-dirty-leaf", freshLeaf->drawCount == 1);
	[freshLeaf release];

	CountingView *subContainer = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
	[subContainer setNeedsDisplay: NO];
	CountingView *grandchild = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
	[subContainer addSubview: grandchild];
	[branches[6] addSubview: subContainer];
	[root displayIfNeeded];
	check("dynamic-add-dirty-grandchild", grandchild->drawCount == 1);
	[grandchild release];
	[subContainer release];

	/* 3. displayIfNeededInRect: on left half must not clear dirty flag for sibling on right half. */
	siblingLeaf->drawCount = 0;
	targetLeaf->drawCount = 0;
	[siblingLeaf setNeedsDisplay: YES];
	[targetLeaf setNeedsDisplay: YES];
	[root displayIfNeededInRect: NSMakeRect(0, 0, 100, 200)];
	check("partial-display-draws-left-only", siblingLeaf->drawCount == 1 && targetLeaf->drawCount == 0);
	[root displayIfNeeded];
	check("partial-display-preserves-right-dirty", targetLeaf->drawCount == 1);

	/* 4. viewWillDraw re-dirtying a later sibling and drawRect: re-dirtying an earlier sibling. */
	CountingView *sibA = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
	CountingView *sibB = [[CountingView alloc] initWithFrame: NSMakeRect(10, 0, 10, 10)];
	CountingView *pairParent = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 20, 10)];
	[pairParent addSubview: sibA];
	[pairParent addSubview: sibB];
	[root addSubview: pairParent];
	[root displayIfNeeded];

	sibA->drawCount = 0;
	sibB->drawCount = 0;
	sibA->dirtyInWillDraw = sibB;
	[sibA setNeedsDisplay: YES];
	[root displayIfNeeded];
	check("viewWillDraw-re-dirties-sibling", sibA->drawCount == 1 && sibB->drawCount == 1);

	sibA->drawCount = 0;
	sibB->drawCount = 0;
	sibB->dirtyInDrawRect = sibA;
	sibB->didDirtyInDrawRect = NO;
	[sibB setNeedsDisplay: YES];
	[root displayIfNeeded];
	[root displayIfNeeded];
	check("drawRect-re-dirties-earlier-sibling", sibB->drawCount == 1 && sibA->drawCount == 1);
	[sibA release];
	[sibB release];
	[pairParent release];

	/* 5. displayIfNeededIgnoringOpacity with an empty-visibleRect dirty child keeps parent's dirty-descendant bit. */
	CountingView *emptyParent = [[CountingView alloc] initWithFrame: NSZeroRect];
	CountingView *emptyChild = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)];
	[emptyParent addSubview: emptyChild];
	[root addSubview: emptyParent];
	[root displayIfNeededIgnoringOpacity];
	emptyChild->drawCount = 0;
	[emptyChild setNeedsDisplay: YES];
	[root displayIfNeededIgnoringOpacity];
	check("empty-child-not-drawn-while-parent-zero-rect", emptyChild->drawCount == 0 && [emptyChild needsDisplay]);
	[emptyParent setFrame: NSMakeRect(0, 0, 40, 40)];
	[emptyParent setNeedsDisplay: NO];
	[root displayIfNeededIgnoringOpacity];
	check("empty-child-still-drawn-after-parent-resize", emptyChild->drawCount == 1);
	[emptyChild release];
	[emptyParent release];

	/* 6. Exception in a subview's drawRect: must preserve _hasDescendantNeedsDisplay for remaining siblings. */
	CountingView *exParent = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)];
	CountingView *thrower = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)];
	CountingView *survivor = [[CountingView alloc] initWithFrame: NSMakeRect(20, 0, 20, 20)];
	[exParent addSubview: thrower];
	[exParent addSubview: survivor];
	[root addSubview: exParent];
	[root displayIfNeeded];

	thrower->drawCount = 0;
	survivor->drawCount = 0;
	thrower->throwOnDraw = YES;
	[thrower setNeedsDisplay: YES];
	[survivor setNeedsDisplay: YES];
	BOOL caught = NO;
	@try {
		[root displayIfNeeded];
	} @catch (NSException *e) {
		caught = YES;
	}
	check("exception-thrown-during-draw", caught && survivor->drawCount == 0);
	[root displayIfNeeded];
	check("exception-preserves-dirty-descendant-for-retry", thrower->drawCount == 1 && survivor->drawCount == 1);
	[thrower release];
	[survivor release];
	[exParent release];

	/* 7. Keyed archive round-trip (initWithCoder:) preserves dirty-descendant propagation. */
	CountingView *archParent = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 30, 30)];
	CountingView *archChild = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 15, 15)];
	[archParent addSubview: archChild];
	NSData *archived = [NSKeyedArchiver archivedDataWithRootObject: archParent];
	CountingView *decodedParent = [NSKeyedUnarchiver unarchiveObjectWithData: archived];
	CountingView *decodedChild = (CountingView *) [[decodedParent subviews] firstObject];
	[decodedParent setNeedsDisplay: NO];
	[root addSubview: decodedParent];
	[root displayIfNeeded];
	check("keyed-unarchive-draws-dirty-child", decodedChild != nil && decodedChild->drawCount == 1);
	[archChild release];
	[archParent release];

	[win orderOut: nil];
	[win close];
	[root release];
}

static void testLayerCopy(void)
{
	NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 200, 100)
	                                            styleMask: NSWindowStyleMaskTitled
	                                              backing: NSBackingStoreBuffered
	                                                defer: NO];
	LayerPaintView *view = [[LayerPaintView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
	[view setWantsLayer: YES];
	[win setContentView: view];
	[win orderFront: nil];

	/* 1. Initial full-bounds draw: left semi-transparent red (a=0.5), right solid blue. */
	view->mode = LayerModeInitial;
	[view setNeedsDisplay: YES];
	[view displayIfNeeded];

	CGImageRef img = (CGImageRef) [[view layer] contents];
	unsigned char pLeft[4], pRight[4], pMid[4];
	readPixelPremulRGBA(img, 50, 50, pLeft);
	readPixelPremulRGBA(img, 150, 50, pRight);
	check("layer-initial-left-semitransparent-red",
	      pLeft[0] >= 120 && pLeft[0] <= 135 && pLeft[1] == 0 && pLeft[2] == 0 &&
	      pLeft[3] >= 120 && pLeft[3] <= 135);
	check("layer-initial-right-blue",
	      pRight[0] == 0 && pRight[1] == 0 && pRight[2] == 255 && pRight[3] == 255);

	/* 2. Partial-rect redraw of right half only: left half must keep exact premul alpha. */
	view->mode = LayerModeRightGreen;
	[view setNeedsDisplayInRect: NSMakeRect(100, 0, 100, 100)];
	[view displayIfNeeded];
	img = (CGImageRef) [[view layer] contents];
	readPixelPremulRGBA(img, 50, 50, pLeft);
	readPixelPremulRGBA(img, 150, 50, pRight);
	check("layer-partial-preserves-semitransparent-left",
	      pLeft[0] >= 120 && pLeft[0] <= 135 && pLeft[1] == 0 && pLeft[2] == 0 &&
	      pLeft[3] >= 120 && pLeft[3] <= 135);
	check("layer-partial-updates-right-green",
	      pRight[0] == 0 && pRight[1] == 255 && pRight[2] == 0 && pRight[3] == 255);

	/* 3. Two disjoint dirty rects whose union is full bounds and uniArea <= 1.5 * sumArea:
	 *    displayIfNeeded coalesces them into one full-bounds displayRect: call with rectsCount == 2,
	 *    so the untouched middle strip (x=90..110) must survive. */
	view->mode = LayerModeDirtyYellow;
	[view setNeedsDisplayInRect: NSMakeRect(0, 0, 90, 100)];
	[view setNeedsDisplayInRect: NSMakeRect(110, 0, 90, 100)];
	[view displayIfNeeded];
	img = (CGImageRef) [[view layer] contents];
	readPixelPremulRGBA(img, 10, 50, pLeft);
	readPixelPremulRGBA(img, 105, 50, pMid);
	readPixelPremulRGBA(img, 190, 50, pRight);
	check("layer-multirect-draws-edges-yellow",
	      pLeft[0] == 255 && pLeft[1] == 255 && pLeft[2] == 0 &&
	      pRight[0] == 255 && pRight[1] == 255 && pRight[2] == 0);
	check("layer-multirect-preserves-untouched-middle",
	      pMid[0] == 0 && pMid[1] == 255 && pMid[2] == 0 && pMid[3] == 255);

	/* 4. Full-bounds redraw drawing only (0,0,40,40) must clear old green pixels at (150,50). */
	view->mode = LayerModeSmallCyan;
	[view setNeedsDisplay: YES];
	[view displayIfNeeded];
	img = (CGImageRef) [[view layer] contents];
	readPixelPremulRGBA(img, 20, 20, pLeft);
	readPixelPremulRGBA(img, 150, 50, pRight);
	check("layer-full-redraw-draws-cyan",
	      pLeft[0] == 0 && pLeft[1] == 255 && pLeft[2] == 255 && pLeft[3] == 255);
	check("layer-full-redraw-clears-stale-pixels",
	      pRight[0] == 0 && pRight[1] == 0 && pRight[2] == 0 && pRight[3] == 0);

	/* 5. Small bounds (_bounds.size < _frame.size): pixels outside bounds must survive full-bounds redraw. */
	view->mode = LayerModeInitial;
	[view setNeedsDisplay: YES];
	[view displayIfNeeded];
	[view setBoundsSize: NSMakeSize(100, 100)];
	view->mode = LayerModeSmallCyan;
	[view setNeedsDisplay: YES];
	[view displayIfNeeded];
	img = (CGImageRef) [[view layer] contents];
	readPixelPremulRGBA(img, 150, 50, pRight);
	check("layer-small-bounds-preserves-outside-frame-pixels",
	      pRight[0] == 0 && pRight[1] == 0 && pRight[2] == 255 && pRight[3] == 255);
	[view setBoundsSize: NSMakeSize(200, 100)];

	/* 6. Custom setUpGState that clips to left half: right half must survive full-bounds redraw. */
	ClippedGStateLayerView *clipped = [[ClippedGStateLayerView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
	[clipped setWantsLayer: YES];
	[win setContentView: clipped];
	/* Seed right half directly on layer contents so clipped setUpGState cannot have drawn it. */
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef seedCtx = CGBitmapContextCreate(NULL, 200, 100, 8, 0, cs,
	                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
	CGContextSetRGBFillColor(seedCtx, 0.0, 0.0, 1.0, 1.0);
	CGContextFillRect(seedCtx, CGRectMake(0, 0, 200, 100));
	CGImageRef seedImg = CGBitmapContextCreateImage(seedCtx);
	[[clipped layer] setContents: (id) seedImg];
	CGImageRelease(seedImg);
	CGContextRelease(seedCtx);
	CGColorSpaceRelease(cs);

	clipped->mode = LayerModeSmallCyan;
	[clipped setNeedsDisplay: YES];
	[clipped displayIfNeeded];
	img = (CGImageRef) [[clipped layer] contents];
	readPixelPremulRGBA(img, 150, 50, pRight);
	check("layer-custom-setUpGState-preserves-outside-clip",
	      pRight[0] == 0 && pRight[1] == 0 && pRight[2] == 255 && pRight[3] == 255);
	[win setContentView: view];
	[clipped release];

	/* Benchmark 100 full-bounds and 100 partial-rect redraws on a 512x512 layer. */
	[win setContentSize: NSMakeSize(512, 512)];
	[view setFrame: NSMakeRect(0, 0, 512, 512)];
	view->mode = LayerModeInitial;
	[view setNeedsDisplay: YES];
	[view displayIfNeeded];

	view->mode = LayerModeNoOp;
	double t0 = nowMs();
	for (int i = 0; i < 100; i++) {
		[view setNeedsDisplay: YES];
		[view displayIfNeeded];
	}
	double fullMs = nowMs() - t0;

	/* Seed semi-transparent pixels so partial copy exercises the alpha path. */
	view->mode = LayerModeInitial;
	[view setNeedsDisplay: YES];
	[view displayIfNeeded];
	view->mode = LayerModeNoOp;
	t0 = nowMs();
	for (int i = 0; i < 100; i++) {
		[view setNeedsDisplayInRect: NSMakeRect(0, 0, 16, 16)];
		[view displayIfNeeded];
	}
	double partialMs = nowMs() - t0;
	printf("BENCH layer-512x512-100-full-ms=%.2f partial-ms=%.2f\n", fullMs, partialMs);

	[win orderOut: nil];
	[win close];
	[view release];
}

int main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	[NSApplication sharedApplication];
	testPruning();
	testLayerCopy();
	[pool drain];
	printf("RESULT %s (%d failures)\n", failures == 0 ? "ALL PASS" : "FAILED", failures);
	return failures == 0 ? 0 : 1;
}
