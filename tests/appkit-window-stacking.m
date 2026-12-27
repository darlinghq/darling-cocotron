/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// -orderFront: puts a window in front of all windows of its level, and the key window stays key (NSWindow documentation).
// Needs a window system with a window manager.
//
//   appkit-window-stacking [seconds]
//
// Four windows "stack-0" to "stack-3" and a floating panel "stack-panel". Window 0 is key, and the others are
// ordered in front of it one right after another; checks -[NSApp orderedWindows] and the key window. With
// "seconds" the program stays that long after each step's line "STACK <titles, front first>" so that a host script can
// compare the window system's order.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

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
		static const int orders[][3] = { {1, 2, 3}, {3, 1, 2}, {2, 3, 1}, {1, 3, 1}, {3, 2, 1} };
		NSTimeInterval hold = argc > 1 ? atof(argv[1]) : 0;
		NSWindow* windows[4];
		NSPanel* panel;
		int failures = 0, keyless = 0;

		setvbuf(stdout, NULL, _IONBF, 0);
		[NSApplication sharedApplication];
		[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
		[NSApp finishLaunching];
		for (int i = 0; i < 4; i++)
		{
			windows[i] = [[NSWindow alloc] initWithContentRect: NSMakeRect(100 + 40 * i, 200 + 30 * i, 300, 200)
				styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
			[windows[i] setTitle: [NSString stringWithFormat: @"stack-%d", i]];
			[windows[i] makeKeyAndOrderFront: nil];
		}
		panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(120, 220, 120, 80)
			styleMask: NSTitledWindowMask | NSUtilityWindowMask backing: NSBackingStoreBuffered defer: NO];
		[panel setTitle: @"stack-panel"];
		[panel setFloatingPanel: YES];
		[panel setBecomesKeyOnlyIfNeeded: YES];
		[panel orderFront: nil];
		[NSApp activateIgnoringOtherApps: YES];
		pump(2.0);
		printf("READY\n");

		for (size_t round = 0; round < sizeof(orders) / sizeof(orders[0]); round++)
		{
			// window 0 has the focus and ends up below the others
			[NSApp activateIgnoringOtherApps: YES]; // another program's new window may have the focus
			[windows[0] makeKeyAndOrderFront: nil];
			pump(0.5);
			NSWindow* keyBefore = [NSApp keyWindow];

			// a window manager need not give the focus back to a program that asks for it after another one got it
			if (keyBefore != windows[0])
				keyless++;
			for (int i = 0; i < 3; i++)
				[windows[orders[round][i]] orderFront: nil];
			pump(0.7);

			NSMutableArray* expected = [NSMutableArray array];

			for (int i = 2; i >= 0; i--)
				if (![expected containsObject: [windows[orders[round][i]] title]])
					[expected addObject: [windows[orders[round][i]] title]];

			NSMutableArray* got = [NSMutableArray array];

			for (NSWindow* window in [NSApp orderedWindows])
				if ([[window title] hasPrefix: @"stack-"] && window != panel)
					[got addObject: [window title]];
			if ([got count] < [expected count] || ![[got subarrayWithRange: NSMakeRange(0, [expected count])] isEqual: expected])
			{
				printf("round %zu: orderedWindows %s, expected %s first\n", round,
					[[got componentsJoinedByString: @" "] UTF8String], [[expected componentsJoinedByString: @" "] UTF8String]);
				failures++;
			}
			if ([NSApp keyWindow] != keyBefore)
			{
				printf("round %zu: orderFront: changed the key window\n", round);
				failures++;
			}
			printf("STACK %s\n", [[expected componentsJoinedByString: @" "] UTF8String]);
			pump(hold);
		}
		if (keyless > 1)
		{
			printf("window 0 could not be made key in %d rounds\n", keyless);
			failures++;
		}
		printf(failures ? "FAIL: %d\n" : "PASS\n", failures);
		return failures != 0;
	}
}
