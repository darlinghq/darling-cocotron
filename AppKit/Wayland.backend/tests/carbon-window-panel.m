// A resizable modal panel over a window that AppKit does not know (a Carbon
// window, which is a CoreGraphics window of the Window Manager): the panel's
// toplevel must name that window as its parent, so that a tiling compositor
// floats it instead of tiling it behind. See carbon-window-panel.sh.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <unistd.h>

int main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	[NSApplication sharedApplication];

	Rect bounds = { 100, 100, 400, 580 };
	WindowRef window = NULL;
	// A 64-bit program has compositing windows only: CreateNewWindow() refuses any other (errUnsupportedWindowAttributesForClass)
	OSStatus status = CreateNewWindow(kDocumentWindowClass, kWindowCloseBoxAttribute | kWindowCompositingAttribute, &bounds, &window);
	if (status != noErr) {
		printf("FAIL: CreateNewWindow %d\n", (int)status);
		return 1;
	}
	SetWindowTitleWithCFString(window, CFSTR("carbon-owner"));
	ShowWindow(window);
	SelectWindow(window);
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];

	NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 320, 200)
	                                            styleMask:NSTitledWindowMask | NSResizableWindowMask
	                                              backing:NSBackingStoreBuffered
	                                                defer:NO];
	[panel setTitle:@"modal-panel"];
	[panel setLevel:NSModalPanelWindowLevel];
	[panel makeKeyAndOrderFront:nil];
	printf("READY\n");
	fflush(stdout);
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:25]];
	[pool drain];
	return 0;
}
