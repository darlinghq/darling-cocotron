// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The layer of a flipped view: what AppKit leaves to the application.
 *
 * For a program linked against SDK 10.7 or earlier, macOS 10.14.4 gives the layer a flipped view
 * owns (made by wantsLayer, or set with -setLayer:) geometryFlipped and contentsAreFlipped NO, and
 * AppKit never changes the geometryFlipped an application gives a layer it set: set to YES it
 * stays YES across a resize of the view, of its superview and a move of the view, and cleared it
 * stays NO. Its frame is the view's frame with the anchor point (0, 0) under a plain superview.
 * (A program linked against SDK 10.8 or later, on macOS 10.14.4 and 26.7.3, has the view keep
 * geometryFlipped of such a layer equal to its own flipping, so the application's value is
 * replaced: appkit-layer-flipped-geometry-sdk checks that layout, appkit-layer-flipped-superview.m
 * the old layout of the subviews' layers, and this test is linked against SDK 10.7 or earlier, as
 * the default recipe's SDK 10.6 is; see the QUIRK at layersUseGeometryFlipped in NSView.m.)
 * Sublayers added by the application are left alone.
 *
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

static int failures;

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
	[CATransaction flush];
}

static void expectFlags(const char *what, CALayer *layer, BOOL geometryFlipped, BOOL contentsFlipped)
{
	BOOL ok = [layer isGeometryFlipped] == geometryFlipped && [layer contentsAreFlipped] == contentsFlipped;
	printf("%s %s: geometryFlipped %d contentsAreFlipped %d (expected %d %d)\n", ok ? "PASS" : "FAIL", what,
	       [layer isGeometryFlipped], [layer contentsAreFlipped], geometryFlipped, contentsFlipped);
	if (!ok)
		failures++;
}

static void expectFrame(const char *what, CALayer *layer, CGRect frame)
{
	CGRect f = [layer frame];
	CGPoint a = [layer anchorPoint];
	BOOL ok = fabs(f.origin.x - frame.origin.x) < 0.01 && fabs(f.origin.y - frame.origin.y) < 0.01 &&
	          fabs(f.size.width - frame.size.width) < 0.01 && fabs(f.size.height - frame.size.height) < 0.01 &&
	          a.x == 0 && a.y == 0;
	printf("%s %s: frame {%g,%g,%g,%g} anchor {%g,%g} (expected {%g,%g,%g,%g} {0,0})\n", ok ? "PASS" : "FAIL", what,
	       f.origin.x, f.origin.y, f.size.width, f.size.height, a.x, a.y, frame.origin.x, frame.origin.y,
	       frame.size.width, frame.size.height);
	if (!ok)
		failures++;
}

int main(void)
{
	// The layout checked here is the one of a program linked against SDK 10.7 or earlier; later SDKs get the layout
	// appkit-layer-flipped-geometry-sdk checks.
	if (dyld_get_program_sdk_version() >= 0x000a0800) {
		printf("SKIP: linked against SDK 10.8 or later\n");
		return 0;
	}
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 200)
		                                               styleMask:NSWindowStyleMaskTitled
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
		[window setContentView:root];
		[root setWantsLayer:YES];

		// the backing layer of a flipped view
		FlippedView *backed = [[[FlippedView alloc] initWithFrame:NSMakeRect(10, 20, 60, 40)] autorelease];
		[root addSubview:backed];
		[backed setWantsLayer:YES];
		// a custom layer set on a flipped view, with a sublayer of the application's
		FlippedView *flipped = [[[FlippedView alloc] initWithFrame:NSMakeRect(20, 20, 100, 100)] autorelease];
		CALayer *custom = [CALayer layer];
		CALayer *sublayer = [CALayer layer];
		[sublayer setFrame:CGRectMake(5, 10, 20, 10)];
		[custom addSublayer:sublayer];
		[root addSubview:flipped];
		[flipped setLayer:custom];
		[flipped setWantsLayer:YES];
		[window orderFront:nil];
		spin(0.5);

		expectFlags("backing layer of a flipped view", [backed layer], NO, NO);
		expectFlags("custom layer set on a flipped view", custom, NO, NO);
		CGRect s = [sublayer frame];
		BOOL kept = s.origin.x == 5 && s.origin.y == 10 && s.size.width == 20 && s.size.height == 10;
		printf("%s sublayer of the custom layer keeps its frame {%g,%g,%g,%g}\n", kept ? "PASS" : "FAIL", s.origin.x,
		       s.origin.y, s.size.width, s.size.height);
		if (!kept)
			failures++;

		// the application flips the layer itself: AppKit leaves it
		[custom setGeometryFlipped:YES];
		spin(0.3);
		expectFlags("application set geometryFlipped", custom, YES, YES);
		[flipped setFrameSize:NSMakeSize(120, 90)];
		spin(0.3);
		expectFlags("after the view was resized", custom, YES, YES);
		expectFrame("custom layer after the resize", custom, CGRectMake(20, 20, 120, 90));
		[root setFrameSize:NSMakeSize(220, 220)];
		spin(0.3);
		expectFlags("after the superview was resized", custom, YES, YES);
		[custom setGeometryFlipped:NO];
		[flipped setFrameOrigin:NSMakePoint(30, 30)];
		spin(0.3);
		expectFlags("application cleared geometryFlipped, view moved", custom, NO, NO);
		expectFrame("custom layer after the move", custom, CGRectMake(30, 30, 120, 90));

		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
