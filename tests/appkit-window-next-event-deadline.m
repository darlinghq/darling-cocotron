// Copyright (C) 2026 Darling Developers
//
// -[NSWindow nextEventMatchingMask:untilDate:inMode:dequeue:] returns nil once the date has passed, returns a posted
// event that matches the mask, and does not let an event outside the mask end or lengthen the wait
// (https://developer.apple.com/documentation/appkit/nswindow/nextevent(matching:until:inmode:dequeue:)).
// A wait that never ends is reported by the alarm. Needs a window server. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static NSEvent *mouse(NSEventType type, NSWindow *window) {
    return [NSEvent mouseEventWithType: type
                              location: NSMakePoint(10, 10)
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: [window windowNumber]
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 0];
}

static NSTimeInterval waited;

// Waits 0.2 s for a release of the left button.
static NSEvent *waitForRelease(NSWindow *window) {
    NSDate *start = [NSDate date];
    NSEvent *event = [window nextEventMatchingMask: NSLeftMouseUpMask
                                         untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]
                                            inMode: NSEventTrackingRunLoopMode
                                           dequeue: YES];

    waited = -[start timeIntervalSinceNow];
    return event;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        alarm(30);
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window makeKeyAndOrderFront: nil];
        [NSApp discardEventsMatchingMask: NSLeftMouseUpMask | NSRightMouseUpMask beforeEvent: nil];

        expect(waitForRelease(window) == nil && waited >= 0.15 && waited < 2, "no event: nil once the date has passed");

        [NSApp postEvent: mouse(NSLeftMouseUp, window) atStart: NO];
        expect([waitForRelease(window) type] == NSLeftMouseUp && waited < 0.15, "a posted matching event is returned at once");

        [NSApp postEvent: mouse(NSRightMouseUp, window) atStart: NO];
        expect(waitForRelease(window) == nil && waited >= 0.15 && waited < 2, "an event outside the mask does not end the wait");
        [NSApp discardEventsMatchingMask: NSRightMouseUpMask beforeEvent: nil];
    }
    printf(failures ? "FAILED: %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
