/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// An application that overrides -keyWindow and -mainWindow (NSApplication may be subclassed) names a panel before the panel
// is first ordered in. Showing the panel has to work, and the panel is not key because of it. Needs a window system.
// Not run on macOS.
#import <AppKit/AppKit.h>
#include <stdio.h>

static NSPanel* named;

@interface NamingApplication : NSApplication
@end

@implementation NamingApplication
- (NSWindow*) keyWindow
{
	return named != nil ? named : [super keyWindow];
}

- (NSWindow*) mainWindow
{
	return named != nil ? named : [super mainWindow];
}
@end

int main(void)
{
	@autoreleasepool
	{
		[NamingApplication sharedApplication];
		[NSApp finishLaunching];
		named = [[NSPanel alloc] initWithContentRect: NSMakeRect(100, 100, 120, 60)
			styleMask: NSWindowStyleMaskNonactivatingPanel backing: NSBackingStoreBuffered defer: YES];
		[named orderFrontRegardless];

		BOOL ok = [named isVisible] && [named windowNumber] > 0;

		printf("%s: a panel that the application names as its key window is shown\n", ok ? "PASS" : "FAIL");
		return !ok;
	}
}
