// CFLAGS: -framework Foundation -framework AppKit -framework ApplicationServices
// Copyright (C) 2026 Lubos Dolezel
// Guest test: a button pressed in a window that closes on that press reads as up again once it is released, although
// the window the release belonged to is gone. Run it through cg-lost-button-release-x11.sh or -wayland.sh, which press
// and release a real button where it says.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>

static int down(void) {
    return CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft) ||
        CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft);
}

static BOOL closed;

@interface ClosingView : NSView
@end
@implementation ClosingView
- (BOOL) acceptsFirstMouse: (NSEvent *) event { return YES; }
- (void) mouseDown: (NSEvent *) event { [[self window] close]; closed = YES; }
@end

static void pump(void) {
    NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]
        inMode: NSDefaultRunLoopMode dequeue: YES];
    if (event)
        [NSApp sendEvent: event];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 400, 300)
            styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
        [window setReleasedWhenClosed: NO];
        [window setContentView: [[ClosingView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)]];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        for (int i = 0; i < 200; i++)
            pump();
        NSRect frame = [window frame];
        printf("READY %d %d\n", (int) NSMidX(frame),
            (int) (NSMaxY([[[NSScreen screens] objectAtIndex: 0] frame]) - NSMidY(frame)));
        for (int i = 0; i < 1500 && !closed; i++)
            pump();
        if (!closed) {
            printf("FAIL: no mouseDown\n");
            return 1;
        }
        // the driver holds the button for a while after the window is gone
        for (int i = 0; i < 20; i++)
            pump();
        printf("CLOSED held=%d\n", down());
        for (int i = 0; i < 500 && down(); i++)
            pump();
        printf(down() ? "FAIL: the button is still down after its release\n" : "PASS\n");
        return down();
    }
}
