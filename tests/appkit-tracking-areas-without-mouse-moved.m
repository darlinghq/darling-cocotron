/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Tracking areas of a window that does not accept mouse-moved events
 * (-acceptsMouseMovedEvents is NO, the default): moving the pointer into and
 * out of the areas still sends mouseEntered:, mouseExited: and cursorUpdate:
 * to their owners: -acceptsMouseMovedEvents concerns mouse-moved events only
 * (see the NSWindow and NSTrackingArea documentation).
 * Needs an X session: CGWarpMouseCursorPosition, which the X11 backend turns
 * into XWarpPointer, gives the window real motion. A warp on macOS sends no
 * tracking events, so the test is for Darling's X11 backend.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface AreaOwner : NSObject {
@public
    int entered, exited, updates;
}
@end

@implementation AreaOwner
- (void) mouseEntered: (NSEvent *) event { entered++; }
- (void) mouseExited: (NSEvent *) event { exited++; }
- (void) cursorUpdate: (NSEvent *) event { updates++; }
@end

static void spin(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 300)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
        [window setContentView: view];
        AreaOwner *owner = [[AreaOwner alloc] init];
        // the bottom left 100 x 100 points of the content
        NSTrackingArea *area = [[NSTrackingArea alloc]
                initWithRect: NSMakeRect(0, 0, 100, 100)
                     options: NSTrackingMouseEnteredAndExited | NSTrackingCursorUpdate |
                              NSTrackingActiveInKeyWindow
                       owner: owner
                    userInfo: nil];
        [view addTrackingArea: area];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        spin(1);

        // The pointer is moved in global coordinates (origin at the top left of the main screen).
        CGFloat screenHeight = [[[NSScreen screens] objectAtIndex: 0] frame].size.height;
        NSRect content = [window contentRectForFrameRect: [window frame]];
        CGPoint outside = CGPointMake(NSMinX(content) + 200, screenHeight - (NSMinY(content) + 200));
        CGPoint inside = CGPointMake(NSMinX(content) + 50, screenHeight - (NSMinY(content) + 50));
        CGWarpMouseCursorPosition(outside);
        spin(2);
        expect([window isKeyWindow], "the window is key");
        expect(![window acceptsMouseMovedEvents], "the window does not accept mouse-moved events");
        owner->entered = owner->exited = owner->updates = 0;

        CGWarpMouseCursorPosition(inside);
        spin(2);
        expect(owner->entered == 1, "mouseEntered: when the pointer moved into the area");
        expect(owner->updates == 1, "cursorUpdate: when the pointer moved into the area");

        CGWarpMouseCursorPosition(outside);
        spin(2);
        expect(owner->exited == 1, "mouseExited: when the pointer moved out of the area");
        expect(owner->entered == 1 && owner->updates == 1, "nothing else when the pointer moved out");

        [view removeTrackingArea: area];
        [area release];
        [owner release];
        [window close];
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
