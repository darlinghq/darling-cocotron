// CFLAGS: -framework Foundation -framework AppKit -framework ApplicationServices
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling contributors
//
// Disconnects the mouse from the cursor and connects it again while another thread orders a window. That thread takes the
// compositor's events meanwhile, also that the pointer is over another window now, for which the pointer lock is made anew.
// The program must survive it: a second lock of a surface ends the connection.
// Driven by appkit-wayland-pointer-lock-threads.sh, which moves the upper one of two windows from under the pointer and back.
// Prints PASS/FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdio.h>

static int failures, entered;

@interface Entered : NSView
@end
@implementation Entered
- (void) mouseEntered: (NSEvent *) event {
    entered++;
}
@end

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void pump(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    do {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.004]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    } while ([end timeIntervalSinceNow] > 0);
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int i = 0; i < 2; i++) {
            NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400)
                                                           styleMask: NSTitledWindowMask
                                                             backing: NSBackingStoreBuffered
                                                               defer: NO];
            [window setTitle: i == 0 ? @"pointer-lock-a" : @"pointer-lock-b"];
            NSView *view = [[Entered alloc] initWithFrame: [[window contentView] bounds]];
            [window setContentView: view];
            [view addTrackingRect: [view bounds] owner: view userData: NULL assumeInside: NO];
            [window makeKeyAndOrderFront: nil];
            pump(0.5);
        }
        printf("READY\n");
        pump(2);

        // Never drawn, so it is not shown; ordering it waits for the compositor all the same.
        CGSConnectionID connection = CGSMainConnectionID();
        CGSWindowID other = 0;
        CGSRegionRef region = NULL;
        CGRect rect = CGRectMake(900, 700, 60, 60);
        CGSNewRegionWithRect(&rect, &region);
        expect(CGSNewWindow(connection, 0, 0, 0, region, &other) == kCGErrorSuccess, "a window for the other thread");
        __block _Atomic BOOL stop = NO;
        dispatch_semaphore_t stopped = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            while (!stop) {
                CGSOrderWindow(connection, other, kCGSOrderAbove, 0);
                CGSOrderWindow(connection, other, kCGSOrderOut, 0);
            }
            dispatch_semaphore_signal(stopped);
        });
        entered = 0;
        int changes = 0;
        for (NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 20]; [end timeIntervalSinceNow] > 0; changes++) {
            CGAssociateMouseAndMouseCursorPosition(changes % 2);
            if (changes % 5 == 0)
                pump(0);
        }
        stop = YES;
        // Whether the other thread comes back from its last call is not the subject here.
        for (int i = 0; i < 20 && dispatch_semaphore_wait(stopped, DISPATCH_TIME_NOW) != 0; i++)
            pump(0.1);
        CGAssociateMouseAndMouseCursorPosition(true);
        pump(0.5);
        printf("%d changes, the pointer came to a window %d times\n", changes, entered);
        expect(entered >= 100, "the pointer was over the one window and the other");
        expect(YES, "the program survives it");
        if (failures)
            printf("FAILED %d\n", failures);
        else
            printf("ALL PASSED\n");
    }
    return failures != 0;
}
