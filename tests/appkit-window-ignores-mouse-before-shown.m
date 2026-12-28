// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Darling contributors
//
// A click goes through a window that already ignored mouse events (-setIgnoresMouseEvents: YES) when it was shown, to
// the window below it, also after the window was hidden and shown again; and the window takes clicks again when it stops
// to ignore them. A window manager that frames the window must learn the input region that was set before.
// Driven by appkit-window-ignores-mouse-before-shown-x11.sh, which clicks where a line "CLICK x y" says (root
// coordinates, top left origin).
// Prints PASS or FAIL lines, then ALL PASSED or FAILED.
#import <AppKit/AppKit.h>
#include <stdio.h>

static NSWindow *below, *above;
static int failed;

static NSWindow *spin(NSTimeInterval seconds)
{
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES])) {
        if ([event type] == NSEventTypeLeftMouseDown)
            return [event window];
        [NSApp sendEvent:event];
    }
    return nil;
}

static NSWindow *makeWindow(NSString *title, NSRect content)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:content
                                                   styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setTitle:title];
    return window;
}

// Clicks in the middle of both windows, with "above" in front
static void expectClick(NSWindow *window, const char *what)
{
    NSRect both = NSIntersectionRect([above frame], [below frame]);
    CGFloat height = [[[NSScreen screens] objectAtIndex:0] frame].size.height;
    [above orderFront:nil];
    spin(1);
    printf("CLICK %ld %ld\n", lround(NSMidX(both)), lround(height - NSMidY(both)));
    fflush(stdout);
    NSWindow *hit = spin(10);
    printf("%s: %s%s\n", hit == window ? "PASS" : "FAIL", what,
           hit == window ? "" : hit == above ? " (the window above got it)" : hit == below ? " (the window below got it)" : " (no click)");
    if (hit != window)
        failed = 1;
    spin(0.5);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        below = makeWindow(@"ignores-mouse below", NSMakeRect(200, 200, 600, 400));
        above = makeWindow(@"ignores-mouse above", NSMakeRect(300, 250, 400, 300));
        [below makeKeyAndOrderFront:nil];
        spin(1);

        [above setIgnoresMouseEvents:YES];
        expectClick(below, "a click goes through a window that ignored the mouse before it was shown");
        [above orderOut:nil];
        spin(0.5);
        expectClick(below, "and after the window was hidden and shown again");
        [above setIgnoresMouseEvents:NO];
        expectClick(above, "the window takes the click when it stops to ignore the mouse");
    }
    printf(failed ? "FAILED\n" : "ALL PASSED\n");
    return failed;
}
