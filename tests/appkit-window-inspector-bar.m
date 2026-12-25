// Copyright (C) 2026 Lubos Dolezel
//
// -[NSWindow inspectorBar] (SPI that WKWebView reads whenever the editor state of a page changes):
// a window answers it, with nil for a new window, shown or not, as observed on macOS 26.7.3.
// Prints PASS or FAIL lines; exit status 0 when all pass.

#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSWindow (InspectorBarSPI)
- (id)inspectorBar;
@end

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 150)
		                                               styleMask:NSWindowStyleMaskTitled
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		CHECK([window respondsToSelector:@selector(inspectorBar)]);
		CHECK([window inspectorBar] == nil);
		[window orderFront:nil];
		CHECK([window inspectorBar] == nil);
		[window orderOut:nil];
	}
	printf(failures ? "FAILED\n" : "PASS\n");
	return failures != 0;
}
