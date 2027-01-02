// SPDX-License-Identifier: MIT
// Copyright (C) 2027 Lubos Dolezel
//
// QUIRK test: while a popover is shown its window is a child window of the window it is shown from, also when that is the
// window of another popover. It moves with that window and leaves it when the popover closes. Passes unchanged on
// macOS 27.3, and on macOS 26.7.3 but for the move, which shifts a popover by another distance there. Needs a display
// connection.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void report(const char *name, BOOL ok) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

static void pump(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    do {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    } while ([end timeIntervalSinceNow] > 0);
}

static NSWindow *makeWindow(CGFloat x) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(x, 350, 300, 200) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    [window makeKeyAndOrderFront: nil];
    return window;
}

static NSPopover *makePopover(CGFloat width, CGFloat height) {
    NSPopover *popover = [[NSPopover alloc] init];
    NSViewController *controller = [[[NSViewController alloc] init] autorelease];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, width, height)] autorelease]];
    [popover setAnimates: NO];
    [popover setBehavior: NSPopoverBehaviorApplicationDefined];
    [popover setContentViewController: controller];
    return popover;
}

static NSWindow *windowOf(NSPopover *popover) {
    return [[[popover contentViewController] view] window];
}

static BOOL isOnlyChild(NSWindow *child, NSWindow *parent) {
    return child != nil && [child parentWindow] == parent && [[parent childWindows] count] == 1 &&
           [[parent childWindows] objectAtIndex: 0] == child;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        NSWindow *first = makeWindow(300), *second = makeWindow(700);
        pump(1);
        NSRect middle = NSMakeRect(140, 90, 20, 20);

        NSPopover *popover = makePopover(90, 50);
        [popover showRelativeToRect: middle ofView: [first contentView] preferredEdge: NSMinYEdge];
        NSWindow *own = [[windowOf(popover) retain] autorelease];
        report("the window of a popover is a child window", isOnlyChild(own, first));
        report("it is a panel that can become key but not main",
               [own isKindOfClass: [NSPanel class]] && [own canBecomeKeyWindow] && ![own canBecomeMainWindow]);
        pump(0.5);
        report("it is on screen", [own isVisible] && [popover isShown]);

        NSRect before = [own frame];
        NSPoint origin = [first frame].origin;
        [first setFrameOrigin: NSMakePoint(origin.x + 30, origin.y + 20)];
        pump(0.3);
        NSRect after = [own frame];
        report("it moves with the window", fabs(after.origin.x - before.origin.x - 30) < 1 && fabs(after.origin.y - before.origin.y - 20) < 1);

        NSPopover *nested = makePopover(40, 30);
        [nested showRelativeToRect: NSZeroRect ofView: [[popover contentViewController] view] preferredEdge: NSMinYEdge];
        report("a popover shown from a popover is a child of its window", isOnlyChild(windowOf(nested), own));
        report("the window has the first popover only", isOnlyChild(own, first));
        pump(0.3);
        [nested close];
        pump(0.3);
        report("the nested one leaves when it closes", [[own childWindows] count] == 0 && isOnlyChild(own, first));

        NSWindow *closed = own;
        [popover close];
        pump(0.5);
        report("a closed popover is attached to no window", [[first childWindows] count] == 0 && [closed parentWindow] == nil);

        [popover showRelativeToRect: middle ofView: [second contentView] preferredEdge: NSMinYEdge];
        pump(0.3);
        report("shown again from another window it is a child of that one",
               isOnlyChild(windowOf(popover), second) && [[first childWindows] count] == 0);
        [popover close];
        pump(0.3);

        printf("failures=%d\n", failures);
        return failures != 0;
    }
}
