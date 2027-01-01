// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A window shown, or hidden, under a pointer that stays still is the one the next press and scroll go to, and its
// tracking area learns that the pointer is there. Run by appkit-wayland-window-under-pointer.sh, which moves and
// presses the pointer at the STEP lines.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static NSString *sEntered, *sDown, *sScrolled;
static NSMutableString *sExited;
static int sFailures, sStep;

static void expect(BOOL good, const char *what) {
    printf("%s %s (entered %s, pressed %s)\n", good ? "PASS" : "FAIL", what, [sEntered UTF8String] ?: "none",
           [sDown UTF8String] ?: "none");
    fflush(stdout);
    if (!good)
        sFailures++;
}

@interface ProbeView : NSView { @public NSString *name; }
@end

@implementation ProbeView
- (void) updateTrackingAreas {
    for (NSTrackingArea *area in [[[self trackingAreas] copy] autorelease])
        [self removeTrackingArea: area];
    [self addTrackingArea: [[[NSTrackingArea alloc] initWithRect: [self bounds]
                                                         options: NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways
                                                           owner: self
                                                        userInfo: nil] autorelease]];
    [super updateTrackingAreas];
}
- (void) mouseEntered: (NSEvent *) event { sEntered = name; }
- (void) mouseExited: (NSEvent *) event {
    [sExited appendString: name];
    if ([sEntered isEqual: name])
        sEntered = nil;
}
- (void) mouseDown: (NSEvent *) event { sDown = name; }
- (void) scrollWheel: (NSEvent *) event { sScrolled = name; }
- (BOOL) acceptsFirstMouse: (NSEvent *) event { return YES; }
- (void) drawRect: (NSRect) rect {
    [[name isEqual: @"A"] ? [NSColor whiteColor] : [NSColor grayColor] set];
    NSRectFill(rect);
}
@end

static void run(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

// Asks the driver for the pointer action of this step and waits until it has arrived, or a few seconds.
static void step(NSString * __strong *result) {
    printf("STEP %d\n", ++sStep);
    fflush(stdout);
    for (int i = 0; i < 100 && (result == NULL || *result == nil); i++)
        run(0.1);
}

static NSWindow *window(NSRect frame, NSString *name) {
    NSWindow *w = [[NSPanel alloc] initWithContentRect: frame
                                             styleMask: NSTitledWindowMask
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
    ProbeView *view = [[[ProbeView alloc] initWithFrame: NSMakeRect(0, 0, frame.size.width, frame.size.height)] autorelease];
    view->name = name;
    [w setContentView: view];
    [view updateTrackingAreas];
    return w;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    sExited = [NSMutableString new];
    NSWindow *a = [[NSWindow alloc] initWithContentRect: NSMakeRect(240, 180, 800, 600)
                                              styleMask: NSTitledWindowMask
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
    ProbeView *view = [[[ProbeView alloc] initWithFrame: NSMakeRect(0, 0, 800, 600)] autorelease];
    view->name = @"A";
    [a setContentView: view];
    [view updateTrackingAreas];
    [a makeKeyAndOrderFront: nil];
    NSWindow *b = window(NSMakeRect(440, 330, 400, 300), @"B");
    run(2);
    printf("READY\n");
    fflush(stdout);
    // The driver moves the pointer to the middle, which is over A.
    step(&sEntered);
    expect([sEntered isEqual: @"A"], "pointer is over A");

    [sExited setString: @""];
    [b makeKeyAndOrderFront: nil];
    run(2);
    expect([sEntered isEqual: @"B"], "a window shown under the still pointer is entered");
    expect([sExited isEqual: @"A"], "the window it covers is exited");
    sDown = nil;
    step(&sDown);
    expect([sDown isEqual: @"B"], "a press without motion goes to the window shown under the pointer");
    run(0.5);
    sScrolled = nil;
    step(&sScrolled);
    expect([sScrolled isEqual: @"B"], "a scroll without motion goes to the window shown under the pointer");

    [sExited setString: @""];
    [b orderOut: nil];
    run(2);
    expect([sExited isEqual: @"B"], "the hidden window is exited");
    expect([sEntered isEqual: @"A"], "the window below is entered when the window above it is hidden");
    sDown = nil;
    step(&sDown);
    expect([sDown isEqual: @"A"], "a press without motion goes to the window below a hidden one");
    run(0.5);

    // Shown again, the window adds nothing to its owner that the compositor has to lay out anew, so no compositor
    // tells the pointer of it.
    [b makeKeyAndOrderFront: nil];
    run(2);
    sDown = nil;
    step(&sDown);
    expect([sDown isEqual: @"B"], "a press without motion goes to the window shown again");
    run(0.5);

    // Hidden and shown again with nothing from the pointer in between: wlroots keeps the pointer on the surface all the time
    // and sends no enter. The motion is to near the left edge of the window, and the next one to the left of it.
    [b orderOut: nil];
    run(0.5);
    [b makeKeyAndOrderFront: nil];
    run(2);
    sDown = nil;
    step(&sDown);
    expect([sDown isEqual: @"B"], "a press after a motion goes to the window shown again");
    run(0.5);
    sDown = nil;
    step(&sDown);
    expect([sDown isEqual: @"A"], "a press beside the window shown again goes to the one below");

    printf("%s\n", sFailures == 0 ? "OK" : "FAILED");
    fflush(stdout);
    [pool drain];
    return sFailures != 0;
}
