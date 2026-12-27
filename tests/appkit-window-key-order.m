/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// -orderFront: moves a window to the front of its level without making it the key or the main window (NSWindow
// documentation, orderFront:, and makeKeyAndOrderFront: for the difference), and in the active application
// -makeKeyAndOrderFront: makes the window key. Needs a window system.
//
//   appkit-window-key-order [immediate]
//
// With "immediate" the window has to be key when -makeKeyAndOrderFront: returns (backends where the key window is the
// application's own choice).
#import <AppKit/AppKit.h>
#include <stdio.h>

static void pump(NSTimeInterval seconds)
{
	NSDate* end = [NSDate dateWithTimeIntervalSinceNow: seconds];

	while ([end timeIntervalSinceNow] > 0)
	{
		@autoreleasepool
		{
			NSEvent* event = [NSApp nextEventMatchingMask: NSAnyEventMask
				untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02] inMode: NSDefaultRunLoopMode dequeue: YES];

			if (event != nil)
				[NSApp sendEvent: event];
		}
	}
}

int main(int argc, char** argv)
{
	@autoreleasepool
	{
		NSWindow* windows[3];
		int failures = 0;

		[NSApplication sharedApplication];
		[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
		[NSApp finishLaunching];
		for (int i = 0; i < 3; i++)
		{
			windows[i] = [[NSWindow alloc] initWithContentRect: NSMakeRect(100 + 60 * i, 100 + 40 * i, 300, 200)
				styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
			[windows[i] makeKeyAndOrderFront: nil];
		}
		[NSApp activateIgnoringOtherApps: YES];
		pump(2.0);

		for (int round = 0; round < 6; round++)
		{
			int key = round % 3, raised = (round + 1 + round / 3) % 3;

			[windows[key] makeKeyAndOrderFront: nil];
			if (argc > 1 && ![windows[key] isKeyWindow])
			{
				printf("round %d: window %d was not key at once\n", round, key);
				failures++;
			}
			pump(0.5);
			if (![windows[key] isKeyWindow])
			{
				printf("round %d: window %d did not become key\n", round, key);
				failures++;
				continue;
			}
			[windows[raised] orderFront: nil];
			pump(0.5);
			if (![windows[key] isKeyWindow] || [windows[raised] isKeyWindow])
			{
				printf("round %d: orderFront: took the key window from %d\n", round, key);
				failures++;
			}
		}
		printf(failures ? "FAIL: %d\n" : "PASS\n", failures);
		return failures != 0;
	}
}
