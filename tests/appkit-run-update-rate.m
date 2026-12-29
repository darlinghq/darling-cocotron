// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// However fast events arrive, -[NSApplication run] brings the windows up to date at most once per frame of the display,
// so that the time between two updates is free for the events, timers and other run loop sources; a single event is
// still followed by an update at once (black-box, macOS 26.7.3: 1000 posted events a second give 60 update
// notifications a second, and a 60 Hz timer keeps its rate with a slow observer of them). A thread posts 1000 motion
// events a second, the update observer takes 4 ms. Prints one PASS or FAIL line per check; exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures, ticks, delivered, updates, counting;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static double now(void) {
    return [[NSProcessInfo processInfo] systemUptime];
}

@interface CountingApplication : NSApplication
@end

@implementation CountingApplication
- (void) sendEvent: (NSEvent *) event {
    if (counting && [event type] == NSEventTypeMouseMoved)
        delivered++;
    [super sendEvent: event];
}
@end

@interface Flood : NSObject {
  @public
    NSInteger window;
    double began;
}
@end

@implementation Flood
- (void) updated: (NSNotification *) note {
    if (counting)
        updates++;
    double end = now() + 0.004;
    while (now() < end)
        ;
}

- (void) tick: (NSTimer *) timer {
    if (counting)
        ticks++;
}

- (void) post: (id) argument {
    double start = now();
    for (int i = 0; i < 2000; i++) {
        @autoreleasepool {
            [NSApp postEvent: [NSEvent mouseEventWithType: NSEventTypeMouseMoved location: NSMakePoint(10 + i % 100, 10)
                                            modifierFlags: 0 timestamp: now() windowNumber: window context: nil
                                              eventNumber: i clickCount: 0 pressure: 0]
                     atStart: NO];
        }
        double wait = start + i / 1000.0 - now();
        if (wait > 0)
            usleep(wait * 1e6);
    }
}

- (void) begin: (NSTimer *) timer {
    counting = 1;
    began = now();
    [NSThread detachNewThreadSelector: @selector(post:) toTarget: self withObject: nil];
    [NSTimer scheduledTimerWithTimeInterval: 2.0 target: self selector: @selector(report:) userInfo: nil repeats: NO];
}

- (void) report: (NSTimer *) timer {
    double seconds = now() - began;
    counting = 0;
    printf("%.2f s: %d events, %d updates, %d timer ticks\n", seconds, delivered, updates, ticks);
    expect(delivered >= 1900, @"the posted events are delivered");
    expect(updates <= seconds * 66, @"the windows are updated at most once per frame");
    expect(updates >= seconds * 30, @"the windows are still updated while events arrive");
    expect(ticks >= seconds * 45, @"a 60 Hz timer is served while events are queued");

    // a single event while the program is idle
    updates = 0;
    counting = 1;
    [NSTimer scheduledTimerWithTimeInterval: 0.5 target: self selector: @selector(single:) userInfo: nil repeats: NO];
}

- (void) single: (NSTimer *) timer {
    updates = 0;
    [NSApp postEvent: [NSEvent otherEventWithType: NSEventTypeApplicationDefined location: NSZeroPoint modifierFlags: 0
                                        timestamp: now() windowNumber: 0 context: nil subtype: 0 data1: 0 data2: 0]
             atStart: NO];
    [NSTimer scheduledTimerWithTimeInterval: 0.2 target: self selector: @selector(finish:) userInfo: nil repeats: NO];
}

- (void) finish: (NSTimer *) timer {
    expect(updates >= 1, @"one event is followed by an update");
    exit(failures ? 1 : 0);
}
@end

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [CountingApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setAcceptsMouseMovedEvents: YES];
        [window makeKeyAndOrderFront: nil];
        [NSApp finishLaunching];

        Flood *flood = [[Flood alloc] init];
        flood->window = [window windowNumber];
        [[NSNotificationCenter defaultCenter] addObserver: flood selector: @selector(updated:)
                                                     name: NSApplicationDidUpdateNotification object: NSApp];
        [NSTimer scheduledTimerWithTimeInterval: 1.0 / 60 target: flood selector: @selector(tick:) userInfo: nil
                                        repeats: YES];
        [NSTimer scheduledTimerWithTimeInterval: 1.0 target: flood selector: @selector(begin:) userInfo: nil repeats: NO];
        [NSApp run];
    }
    return 1;
}
