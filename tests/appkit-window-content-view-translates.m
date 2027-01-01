/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * -[NSWindow setContentView:] turns translatesAutoresizingMaskIntoConstraints of the view on: the window places its
 * content view by frame, and the view fills the window when it is resized. The program can turn it off again.
 * Observed black-box on macOS 26.7.3 and Mac OS X 10.14.4. Only public API. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 300)
		                                                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
		                                                  backing:NSBackingStoreBuffered
		                                                    defer:NO] autorelease];
		[window setReleasedWhenClosed:NO];
		NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 50)] autorelease];
		[view setTranslatesAutoresizingMaskIntoConstraints:NO];
		[window setContentView:view];
		expect([view translatesAutoresizingMaskIntoConstraints], "setContentView: turns the autoresizing mask translation on");
		expect(NSEqualSizes([view frame].size, NSMakeSize(500, 300)), "the content view has the size of the content area");
		[window layoutIfNeeded];
		[window setContentSize:NSMakeSize(800, 400)];
		[window layoutIfNeeded];
		expect(NSEqualSizes([view frame].size, NSMakeSize(800, 400)), "the content view follows the window");
		[view setTranslatesAutoresizingMaskIntoConstraints:NO];
		expect(![view translatesAutoresizingMaskIntoConstraints], "the program can turn it off again");
		[window close];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
