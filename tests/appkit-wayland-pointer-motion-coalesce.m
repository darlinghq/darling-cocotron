/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Verifies that WaylandDisplay coalesces repeated nativeConnectionPointerMovedToX:y:
 * cursor updates for the same window within a single dispatch pass instead of
 * queuing one platformWindowSetCursorEvent: call per raw motion event.
 *
 * Needs a Wayland compositor (DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY).
 * No ARC.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>

@interface NSObject (WaylandMotionCoalesceProbe)
+ (id) currentDisplay;
- (void) processPendingEvents;
- (void) nativeConnectionDidProcessEvents;
- (void) nativeConnectionPointerEntered: (void *) surface serial: (uint32_t) serial x: (double) x y: (double) y;
- (BOOL) nativeConnectionPointerMovedToX: (double) x y: (double) y;
- (void) nativeConnectionPointerLeft;
- (id) platformWindow;
- (void *) surface;
- (BOOL) isMapped;
- (NSPoint) mouseLocationOutsideOfEventStream;
- (BOOL) platformWindowSetCursorEvent: (id) window;
@end

static int failures = 0;

static void check(const char *name, BOOL ok)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", name);
	if (!ok)
		failures++;
}

@interface CountingCursorWindow : NSWindow
{
@public
	int cursorEventCount;
	NSPoint lastSeenPoint;
}
@end

@implementation CountingCursorWindow
- (BOOL) platformWindowSetCursorEvent: (id) window
{
	cursorEventCount++;
	lastSeenPoint = [window mouseLocationOutsideOfEventStream];
	return [super platformWindowSetCursorEvent: window];
}
@end

int main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	const char *backend = getenv("DARLING_APPKIT_BACKEND");
	if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
		printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
		[pool drain];
		return 0;
	}

	[NSApplication sharedApplication];
	id display = [NSClassFromString(@"NSDisplay") currentDisplay];
	check("wayland-display-active", [NSStringFromClass([display class]) isEqualToString: @"WaylandDisplay"]);

	CountingCursorWindow *win = [[CountingCursorWindow alloc]
	        initWithContentRect: NSMakeRect(40, 40, 240, 180)
	                  styleMask: NSWindowStyleMaskBorderless
	                    backing: NSBackingStoreBuffered
	                      defer: NO];
	[win orderFront: nil];
	id pw = [win platformWindow];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 2.0];
	while (pw != nil && ![pw isMapped] && [deadline timeIntervalSinceNow] > 0) {
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
		[display processPendingEvents];
	}
	[display processPendingEvents];

	void *surface = [pw surface];
	check("wayland-surface-ready", pw != nil && [pw isMapped] && surface != NULL);

	/* Batch 1: enter + 50 pointer motions before nativeConnectionDidProcessEvents. */
	win->cursorEventCount = 0;
	[display nativeConnectionPointerEntered: surface serial: 1 x: 10.0 y: 10.0];
	for (int i = 0; i < 50; i++)
		[display nativeConnectionPointerMovedToX: 20.0 + i y: 30.0 + i];
	[display nativeConnectionDidProcessEvents];

	printf("INFO batch1-cursor-events=%d last=(%.1f,%.1f)\n",
	       win->cursorEventCount, win->lastSeenPoint.x, win->lastSeenPoint.y);
	/* 1 from enter + 1 coalesced from 50 motions = 2 (uncoalesced would be 51). */
	check("batch1-coalesces-50-motions", win->cursorEventCount == 2);
	check("batch1-keeps-final-x", win->lastSeenPoint.x >= 68.5 && win->lastSeenPoint.x <= 69.5);

	/* Batch 2: 20 more motions in a fresh dispatch pass must deliver 1 more update. */
	win->cursorEventCount = 0;
	for (int i = 0; i < 20; i++)
		[display nativeConnectionPointerMovedToX: 100.0 + i y: 50.0];
	[display nativeConnectionDidProcessEvents];
	printf("INFO batch2-cursor-events=%d last=(%.1f,%.1f)\n",
	       win->cursorEventCount, win->lastSeenPoint.x, win->lastSeenPoint.y);
	check("batch2-resets-and-coalesces-20-motions", win->cursorEventCount == 1);
	check("batch2-keeps-final-x", win->lastSeenPoint.x >= 118.5 && win->lastSeenPoint.x <= 119.5);

	/* Batch 3: motion -> leave -> re-enter -> 10 motions in one pass delivers 4 updates. */
	win->cursorEventCount = 0;
	[display nativeConnectionPointerMovedToX: 120.0 y: 50.0];
	[display nativeConnectionPointerLeft];
	[display nativeConnectionPointerEntered: surface serial: 2 x: 15.0 y: 15.0];
	for (int i = 0; i < 10; i++)
		[display nativeConnectionPointerMovedToX: 40.0 + i y: 40.0];
	[display nativeConnectionDidProcessEvents];
	printf("INFO batch3-cursor-events=%d last=(%.1f,%.1f)\n",
	       win->cursorEventCount, win->lastSeenPoint.x, win->lastSeenPoint.y);
	check("batch3-leave-enter-resets-coalescing", win->cursorEventCount == 4);
	check("batch3-keeps-post-reenter-x", win->lastSeenPoint.x >= 48.5 && win->lastSeenPoint.x <= 49.5);

	[win orderOut: nil];
	[win close];
	[pool drain];
	printf("RESULT %s (%d failures)\n", failures == 0 ? "ALL PASS" : "FAILED", failures);
	return failures == 0 ? 0 : 1;
}
