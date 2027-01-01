// Copyright (C) 2026 Lubos Dolezel
//
// An animation that jumps between its values, as a blinking text cursor has, needs a frame per jump and
// not one per screen refresh. Every value still shows, a change of another layer is drawn at once in
// between, and an animation that runs smoothly still gets its frames.
//
// Frames are counted at CALayerContext's -renderLayerTree:. Needs a display server.
// Exit 2: no window system; otherwise the number of failures.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { printf("FAIL %d: ", __LINE__); printf(__VA_ARGS__); putchar('\n'); failures++; } } while (0)

static unsigned frames, lit, dark;
static double lastFrame;
static CALayer *cursor;
static IMP original;

static void counted(id self, SEL sel, id layer)
{
	((void (*)(id, SEL, id)) original)(self, sel, layer);
	frames++;
	lastFrame = CACurrentMediaTime();
	if ([[cursor presentationLayer] opacity] > 0.5)
		lit++;
	else
		dark++;
}

static void run(double seconds)
{
	frames = lit = dark = 0;
	NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
	while ([end timeIntervalSinceNow] > 0) {
		NSAutoreleasePool *pool = [NSAutoreleasePool new];
		NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
		if (event != nil)
			[NSApp sendEvent: event];
		[pool drain];
	}
}

static CAKeyframeAnimation *blink(double duration, float repeat)
{
	CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath: @"opacity"];
	animation.values = [NSArray arrayWithObjects: [NSNumber numberWithInt: 1], [NSNumber numberWithInt: 0], nil];
	animation.keyTimes = [NSArray arrayWithObjects: [NSNumber numberWithInt: 0], [NSNumber numberWithDouble: 0.5], [NSNumber numberWithInt: 1], nil];
	animation.calculationMode = kCAAnimationDiscrete;
	animation.duration = duration;
	animation.repeatCount = repeat;
	return animation;
}

int main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	if ([NSApplication sharedApplication] == nil || [NSScreen mainScreen] == nil)
		return 2;
	Method method = class_getInstanceMethod(NSClassFromString(@"CALayerContext"), NSSelectorFromString(@"renderLayerTree:"));
	if (method == NULL)
		return 2;
	original = method_setImplementation(method, (IMP) counted);

	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200) styleMask: NSTitledWindowMask
	                                                 backing: NSBackingStoreBuffered defer: NO];
	NSView *view = [window contentView];
	[view setWantsLayer: YES];
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGFloat components[4] = {0, 0, 0, 1};
	CGColorRef black = CGColorCreate(space, components);
	cursor = [CALayer layer];
	cursor.frame = CGRectMake(50, 50, 2, 16);
	cursor.backgroundColor = black;
	CALayer *other = [CALayer layer];
	other.frame = CGRectMake(100, 50, 20, 20);
	other.backgroundColor = black;
	[[view layer] addSublayer: cursor];
	[[view layer] addSublayer: other];
	[window orderFront: nil];
	run(1);

	[cursor addAnimation: blink(0.4, HUGE_VALF) forKey: @"blink"];
	run(0.3);
	run(2);
	printf("blinking for 2 s: %u frames, %u lit, %u dark\n", frames, lit, dark);
	CHECK(frames >= 8 && frames <= 24, "%u frames for 10 jumps", frames);
	CHECK(lit >= 4 && dark >= 4, "%u lit, %u dark", lit, dark);

	/* Another change does not wait for the next jump. */
	[cursor removeAnimationForKey: @"blink"];
	run(0.3);
	[cursor addAnimation: blink(20, HUGE_VALF) forKey: @"blink"];
	run(0.5);
	[CATransaction begin];
	[CATransaction setDisableActions: YES];
	other.position = CGPointMake(120, 100);
	[CATransaction commit];
	double changed = CACurrentMediaTime();
	run(0.5);
	CHECK(frames >= 1 && frames <= 6, "%u frames after one change", frames);
	CHECK(lastFrame > changed && lastFrame - changed < 0.2, "the change showed after %g s", lastFrame - changed);

	/* Nor does one need an animation at all to be drawn. */
	[cursor removeAnimationForKey: @"blink"];
	run(0.3);
	for (int i = 0; i < 4; i++) {
		static const char *const names[] = {"position", "bounds", "opacity", "anchor point"};
		[CATransaction begin];
		[CATransaction setDisableActions: YES];
		if (i == 0)
			other.position = CGPointMake(130, 100);
		else if (i == 1)
			other.bounds = CGRectMake(0, 0, 25, 25);
		else if (i == 2)
			other.opacity = 0.5;
		else
			other.anchorPoint = CGPointMake(0, 0);
		[CATransaction commit];
		run(0.2);
		CHECK(frames >= 1 && frames <= 4, "%u frames after a change of the %s", frames, names[i]);
	}

	/* The search for the next change visits every layer once, however deep the tree is. */
	CALayer *deep = [CALayer layer], *top = deep;
	for (int i = 0; i < 25; i++) {
		CALayer *below = [CALayer layer];
		[deep addSublayer: below];
		deep = below;
	}
	[[view layer] addSublayer: top];
	[deep addAnimation: blink(1.06, HUGE_VALF) forKey: @"blink"];
	CFTimeInterval start = CACurrentMediaTime();
	run(0.5);
	CHECK(CACurrentMediaTime() - start < 5, "a blink below 25 layers took %g s of 0.5", CACurrentMediaTime() - start);
	[top removeFromSuperlayer];

	/* It ends when it should. */
	[cursor addAnimation: blink(0.4, 2) forKey: @"blink"];
	run(1.5);
	CHECK([cursor animationForKey: @"blink"] == nil, "the animation did not end");
	CHECK(frames >= 4 && frames <= 16, "%u frames for 4 values", frames);

	/* A smooth one next to it. */
	[cursor addAnimation: blink(0.4, HUGE_VALF) forKey: @"blink"];
	CABasicAnimation *smooth = [CABasicAnimation animationWithKeyPath: @"position.x"];
	smooth.fromValue = [NSNumber numberWithInt: 20];
	smooth.toValue = [NSNumber numberWithInt: 180];
	smooth.duration = 10;
	[other addAnimation: smooth forKey: @"smooth"];
	run(0.2);
	run(1);
	CHECK(frames >= 20, "%u frames for a smooth animation", frames);

	puts(failures ? "FAIL" : "PASS");
	CGColorRelease(black);
	CGColorSpaceRelease(space);
	[pool drain];
	return failures;
}
