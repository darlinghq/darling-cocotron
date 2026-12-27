/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Implicit actions: a layer outside a window-hosted layer tree never animates
 * a property change (with or without an explicit transaction), a layer in a
 * window-hosted tree does, and explicit animations always work.
 * Observed on macOS 26.7.3 and 10.14.4 (see MC12 in MAC-EVIDENCE.md).
 *
 * Needs a display (Xvfb is enough) for the hosted case. The standalone cases
 * need none.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
	if (!ok) {
		fprintf(stderr, "FAIL: %s\n", what);
		failures++;
	}
}

static BOOL sameFunction(CAMediaTimingFunction *function, NSString *name) {
	CAMediaTimingFunction *other = [CAMediaTimingFunction functionWithName: name];
	for (size_t i = 0; function != nil && i < 4; i++) {
		float a[2], b[2];
		[function getControlPointAtIndex: i values: a];
		[other getControlPointAtIndex: i values: b];
		if (a[0] != b[0] || a[1] != b[1])
			return NO;
	}
	return function != nil;
}

int main(void) {
	@autoreleasepool {
		CALayer *a = [CALayer layer];
		a.opacity = 0.5;
		a.position = CGPointMake(10, 10);
		a.bounds = CGRectMake(0, 0, 20, 20);
		expect([a animationKeys].count == 0, "standalone layer: no implicit animation");
		expect([a actionForKey: @"opacity"] == nil, "standalone layer: actionForKey is nil");

		CALayer *b = [CALayer layer];
		[CATransaction begin];
		b.opacity = 0.5;
		[CATransaction commit];
		expect([b animationKeys].count == 0,
			"standalone layer: no implicit animation inside an explicit transaction");

		CALayer *root = [CALayer layer];
		CALayer *sub = [CALayer layer];
		[root addSublayer: sub];
		sub.opacity = 0.5;
		expect([sub animationKeys].count == 0, "sublayer of a standalone root: none");

		CALayer *m = [CALayer layer];
		[m addAnimation: [CABasicAnimation animationWithKeyPath: @"opacity"] forKey: @"manual"];
		expect([[m animationKeys] containsObject: @"manual"], "explicit addAnimation works");

		[NSApplication sharedApplication];
		NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 60, 60)
			styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
		[w setReleasedWhenClosed: NO];
		NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 60, 60)];
		host.layer = [CALayer layer];
		host.wantsLayer = YES;
		w.contentView = host;
		CALayer *hs = [CALayer layer];
		[host.layer addSublayer: hs];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
		hs.opacity = 0.5;
		expect([hs actionForKey: @"opacity"] != nil, "hosted sublayer: actionForKey non-nil");
		expect([[hs animationKeys] containsObject: @"opacity"], "hosted sublayer: implicit animation added");

		// An implicit animation eases by the default curve, or by the transaction's.
		// tests/quartzcore-animation-timing-function.m checks the same without a window.
		CAMediaTimingFunction *function = [(CAAnimation *) [hs actionForKey: @"opacity"] timingFunction];
		expect(sameFunction(function, kCAMediaTimingFunctionDefault),
			"hosted sublayer: the implicit action has the default timing function");
		CALayer *other = [CALayer layer];
		[host.layer addSublayer: other];
		[CATransaction flush];
		[CATransaction begin];
		[CATransaction setAnimationTimingFunction:
			[CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionEaseIn]];
		other.opacity = 0.25;
		[CATransaction commit];
		function = [[other animationForKey: @"opacity"] timingFunction];
		expect(sameFunction(function, kCAMediaTimingFunctionEaseIn),
			"hosted sublayer: the transaction's timing function replaces the default");

		CALayer *paused = [CALayer layer];
		paused.speed = 0;
		paused.timeOffset = 1;
		paused.opacity = 0;
		[host.layer addSublayer: paused];
		[CATransaction flush];
		[CATransaction begin];
		[CATransaction setAnimationDuration: 4];
		paused.opacity = 1;
		[CATransaction commit];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
		paused.timeOffset = 3;
		[CATransaction flush];
		float half = [(CALayer *) [paused presentationLayer] opacity];
		fprintf(stderr, "implicit animation half way: %.4f\n", half);
		expect(half > 0.79 && half < 0.815, "hosted sublayer: the implicit animation eases");

		CALayer *detached = [CALayer layer];
		detached.opacity = 0.5;
		expect([detached animationKeys].count == 0,
			"standalone layer while a window exists: still no animation");
		[w close];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
