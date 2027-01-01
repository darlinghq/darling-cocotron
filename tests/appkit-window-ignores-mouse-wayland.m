// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Darling contributors
//
// -[NSWindow setIgnoresMouseEvents:] on Wayland: scrolls and clicks of the pointer go through a window that ignores the
// mouse to the window below it, whether that was set while the window was visible or before it was shown, and
// +[NSWindow windowNumberAtPoint:belowWindowWithWindowNumber:] names the window they go to.
// The pointer is moved by appkit-window-ignores-mouse-wayland.sh: "SCROLL x y" and "CLICK x y" ask for it there.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static NSWindow *below, *above;

static void run(NSTimeInterval seconds, NSEvent **input) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                       untilDate: end
                                          inMode: NSDefaultRunLoopMode
                                         dequeue: YES]) != nil) {
        if (input != NULL && ([event type] == NSEventTypeScrollWheel || [event type] == NSEventTypeLeftMouseDown)) {
            *input = event;
            return;
        }
        [NSApp sendEvent: event];
    }
}

static int failures;

static void expect(const char *input, NSWindow *window, const char *what) {
    NSSize screen = [[NSScreen mainScreen] frame].size;
    NSEvent *event = nil;
    run(1, NULL); // what was changed reaches the compositor
    printf("%s %d %d\n", input, (int) screen.width / 2, (int) screen.height / 2);
    run(5, &event);
    // The lookup names the window that the press goes to.
    NSInteger found = [NSWindow windowNumberAtPoint: NSMakePoint(screen.width / 2, screen.height / 2) belowWindowWithWindowNumber: 0];
    BOOL ok = found == [window windowNumber];
    printf("%s +windowNumberAtPoint: names the window: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
    ok = event != nil && [event window] == window;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        printf("     got %s\n", event == nil ? "nothing" : [event window] == above ? "the window above" : "the window below");
    failures += !ok;
}

// Large enough to be over the middle of the screen wherever the compositor puts it
static NSWindow *makeWindow(NSString *title, BOOL ignoresMouse) {
    NSRect screen = [[NSScreen mainScreen] frame];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSInsetRect(screen, screen.size.width / 8, screen.size.height / 8)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setTitle: title];
    [window setIgnoresMouseEvents: ignoresMouse];
    [window makeKeyAndOrderFront: nil];
    run(1, NULL);
    return window;
}

int main(void) {
    [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IOLBF, 0);
    alarm(60);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    below = makeWindow(@"Below", NO);
    above = makeWindow(@"Above", YES);

    expect("SCROLL", below, "the pointer goes through a window that ignored the mouse before it was shown");
    [above setIgnoresMouseEvents: NO];
    expect("SCROLL", above, "the window, which is in front, gets the input when it stops to ignore the mouse");
    [above setIgnoresMouseEvents: YES];
    expect("SCROLL", below, "the pointer goes through a visible window that starts to ignore the mouse");
    expect("CLICK", below, "and so does a click");

    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
