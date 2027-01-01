// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// The pace of -[NSOpenGLContext flushBuffer] at swap interval 1: a timer faster than the display and a plain flush loop
// stay near the refresh rate where the display paces swaps at all, and a 60 Hz timer that flushes keeps its rate when
// the program also flushes from an update notification of the application or of a window while events arrive (our design, see CGL's swap
// pacing). Prints one line per check; exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <unistd.h>

static NSOpenGLContext *context;
static void (*clearColor)(float, float, float, float);
static void (*clearBuffer)(unsigned);
static int failures, flushes;

static double now(void) {
    return [[NSProcessInfo processInfo] systemUptime];
}

static void draw(void) {
    clearColor((flushes % 16) / 16.0, 0, 0, 1);
    clearBuffer(0x4000 /* GL_COLOR_BUFFER_BIT */);
    [context flushBuffer];
}

static void expect(BOOL ok, NSString *what, double rate) {
    printf("%s: %s (%.1f/s)\n", ok ? "PASS" : "FAIL", [what UTF8String], rate);
    if (!ok)
        failures++;
}

@interface Probe : NSObject {
  @public
    NSInteger window;
    int ticks;
    volatile int posting;
}
@end

@implementation Probe
- (void) tick: (NSTimer *) timer {
    ticks++;
    flushes++;
    draw();
}

- (void) updated: (NSNotification *) note {
    draw();
}

- (void) post: (NSNumber *) rate {
    double start = now();
    for (int i = 0; posting; i++) {
        @autoreleasepool {
            [NSApp postEvent: [NSEvent mouseEventWithType: NSEventTypeMouseMoved location: NSMakePoint(10 + i % 100, 10)
                                            modifierFlags: 0 timestamp: now() windowNumber: window context: nil
                                              eventNumber: i clickCount: 0 pressure: 0]
                     atStart: NO];
        }
        double wait = start + i / [rate doubleValue] - now();
        if (wait > 0)
            usleep(wait * 1e6);
    }
}

// runs the application for two seconds with a flushing timer; returns the timer's rate
- (double) rateOfTimer: (double) interval events: (double) rate updateFlushes: (NSString *) update {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    if (update != nil)
        [center addObserver: self selector: @selector(updated:) name: update object: nil];
    NSThread *thread = nil;
    if (rate > 0) {
        posting = 1;
        thread = [[NSThread alloc] initWithTarget: self selector: @selector(post:) object: @(rate)];
        [thread start];
    }
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval: interval target: self selector: @selector(tick:)
                                                    userInfo: nil repeats: YES];
    [NSTimer scheduledTimerWithTimeInterval: 2.0 target: self selector: @selector(stop:) userInfo: nil repeats: NO];
    ticks = 0;
    double start = now();
    [NSApp run];
    double result = ticks / (now() - start);
    [timer invalidate];
    posting = 0;
    while (thread != nil && ![thread isFinished])
        usleep(1000);
    [center removeObserver: self];
    return result;
}

- (void) stop: (NSTimer *) timer {
    [NSApp stop: nil];
    [NSApp postEvent: [NSEvent otherEventWithType: NSEventTypeApplicationDefined location: NSZeroPoint modifierFlags: 0
                                        timestamp: now() windowNumber: 0 context: nil subtype: 0 data1: 0 data2: 0]
             atStart: YES];
}
@end

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSOpenGLPixelFormatAttribute attributes[] = {NSOpenGLPFADoubleBuffer, 0};
        NSOpenGLView *view = [[NSOpenGLView alloc]
                initWithFrame: NSMakeRect(0, 0, 300, 200)
                  pixelFormat: [[NSOpenGLPixelFormat alloc] initWithAttributes: attributes]];
        [window setContentView: view];
        [window setAcceptsMouseMovedEvents: YES];
        [window makeKeyAndOrderFront: nil];
        [NSApp finishLaunching];
        context = [view openGLContext];
        GLint one = 1;
        [context setValues: &one forParameter: NSOpenGLCPSwapInterval];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1.0]];
        [context makeCurrentContext];
        clearColor = dlsym(RTLD_DEFAULT, "glClearColor");
        clearBuffer = dlsym(RTLD_DEFAULT, "glClear");

        Probe *probe = [[Probe alloc] init];
        probe->window = [window windowNumber];

        double start = now();
        int count = 0;
        while (now() - start < 2.0) {
            draw();
            count++;
        }
        double loop = count / (now() - start);
        BOOL paced = loop < 200;
        if (paced)
            expect(loop > 40 && loop < 75, @"a flush loop runs at the refresh rate", loop);
        else
            printf("SKIP: this display does not pace swaps, a flush loop runs at %.0f/s\n", loop);

        for (int i = 0; i < 3; i++) {
            double events = i == 0 ? 0 : i == 1 ? 125 : 1000;
            double rate = [probe rateOfTimer: 0.001 events: events updateFlushes: nil];
            if (paced)
                expect(rate > 40 && rate < 75,
                       [NSString stringWithFormat: @"a 1 ms timer that flushes, %g events/s", events], rate);
            // -updateWindows posts the application's notification and each window's
            for (NSString *name in @[ NSApplicationDidUpdateNotification, NSWindowDidUpdateNotification ]) {
                rate = [probe rateOfTimer: 1.0 / 60 events: events updateFlushes: name];
                expect(rate > 48,
                       [NSString stringWithFormat: @"a 60 Hz timer with a flush per %@, %g events/s", name, events], rate);
            }
        }
    }
    return failures ? 1 : 0;
}
