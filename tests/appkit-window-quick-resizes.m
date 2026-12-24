/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * A window that is resized twice before the window system has answered keeps the second frame: the report of the
 * first resize, which arrives late, is not taken for the window's frame (and is not asked for again by a program that
 * sizes its contents to what it is told). Needs a display; on X11 run it with a window manager, which carries the
 * requests out when it gets to them. Only public API. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
	int failures = 0;
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 700, 400)
		                                                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
		                                                  backing:NSBackingStoreBuffered
		                                                    defer:NO] autorelease];
		[window setReleasedWhenClosed:NO];
		// The program sets the window to the frame it is told it has, as one that sizes it to its contents does.
		id token = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidResizeNotification
		                                                             object:window
		                                                              queue:nil
		                                                         usingBlock:^(NSNotification *note) {
			[window setFrame:[window frame] display:NO];
		}];
		[window makeKeyAndOrderFront:nil];
		spin(0.5);

		for (int i = 0; i < 10; i++) {
			NSRect small = [window frame], big = NSMakeRect(100, 100, 800 + i * 10, 450 + i * 5);
			small.size = NSMakeSize(1, 1);
			[window setFrame:small display:YES];
			[window setFrame:big display:YES];
			spin(0.3);
			NSRect got = [window frame];
			BOOL ok = NSEqualSizes(got.size, big.size);
			printf("%s round %d: the window has the size set last (%gx%g, asked %gx%g)\n", ok ? "PASS" : "FAIL", i,
			       got.size.width, got.size.height, big.size.width, big.size.height);
			if (!ok)
				failures++;
		}
		[[NSNotificationCenter defaultCenter] removeObserver:token];
		[window orderOut:nil];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
