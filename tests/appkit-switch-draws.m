/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * An NSSwitch draws itself, has the intrinsic size of a regular switch (38 x 22 points) and toggles on a click,
 * which sends its action. It used to draw nothing and have no size, so a SwiftUI Toggle (a switch inside a hosting
 * view that sizes itself from the switch) was a 0 x 0 view that showed nothing.
 *
 * The test draws the switch off and on into a bitmap and checks the track and knob, then clicks it and sets its state through -animator.
 * No display is needed. No ARC.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(const char *name, BOOL ok)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", name);
	if (!ok)
		failures++;
}

static NSColor *pixel(NSSwitch *control, NSInteger x, NSInteger y)
{
	NSBitmapImageRep *rep = [control bitmapImageRepForCachingDisplayInRect: [control bounds]];
	[control cacheDisplayInRect: [control bounds] toBitmapImageRep: rep];
	return [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

@interface Counter : NSObject {
@public
	int actions;
}
- (void) fired: (id) sender;
@end

@implementation Counter
- (void) fired: (id) sender
{
	actions++;
}
@end

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSSwitch *control = [[NSSwitch alloc] initWithFrame: NSMakeRect(0, 0, 38, 22)];

		NSSize size = [control intrinsicContentSize];
		expect("intrinsic size is 38 x 22", size.width == 38 && size.height == 22);

		// off: gray track, knob on the left. The bitmap's rows start at the top.
		NSColor *track = pixel(control, 30, 11), *knob = pixel(control, 11, 11);
		expect("off: the track is gray", fabs([track redComponent] - 0.78) < 0.06 && fabs([track blueComponent] - 0.78) < 0.06);
		expect("off: the knob is on the left and white", [knob redComponent] > 0.95 && [knob greenComponent] > 0.95);

		// on: accent colored track, knob on the right
		[control setState: NSControlStateValueOn];
		track = pixel(control, 8, 11);
		knob = pixel(control, 27, 11);
		expect("on: the track is not gray", [track blueComponent] - [track redComponent] > 0.3);
		expect("on: the knob is on the right and white", [knob redComponent] > 0.95 && [knob greenComponent] > 0.95);

		Counter *counter = [[Counter alloc] init];
		[control setTarget: counter];
		[control setAction: @selector(fired:)];
		[control mouseDown: nil];
		expect("a click turns the switch off and sends the action", [control state] == NSControlStateValueOff && counter->actions == 1);
		[control mouseDown: nil];
		expect("a second click turns it on", [control state] == NSControlStateValueOn && counter->actions == 2);

		// SwiftUI sets the state through -animator, a proxy that builds its invocation from the switch's signature
		[[control animator] setState: NSControlStateValueOff];
		expect("-animator sets the state off", [control state] == NSControlStateValueOff);
		[[control animator] setState: NSControlStateValueOn];
		expect("-animator sets the state on", [control state] == NSControlStateValueOn);
	}
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures ? 1 : 0;
}
