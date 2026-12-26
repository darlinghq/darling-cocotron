/*
 * -[NSControl ignoresMultiClick]: with it, a mouse down whose click count is above 1 is not handled by the
 * control but passed on, as by a plain view. The Logitech G HUB installer sets it on a button (darling issue 5522).
 * Expectations measured on macOS 26.7.3.
 *
 * Build: clang -framework Cocoa appkit-control-ignores-multi-click.m
 */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures, actions, parentDowns;

static void expect(BOOL ok, const char *what)
{
	printf("%s: %s\n", ok ? "ok" : "FAIL", what);
	if (!ok)
		failures++;
}

@interface Parent : NSView
@end
@implementation Parent
- (void)mouseDown:(NSEvent *)event
{
	parentDowns++;
}
- (void)act:(id)sender
{
	actions++;
}
@end

static NSEvent *mouse(NSEventType type, NSControl *control, NSInteger clickCount)
{
	NSPoint middle = NSMakePoint(NSMidX(control.bounds), NSMidY(control.bounds));
	return [NSEvent mouseEventWithType: type
	                          location: [control convertPoint: middle toView: nil]
	                     modifierFlags: 0
	                         timestamp: NSProcessInfo.processInfo.systemUptime
	                      windowNumber: control.window.windowNumber
	                           context: nil
	                       eventNumber: 0
	                        clickCount: clickCount
	                          pressure: type == NSEventTypeLeftMouseDown];
}

static void click(NSControl *control, NSInteger clickCount, BOOL handled, const char *what)
{
	char text[200];
	actions = parentDowns = 0;
	[NSApp postEvent: mouse(NSEventTypeLeftMouseUp, control, clickCount) atStart: NO];
	[control.window sendEvent: mouse(NSEventTypeLeftMouseDown, control, clickCount)];
	// a mouse up that no control waited for
	while ([NSApp nextEventMatchingMask: NSEventMaskLeftMouseUp untilDate: nil inMode: NSEventTrackingRunLoopMode dequeue: YES])
		;
	snprintf(text, sizeof(text), "%s, click count %ld: %d actions, %d passed on", what, (long)clickCount, actions, parentDowns);
	expect(handled ? actions > 0 && parentDowns == 0 : actions == 0 && parentDowns == 1, text);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 100)
		                                               styleMask: NSWindowStyleMaskTitled
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: NO];
		Parent *parent = [[Parent alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)];
		window.contentView = parent;
		NSButton *button = [NSButton buttonWithTitle: @"Button" target: parent action: @selector(act:)];
		button.frame = NSMakeRect(20, 10, 200, 30);
		[parent addSubview: button];
		NSSlider *slider = [NSSlider sliderWithValue: 0 minValue: 0 maxValue: 1 target: parent action: @selector(act:)];
		slider.frame = NSMakeRect(20, 55, 200, 30);
		[parent addSubview: slider];
		[window makeKeyAndOrderFront: nil];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];

		expect(!button.ignoresMultiClick, "the default is NO");
		click(button, 1, YES, "button");
		click(button, 2, YES, "button");
		button.ignoresMultiClick = slider.ignoresMultiClick = YES;
		expect(button.ignoresMultiClick, "it can be set");
		click(button, 1, YES, "button that ignores multiple clicks");
		click(button, 2, NO, "button that ignores multiple clicks");
		click(button, 3, NO, "button that ignores multiple clicks");
		click(slider, 1, YES, "slider that ignores multiple clicks");
		click(slider, 2, NO, "slider that ignores multiple clicks");

		// one that was never in the window, so that the archive does not contain that
		button = [NSButton buttonWithTitle: @"Button" target: nil action: NULL];
		for (int set = 0; set < 2; set++) {
			button.ignoresMultiClick = set;
			NSMutableData *data = [NSMutableData data];
			NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData: data];
			archiver.outputFormat = NSPropertyListXMLFormat_v1_0;
			[archiver encodeObject: button forKey: @"button"];
			[archiver finishEncoding];
			NSString *xml = [[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding];
			expect([xml containsString: @"<key>NSIgnoreMultiClick</key>"] == set, set ? "archived when set" : "not archived when not set");
			NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
			expect([[unarchiver decodeObjectForKey: @"button"] ignoresMultiClick] == set, "an archive keeps the value");
		}
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
