// Copyright (C) 2026 Darling contributors
// Licensed under the MIT license, the same as the rest of this project.
//
// One thread draws and flushes a window while the main thread moves a layer in it. The layer has a surface of its own, and
// to show it the main thread commits the window's surface, which must not happen in the middle of a frame of the other
// thread: with explicit sync (linux-drm-syncobj) such a commit is a protocol error, and the program loses its connection.
// The other thread is made slow between the attach and the request of the frame callback, where the gap is short otherwise.
// Run it with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DEBUG=1 in any compositor with subsurfaces, and give its stderr to
// appkit-wayland-layer-commit-thread-check.py. Build with -framework AppKit -framework QuartzCore.
// Prints DONE with the numbers of frames and moves.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdatomic.h>
#include <stdio.h>
#include <unistd.h>

static NSWindow *window;
static atomic_int frames, stop, stopped;

static void *(*frameCallback)(id, SEL);
static void *slowFrameCallback(id self, SEL selector) {
    if (![NSThread isMainThread])
        usleep(1000);
    return frameCallback(self, selector);
}

@interface Drawing : NSView
@end
@implementation Drawing
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithCalibratedRed: (atomic_load(&frames) % 50) / 50.0 green: 0.4 blue: 0.2 alpha: 1] set];
    NSRectFill(rect);
}
- (void) drawFrames: (id) unused {
    while (!atomic_load(&stop)) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        [self display];
        [window flushWindow];
        atomic_fetch_add(&frames, 1);
        [pool drain];
        usleep(20000); // less often than the screen shows frames: then this thread presents each one itself
    }
    atomic_store(&stopped, 1);
}
@end

int main(void) {
    [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 400, 300)
                                         styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    Drawing *view = [[[Drawing alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    [window setContentView: view];
    NSView *layered = [[[NSView alloc] initWithFrame: NSMakeRect(50, 100, 300, 150)] autorelease];
    [layered setWantsLayer: YES];
    [view addSubview: layered];
    CALayer *box = [CALayer layer];
    [box setFrame: CGRectMake(0, 0, 60, 60)];
    [box setBackgroundColor: CGColorGetConstantColor(kCGColorBlack)];
    [[layered layer] addSublayer: box];
    [window makeKeyAndOrderFront: nil];

    Method method = class_getInstanceMethod(objc_getClass("CGSWindowWayland"), sel_registerName("newFrameCallback"));
    if (method == NULL) {
        printf("FAIL: no Wayland backend, or it asks for frame callbacks in another way now\n");
        return 1;
    }
    frameCallback = (void *(*)(id, SEL)) method_setImplementation(method, (IMP) slowFrameCallback);

    NSDate *start = [NSDate date];
    BOOL drawing = NO;
    int moves = 0;
    while (!atomic_load(&stopped)) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.002]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        NSTimeInterval now = -[start timeIntervalSinceNow];
        if (!drawing && now > 1) {
            drawing = YES;
            [NSThread detachNewThreadSelector: @selector(drawFrames:) toTarget: view withObject: nil];
        }
        if (drawing) {
            [CATransaction begin];
            [CATransaction setDisableActions: YES];
            [box setPosition: CGPointMake(30 + moves++ % 200, 40)];
            [CATransaction commit];
            [CATransaction flush];
        }
        atomic_store(&stop, now > 7);
        [pool drain];
    }
    printf("DONE %d frames, %d moves\n", atomic_load(&frames), moves);
    return 0;
}
