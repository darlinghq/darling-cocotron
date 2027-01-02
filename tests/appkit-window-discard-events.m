// NSWindow -discardEventsMatchingMask:beforeEvent: forwards to NSApp to remove
// queued matching events preceding lastEvent (or all matching events when nil).
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

static NSEvent *makeAppEvent(NSInteger windowNumber, short subtype) {
    return [NSEvent otherEventWithType: NSEventTypeApplicationDefined
                              location: NSZeroPoint
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: windowNumber
                               context: nil
                               subtype: subtype
                                 data1: 0
                                 data2: 0];
}

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO] autorelease];
        [win setReleasedWhenClosed: NO];

        NSInteger wnum = [win windowNumber];
        NSEvent *e1 = makeAppEvent(wnum, 1);
        NSEvent *e2 = makeAppEvent(wnum, 2);
        NSEvent *e3 = makeAppEvent(wnum, 3);
        [app postEvent: e1 atStart: NO];
        [app postEvent: e2 atStart: NO];
        [app postEvent: e3 atStart: NO];

        // Non-matching mask and zero mask must leave queued events untouched
        [win discardEventsMatchingMask: 0 beforeEvent: nil];
        [win discardEventsMatchingMask: NSEventMaskKeyDown beforeEvent: nil];

        // Discard matching events before e2: e1 is removed, e2 and e3 stay
        [win discardEventsMatchingMask: NSEventMaskApplicationDefined beforeEvent: e2];
        NSEvent *got1 = [app nextEventMatchingMask: NSEventMaskApplicationDefined
                                         untilDate: [NSDate distantPast]
                                            inMode: NSDefaultRunLoopMode
                                           dequeue: YES];
        CHECK(got1 != nil && [got1 subtype] == 2, "e1 discarded, e2 dequeued first");

        // Non-matching mask still leaves e3 queued
        [win discardEventsMatchingMask: NSEventMaskKeyDown beforeEvent: nil];
        NSEvent *peek = [app nextEventMatchingMask: NSEventMaskApplicationDefined
                                         untilDate: [NSDate distantPast]
                                            inMode: NSDefaultRunLoopMode
                                           dequeue: NO];
        CHECK(peek != nil && [peek subtype] == 3, "non-matching mask leaves e3 queued");

        // Discard remaining matching events with beforeEvent: nil
        [win discardEventsMatchingMask: NSEventMaskApplicationDefined beforeEvent: nil];
        NSEvent *got2 = [app nextEventMatchingMask: NSEventMaskApplicationDefined
                                         untilDate: [NSDate distantPast]
                                            inMode: NSDefaultRunLoopMode
                                           dequeue: YES];
        CHECK(got2 == nil, "beforeEvent: nil discards remaining matching events");

        [win close];
    }
    printf(failures ? "FAIL appkit-window-discard-events\n" : "PASS appkit-window-discard-events\n");
    return failures != 0;
}
