/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[NSWindow isKeyWindow] and -isMainWindow tell whether the window has the status. They do not ask -keyWindow and
// -mainWindow of the application, which a subclass of NSApplication may override to name another window.
// The first six checks pass on macOS 26.7.3 (no window is ordered in). The others need a window system and were not run
// on macOS; "status" runs the first six only.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
static NSWindow* claimed;
static int asked;

static void expect(const char* what, BOOL ok)
{
	printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
	failures += !ok;
}

@interface OverridingApplication : NSApplication
@end

@implementation OverridingApplication
- (NSWindow*) keyWindow
{
	asked++;
	return claimed != nil ? claimed : [super keyWindow];
}

- (NSWindow*) mainWindow
{
	asked++;
	return claimed != nil ? claimed : [super mainWindow];
}
@end

static NSWindow* window(void)
{
	return [[NSWindow alloc] initWithContentRect: NSMakeRect(20, 20, 60, 60) styleMask: NSWindowStyleMaskTitled
		backing: NSBackingStoreBuffered defer: YES];
}

int main(int argc, char** argv)
{
	@autoreleasepool
	{
		[OverridingApplication sharedApplication];
		NSWindow* first = window();
		NSWindow* second = window();
		NSWindow* other = window();

		expect("a new window is not key", ![first isKeyWindow]);
		expect("a new window is not main", ![first isMainWindow]);
		claimed = other;
		asked = 0;
		expect("a window that only the application names is not key", ![other isKeyWindow]);
		expect("a window that only the application names is not main", ![other isMainWindow]);
		expect("the overrides were not asked", asked == 0);
		expect("the application still names it", [NSApp keyWindow] == other && [NSApp mainWindow] == other);

		if (argc < 2 || strcmp(argv[1], "status") != 0)
		{
			[first becomeKeyWindow];
			expect("the window that became key is key", [first isKeyWindow]);
			[second becomeKeyWindow];
			expect("the next one is key", [second isKeyWindow] && ![first isKeyWindow]);
			[first becomeMainWindow];
			expect("the window that became main is main", [first isMainWindow] && ![other isMainWindow]);
		}
	}
	printf("%d failed\n", failures);
	return failures != 0;
}
