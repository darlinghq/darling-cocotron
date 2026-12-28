// CFLAGS: -framework Foundation -framework AppKit -framework ApplicationServices
// Copyright (C) 2026 Darling contributors
//
// CGEventSetWindowLocation and CGEventGetWindowLocation: the location of an event in its window, from the window's top left
// corner. It goes with copies and with the event's data, CGEventSetLocation drops it, and it is the locationInWindow of the
// NSEvent, whatever the global location is. The functions are private; the values were observed on macOS 26.7.3 (arm64),
// where this test passes. It shows no window and posts nothing there. In Darling it also posts an event to itself.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n. Needs a window system.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <unistd.h>

extern void CGEventSetWindowLocation(CGEventRef event, CGPoint location);
extern CGPoint CGEventGetWindowLocation(CGEventRef event);

static int failures;

static void expect(double x, double y, double wantedX, double wantedY, const char *what) {
    BOOL ok = x == wantedX && y == wantedY;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        printf("     got %g,%g, expected %g,%g\n", x, y, wantedX, wantedY);
    failures += !ok;
}

static void expectWindowLocation(CGEventRef event, double x, double y, const char *what) {
    CGPoint point = CGEventGetWindowLocation(event);
    expect(point.x, point.y, x, y, what);
}

static CGEventRef inWindow(CGEventRef event, NSWindow *window) {
    // The field has no public name; the NSEvent takes its window from it
    CGEventSetIntegerValueField(event, (CGEventField) 51, [window windowNumber]);
    return event;
}

static CGEventRef press(void) {
    return CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, CGPointMake(300, 400), kCGMouseButtonLeft);
}

static NSWindow *makeWindow(NSUInteger style) {
    return [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 200, 500, 400)
                                       styleMask: style
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
}

int main(void) {
    [[NSAutoreleasePool alloc] init];
    alarm(30);
    [NSApplication sharedApplication];
#ifndef DARLING
    [NSApp setActivationPolicy: NSApplicationActivationPolicyProhibited];
#endif

    CGEventRef event = press();
    expectWindowLocation(event, 0, 0, "an event has none at first");
    CGEventSetWindowLocation(event, CGPointMake(12.25, 34.5));
    expectWindowLocation(event, 12.25, 34.5, "what was set is read back");
    CGPoint global = CGEventGetLocation(event);
    expect(global.x, global.y, 300, 400, "the global location stays");
    expectWindowLocation(CGEventCreateCopy(event), 12.25, 34.5, "a copy has it");
    expectWindowLocation(CGEventCreateFromData(NULL, CGEventCreateData(NULL, event)), 12.25, 34.5, "the event's data has it");
    CGEventSetLocation(event, CGPointMake(310, 420));
    expectWindowLocation(event, -1, -1, "CGEventSetLocation drops it");
    CGEventSetWindowLocation(NULL, CGPointMake(1, 2));
    expectWindowLocation(NULL, 0, 0, "NULL is allowed");

    event = press();
    NSPoint before = [[NSEvent eventWithCGEvent: event] locationInWindow];
    CGEventSetWindowLocation(event, CGPointMake(12.25, 34.5));
    NSPoint point = [[NSEvent eventWithCGEvent: event] locationInWindow];
    expect(point.x, point.y, before.x, before.y, "without a window the NSEvent has the global location");

    const NSUInteger styles[] = {NSWindowStyleMaskBorderless, NSWindowStyleMaskTitled};
    for (int i = 0; i < 2; i++) {
        NSWindow *window = makeWindow(styles[i]);
        CGFloat height = [window frame].size.height;
        event = inWindow(press(), window);
        CGEventSetWindowLocation(event, CGPointMake(12.25, 34.5));
        point = [[NSEvent eventWithCGEvent: event] locationInWindow];
        expect(point.x, point.y, 12.25, height - 34.5, i ? "a press in a titled window" : "a press in a borderless window");
        CGEventSetWindowLocation(event, CGPointMake(-5, height + 10));
        point = [[NSEvent eventWithCGEvent: event] locationInWindow];
        expect(point.x, point.y, -5, -10, "a location outside the window");
        event = inWindow(CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 1), window);
        CGEventSetWindowLocation(event, CGPointMake(12.25, 34.5));
        NSEvent *scroll = [NSEvent eventWithCGEvent: event];
        point = [scroll locationInWindow];
        expect(point.x, point.y, 12.25, height - 34.5, "a scroll in the window");
        expect([scroll windowNumber], 0, [window windowNumber], 0, "it names the window");
    }

#ifdef DARLING
    NSWindow *window = makeWindow(NSWindowStyleMaskBorderless);
    [NSApp finishLaunching];
    event = inWindow(press(), window);
    CGEventSetWindowLocation(event, CGPointMake(12.25, 34.5));
    CGEventPostToPid(getpid(), event);
    NSEvent *posted = [NSApp nextEventMatchingMask: NSEventMaskLeftMouseDown
                                         untilDate: [NSDate dateWithTimeIntervalSinceNow: 5]
                                            inMode: NSDefaultRunLoopMode
                                           dequeue: YES];
    expect([posted windowNumber], 0, [window windowNumber], 0, "a posted press names the window");
    point = [posted locationInWindow];
    expect(point.x, point.y, 12.25, 400 - 34.5, "a posted press");
#endif

    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
