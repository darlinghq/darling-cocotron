// Copyright (C) 2026 Lubos Dolezel
//
// A process with a logical screen (_CGSDisplaySetLogicalSize) sees that screen as its main one, while its windows stay
// windows of the window system, in the window system's own space. An AppKit window has to be where its frame says on
// the logical screen: at the logical screen's origin plus its place on it, both when the window is placed (-center, as
// the open and save panels are) and when its frame is read back after the window system moved it. A panel is also no
// larger than the screen. Needs an X11 display larger than 640x480 with a window manager or none, or a Wayland
// compositor. A Wayland compositor places the windows itself, so the places are checked on the X11 backend only.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>

extern CGError _CGSDisplaySetLogicalSize(CGDirectDisplayID display, CGSize size);
extern CGError _CGSDisplayGetLogicalOrigin(CGDirectDisplayID display, CGPoint *origin);
extern int CGSMainConnectionID(void);
extern CGError CGSGetWindowBounds(int cid, int wid, CGRect *bounds);
extern CGError CGSMoveWindow(int cid, int wid, const CGPoint *position);

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static void spin(NSTimeInterval seconds) {
	NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
	while ([end timeIntervalSinceNow] > 0) {
		NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
		if (event != nil)
			[NSApp sendEvent: event];
	}
}

// The window system's bounds (y down) that a frame on a logical screen of the height stands for
static CGRect wanted(NSRect frame, CGPoint origin, CGFloat height) {
	return CGRectMake(origin.x + frame.origin.x, origin.y + height - NSMaxY(frame), frame.size.width, frame.size.height);
}

int main(void) {
	@autoreleasepool {
		const CGFloat width = 640, height = 480;
		CGDirectDisplayID display = CGMainDisplayID();
		CGRect real = CGDisplayBounds(display);
		CGPoint origin = CGPointZero;

		if (real.size.width <= width || real.size.height <= height) {
			printf("FAIL: the display %gx%g is not larger than the logical screen\n", real.size.width, real.size.height);
			return 1;
		}
		CHECK(_CGSDisplaySetLogicalSize(display, CGSizeMake(width, height)) == kCGErrorSuccess, "no logical screen");
		CHECK(_CGSDisplayGetLogicalOrigin(display, &origin) == kCGErrorSuccess, "no logical origin");

		[NSApplication sharedApplication];
		NSRect screen = [[NSScreen mainScreen] frame];
		CHECK(screen.size.width == width && screen.size.height == height, "screen %gx%g", screen.size.width, screen.size.height);

		id server = [NSClassFromString(@"NSDisplay") performSelector: NSSelectorFromString(@"currentDisplay")];
		if ([NSStringFromClass([server class]) isEqualToString: @"WaylandDisplay"]) {
			printf("SKIP: a Wayland compositor places the windows itself\n");
		} else {
			NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSTitledWindowMask
				backing: NSBackingStoreBuffered defer: NO];
			[window center];
			[window makeKeyAndOrderFront: nil];
			spin(1.0);

			NSRect frame = [window frame];
			CGRect bounds = CGRectZero;
			CHECK(CGSGetWindowBounds(CGSMainConnectionID(), [window windowNumber], &bounds) == kCGErrorSuccess, "no bounds");
			CGRect want = wanted(frame, origin, height);
			CHECK(fabs(bounds.origin.x - want.origin.x) <= 1 && fabs(bounds.origin.y - want.origin.y) <= 1,
				"window at %g,%g, frame says %g,%g", bounds.origin.x, bounds.origin.y, want.origin.x, want.origin.y);

			// moved by the window system: the frame that is read back is the logical one
			CGPoint moved = CGPointMake(origin.x + 40, origin.y + 60);
			CHECK(CGSMoveWindow(CGSMainConnectionID(), [window windowNumber], &moved) == kCGErrorSuccess, "move failed");
			spin(1.0);
			CHECK(CGSGetWindowBounds(CGSMainConnectionID(), [window windowNumber], &bounds) == kCGErrorSuccess, "no bounds");
			frame = [window frame];
			want = wanted(frame, origin, height);
			CHECK(fabs(bounds.origin.x - want.origin.x) <= 1 && fabs(bounds.origin.y - want.origin.y) <= 1,
				"after the move the window is at %g,%g, frame says %g,%g", bounds.origin.x, bounds.origin.y, want.origin.x, want.origin.y);
			[window close];
		}

		// the save panel is wider than this screen as designed: it is shown no larger than the screen
		NSSavePanel *panel = [NSSavePanel savePanel];
		__block NSRect shown = NSZeroRect;
		NSTimer *timer = [NSTimer timerWithTimeInterval: 1.5 repeats: NO block: ^(NSTimer *t) {
			shown = [panel frame];
			[panel cancel: nil];
		}];
		[[NSRunLoop currentRunLoop] addTimer: timer forMode: NSModalPanelRunLoopMode];
		[panel runModal];
		CHECK(shown.size.width > 0 && NSContainsRect(NSMakeRect(0, 0, width, height), shown),
			"panel %g,%g %gx%g is not on the screen", shown.origin.x, shown.origin.y, shown.size.width, shown.size.height);
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures != 0;
}
