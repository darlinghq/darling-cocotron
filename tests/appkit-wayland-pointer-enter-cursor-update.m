// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// When a window appears under a stationary pointer (or is moved under it), the pointer enters its surface without
// any motion event. A tracking area with NSTrackingCursorUpdate that lies under the pointer must still get
// cursorUpdate:, as it does on macOS when the mouse enters the window. Prints READY once the window is up, then
// "CURSORUPDATE" for each cursorUpdate: it gets, and PASS or FAIL when the driver script (which moves the window
// under the pointer, tests/appkit-wayland-pointer-enter-cursor-update.sh) has had the time to do so.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int cursorUpdates;

@interface EnterView : NSView
@end

@implementation EnterView
- (void) updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in [self trackingAreas])
        [self removeTrackingArea: area];
    [self addTrackingArea: [[[NSTrackingArea alloc]
            initWithRect: [self bounds]
                 options: NSTrackingCursorUpdate | NSTrackingActiveAlways | NSTrackingInVisibleRect
                   owner: self
                userInfo: nil] autorelease]];
}
- (void) cursorUpdate: (NSEvent *) event {
    cursorUpdates++;
    printf("CURSORUPDATE\n");
    fflush(stdout);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"pointer-enter-cursor-update"];
        EnterView *view = [[[EnterView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
        [window setContentView: view];
        [window makeKeyAndOrderFront: nil];
        printf("READY\n");
        fflush(stdout);
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 14];
        while ([end timeIntervalSinceNow] > 0) {
            NSEvent *event = [app nextEventMatchingMask: NSEventMaskAny
                                              untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                                                 inMode: NSDefaultRunLoopMode
                                                dequeue: YES];
            if (event != nil)
                [app sendEvent: event];
        }
        // The driver moves the window under the pointer after READY; at least one cursorUpdate: must have come from
        // the enter alone.
        if (cursorUpdates >= 1) {
            printf("PASS: cursorUpdate: on pointer enter without motion (%d)\n", cursorUpdates);
            return 0;
        }
        printf("FAIL: no cursorUpdate: after the window was moved under the pointer\n");
        return 1;
    }
}
