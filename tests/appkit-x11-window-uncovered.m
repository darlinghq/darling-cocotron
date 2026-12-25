// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// The window stack changing under a pointer that stays still sends mouseExited: to the tracking areas of the window
// the pointer is no longer over and mouseEntered: to those of the window now under it: a window shown over the
// pointer, hidden, closed, moved away or sent back. Observed on macOS 10.14.4 and 26.7.3 with two overlapping
// windows. Needs an X session with a window manager; skipped on other backends. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

// NSDisplay is AppKit's private backend class; only what the test calls is declared.
@interface NSDisplay : NSObject
+ (NSDisplay *) currentDisplay;
@end

static NSMutableString *sLog;
static int sFailures;

@interface TrackedView : NSView {
@public
    NSString *name;
}
@end
@implementation TrackedView
- (void) updateTrackingAreas {
    for (NSTrackingArea *area in [[[self trackingAreas] copy] autorelease])
        [self removeTrackingArea: area];
    [self addTrackingArea: [[[NSTrackingArea alloc]
                                   initWithRect: [self bounds]
                                        options: NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways
                                          owner: self
                                       userInfo: nil] autorelease]];
    [super updateTrackingAreas];
}
- (void) mouseEntered: (NSEvent *) event {
    [sLog appendFormat: @"+%@", name];
}
- (void) mouseExited: (NSEvent *) event {
    [sLog appendFormat: @"-%@", name];
}
@end

static void pump(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

// Waits for the exits and entries of the last change, then compares them (in order) with what is expected.
static void expect(NSString *expected, const char *what) {
    for (int i = 0; i < 40 && ![sLog isEqual: expected]; i++)
        pump(0.05);
    pump(0.3);
    BOOL good = [sLog isEqual: expected];
    printf("%s %s (got \"%s\", want \"%s\")\n", good ? "PASS" : "FAIL", what, [sLog UTF8String], [expected UTF8String]);
    if (!good)
        sFailures++;
    [sLog setString: @""];
}

static NSWindow *window(NSRect frame, NSString *name) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect: frame
                                             styleMask: NSTitledWindowMask
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
    [w setReleasedWhenClosed: NO];
    TrackedView *view = [[[TrackedView alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame))]
            autorelease];
    view->name = name;
    [w setContentView: view];
    [view updateTrackingAreas];
    return w;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (![NSStringFromClass([[NSDisplay currentDisplay] class]) hasPrefix: @"X11"]) {
            printf("SKIP: not the X11 backend\n");
            return 0;
        }
        sLog = [[NSMutableString alloc] init];
        [NSApp activateIgnoringOtherApps: YES];

        NSWindow *a = window(NSMakeRect(200, 200, 500, 400), @"A");
        NSWindow *b = window(NSMakeRect(325, 300, 250, 200), @"B");

        // The middle of both windows, in the global CoreGraphics space (y down).
        CGFloat screenHeight = [[NSScreen mainScreen] frame].size.height;
        CGWarpMouseCursorPosition(CGPointMake(10, 10));
        pump(1);
        CGWarpMouseCursorPosition(CGPointMake(450, screenHeight - 400));
        pump(1);
        [sLog setString: @""];

        [a makeKeyAndOrderFront: nil];
        expect(@"+A", "a window shown under the pointer is entered");
        [b makeKeyAndOrderFront: nil];
        expect(@"-A+B", "a window shown over it takes the pointer");
        [b orderOut: nil];
        expect(@"-B+A", "hiding it gives the pointer back");
        [b orderFront: nil];
        expect(@"-A+B", "shown again");
        [b close];
        expect(@"-B+A", "closed");
        [b orderFront: nil];
        expect(@"-A+B", "shown after closing");
        [b orderBack: nil];
        expect(@"-B+A", "sent behind the other window");
        [b orderFront: nil];
        expect(@"-A+B", "brought to the front");
        NSPoint origin = [b frame].origin;
        [b setFrameOrigin: NSMakePoint(origin.x + 450, origin.y)];
        expect(@"-B+A", "moved from under the pointer");
        [b setFrameOrigin: origin];
        expect(@"-A+B", "moved back under the pointer");
        [b orderOut: nil];
        expect(@"-B+A", "hidden again");
        [a orderOut: nil];
        expect(@"-A", "the last window hidden is exited");
    }
    printf(sFailures ? "FAILED\n" : "OK\n");
    return sFailures ? 1 : 0;
}
