/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A frame saved as a string and restored gives the window the content size it
 * had, also while the window has a menu: a menu strip that a window carries on
 * a system without a screen menu bar must not be counted in it again each time.
 *
 * Needs a display. No ARC. Prints PASS/FAIL lines.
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

static void spin(void)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
}

static NSWindow *makeWindow(void)
{
	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
		styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
		backing: NSBackingStoreBuffered defer: NO];
	[window setReleasedWhenClosed: NO];
	return window;
}

int main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	[NSApplication sharedApplication];
	[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

	NSMenu *bar = [[[NSMenu alloc] initWithTitle: @""] autorelease];
	NSMenuItem *item = [bar addItemWithTitle: @"App" action: NULL keyEquivalent: @""];
	NSMenu *sub = [[[NSMenu alloc] initWithTitle: @"App"] autorelease];
	[sub addItemWithTitle: @"Quit" action: @selector(terminate:) keyEquivalent: @"q"];
	[bar setSubmenu: sub forItem: item];
	[NSApp setMainMenu: bar];

	NSSize content = NSZeroSize;
	NSString *saved = nil;
	for (int launch = 1; launch <= 3; launch++) {
		NSWindow *window = makeWindow();
		/* as -setFrameAutosaveName: does for a window not shown yet */
		if (saved != nil)
			[window setFrameFromString: saved];
		[window makeKeyAndOrderFront: nil];
		spin();
		NSSize now = [[window contentView] frame].size;
		printf("launch %d content %.0fx%.0f saved %s\n", launch, now.width, now.height,
		       [[window stringWithSavedFrame] UTF8String]);
		if (launch > 1) {
			expect(NSEqualSizes(now, content), "the content keeps its size");
		}
		content = now;
		saved = [window stringWithSavedFrame];
		[window orderOut: nil];
	}

	/* restoring into a window that is shown */
	NSWindow *window = makeWindow();
	[window makeKeyAndOrderFront: nil];
	spin();
	[window setFrameFromString: saved];
	spin();
	expect(NSEqualSizes([[window contentView] frame].size, content),
	       "restoring into a shown window gives the same content size");

	[pool drain];
	printf("%d failure(s)\n", failures);
	return failures != 0;
}
