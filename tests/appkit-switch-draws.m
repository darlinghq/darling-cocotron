/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * An NSSwitch draws itself, has the intrinsic size of a regular switch (38 x 22 points) and toggles when a press on it is released on it,
 * which sends its action. It used to draw nothing and have no size, so a SwiftUI Toggle (a switch inside a hosting view that sizes
 * itself from the switch) was a 0 x 0 view that showed nothing.
 *
 * The behaviour is what was observed on macOS 26.7.3 for an application linked against the macOS 10.15 SDK: the toggle and the action
 * come with the release (nothing happens on the press), a release away from the switch does nothing, a press next to the track is
 * ignored, a disabled switch does not respond, setState: sends no action, performClick: and the space bar toggle, the accessibility
 * element is a button with the switch subrole and the value 0 or 1.
 *
 * The test draws the switch into a bitmap, then sends events to it in a window, and sets its state through -animator (SwiftUI does
 * that after a click; the proxy builds its invocation from the switch's method signatures). A display is needed. No ARC.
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
	NSRect bounds = [control bounds];
	NSBitmapImageRep *rep = [control bitmapImageRepForCachingDisplayInRect: bounds];
	[control cacheDisplayInRect: bounds toBitmapImageRep: rep];
	NSInteger pw = [rep pixelsWide], ph = [rep pixelsHigh];
	if (pw <= 0 || ph <= 0)
		return nil;
	double sx = NSWidth(bounds) > 0 ? (double) pw / NSWidth(bounds) : 1.0;
	double sy = NSHeight(bounds) > 0 ? (double) ph / NSHeight(bounds) : 1.0;
	NSInteger px = (NSInteger) floor(x * sx);
	NSInteger py = (NSInteger) floor(y * sy);
	if (px < 0) px = 0;
	if (px >= pw) px = pw - 1;
	if (py < 0) py = 0;
	if (py >= ph) py = ph - 1;
	return [[rep colorAtX: px y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

@interface Counter : NSObject {
@public
	int actions;
	NSControlStateValue stateAtAction;
	NSSwitch *control;
}
- (void) fired: (id) sender;
@end

@implementation Counter
- (void) fired: (id) sender
{
	actions++;
	stateAtAction = [control state];
}
@end

static NSEvent *mouseEvent(NSEventType type, NSPoint point, NSWindow *window)
{
	return [NSEvent mouseEventWithType: type location: point modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber]
	                           context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

// A press at the first point, released at the second (the release is queued before the press is handled, as tracking reads it).
static void click(NSSwitch *control, NSWindow *window, NSPoint down, NSPoint up)
{
	[NSApp postEvent: mouseEvent(NSEventTypeLeftMouseUp, up, window) atStart: NO];
	[control mouseDown: mouseEvent(NSEventTypeLeftMouseDown, down, window)];
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSSwitch *control = [[NSSwitch alloc] initWithFrame: NSMakeRect(20, 30, 38, 22)];

		NSSize size = [control intrinsicContentSize];
		expect("intrinsic size is 38 x 22", size.width == 38 && size.height == 22);

		// off: faint track, white knob on the left. The bitmap's rows start at the top.
		NSColor *track = pixel(control, 30, 11), *knob = pixel(control, 10, 11);
		expect("off: the track is 10 percent black", fabs([track alphaComponent] - 0.1) < 0.04 && [track redComponent] < 0.1);
		expect("off: the knob is on the left and white", [knob redComponent] > 0.95 && [knob greenComponent] > 0.95 && [knob alphaComponent] > 0.95);

		// on: accent colored track, knob on the right
		[control setState: NSControlStateValueOn];
		track = pixel(control, 8, 11);
		knob = pixel(control, 28, 11);
		expect("on: the track is opaque and not gray", [track alphaComponent] > 0.95 && [track blueComponent] - [track redComponent] > 0.3);
		expect("on: the knob is on the right and white", [knob redComponent] > 0.95 && [knob greenComponent] > 0.95 && [knob alphaComponent] > 0.95);

		[control setEnabled: NO];
		track = pixel(control, 8, 11);
		expect("disabled: half opacity", fabs([track alphaComponent] - 0.5) < 0.05);
		[control setEnabled: YES];
		[control setState: NSControlStateValueOff];

		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 120, 100) styleMask: NSWindowStyleMaskBorderless
		                                                 backing: NSBackingStoreBuffered defer: YES];
		[[window contentView] addSubview: control];
		Counter *counter = [[Counter alloc] init];
		counter->control = control;
		[control setTarget: counter];
		[control setAction: @selector(fired:)];
		NSPoint inside = NSMakePoint(39, 41), outside = NSMakePoint(110, 90), beside = NSMakePoint(39, 30.4);

		click(control, window, inside, inside);
		expect("a click turns the switch on and sends the action after the change", [control state] == NSControlStateValueOn && counter->actions == 1 && counter->stateAtAction == NSControlStateValueOn);
		click(control, window, inside, inside);
		expect("a second click turns it off", [control state] == NSControlStateValueOff && counter->actions == 2);
		click(control, window, inside, outside);
		expect("a release away from the switch does nothing", [control state] == NSControlStateValueOff && counter->actions == 2);
		[control mouseDown: mouseEvent(NSEventTypeLeftMouseDown, beside, window)];
		expect("a press next to the track is ignored", [control state] == NSControlStateValueOff && counter->actions == 2);
		click(control, window, inside, NSMakePoint(50, 41));
		expect("a press dragged along the track and released on it toggles", [control state] == NSControlStateValueOn && counter->actions == 3);

		[control setState: NSControlStateValueOff];
		expect("setState: sends no action", counter->actions == 3);
		[control performClick: nil];
		expect("performClick: toggles and sends the action", [control state] == NSControlStateValueOn && counter->actions == 4);
		[control keyDown: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
		                               windowNumber: [window windowNumber] context: nil characters: @" "
		                charactersIgnoringModifiers: @" " isARepeat: NO keyCode: 49]];
		expect("the space bar toggles and sends the action", [control state] == NSControlStateValueOff && counter->actions == 5);

		expect("the accessibility element is a button", [[control accessibilityRole] isEqualToString: NSAccessibilityButtonRole]);
		expect("with the switch subrole", [[control accessibilitySubrole] isEqualToString: NSAccessibilitySwitchSubrole]);
		expect("and the value 0 when off", [[control accessibilityValue] isEqual: [NSNumber numberWithInt: 0]]);
		[control setState: NSControlStateValueOn];
		expect("and 1 when on", [[control accessibilityValue] isEqual: [NSNumber numberWithInt: 1]]);
		[control setState: NSControlStateValueMixed];
		expect("and 1 when mixed", [control state] == NSControlStateValueMixed && [[control accessibilityValue] isEqual: [NSNumber numberWithInt: 1]]);
		[control setState: NSControlStateValueOff];

		[control setEnabled: NO];
		[control mouseDown: mouseEvent(NSEventTypeLeftMouseDown, inside, window)];
		[control performClick: nil];
		expect("a disabled switch does not respond", [control state] == NSControlStateValueOff && counter->actions == 5 && ![control isEnabled]);
		[control setEnabled: YES];
		expect("target and action are kept", [control target] == counter && [control action] == @selector(fired:) && [control isEnabled]);

		// SwiftUI sets the state through -animator, a proxy that builds its invocation from the switch's signature
		[[control animator] setState: NSControlStateValueOn];
		expect("-animator sets the state on", [control state] == NSControlStateValueOn);
		[[control animator] setState: NSControlStateValueOff];
		expect("-animator sets the state off", [control state] == NSControlStateValueOff);
		expect("and sends no action", counter->actions == 5);
	}
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures ? 1 : 0;
}
