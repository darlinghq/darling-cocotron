// CFLAGS: -framework Foundation -framework AppKit -framework ApplicationServices
// Copyright (C) 2026 Darling contributors
//
// A pointer event that a process posts (CGEventPost, or CGEventPostToPid to itself) without naming a window reaches the
// process's own window at its location: the frontmost one that does not ignore mouse events. A drag and a release stay with
// the window of the press. An event outside the windows has no window, and one that names a window keeps it.
// With two screens the same is checked for a window on the second one.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n. Not run on macOS, because it posts events: the expected values
// follow from the documentation of kCGMouseEventWindowUnderMousePointer, ignoresMouseEvents and acceptsMouseMovedEvents.
// Needs a window system (DISPLAY, or WAYLAND_DISPLAY with DARLING_APPKIT_BACKEND=wayland) whose pointer is left alone.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int failures, presses;

static void expect(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    failures += !ok;
}

@interface Target : NSObject
@end
@implementation Target
- (void) press: (id) sender {
    presses++;
}
@end

static void pump(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                       untilDate: end
                                          inMode: NSDefaultRunLoopMode
                                         dequeue: YES]) != nil)
        [NSApp sendEvent: event];
}

// The global (top left) position of a point of the screen in AppKit's coordinates
static CGPoint global(NSPoint point) {
    return CGPointMake(point.x, CGDisplayBounds(CGMainDisplayID()).size.height - point.y);
}

static CGEventRef makeEvent(CGEventType type, NSPoint at, int button) {
    CGEventRef event = type == kCGEventScrollWheel ? CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 1)
                                                   : CGEventCreateMouseEvent(NULL, type, global(at), button);
    CGEventSetLocation(event, global(at));
    return event;
}

static BOOL toPid;
static void post(CGEventRef event) {
    if (toPid)
        CGEventPostToPid(getpid(), event);
    else
        CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

// Posts an event and checks the window and the location of the NSEvent that comes of it
static void checkEvent(CGEventType type, NSPoint at, int button, NSWindow *window, NSString *what) {
    post(makeEvent(type, at, button));
    NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskFromType((NSEventType) type)
                                        untilDate: [NSDate dateWithTimeIntervalSinceNow: 2]
                                           inMode: NSDefaultRunLoopMode
                                          dequeue: YES];
    NSPoint location = [event locationInWindow];
    NSPoint origin = window != nil ? [window frame].origin : NSZeroPoint;
    BOOL ok = event != nil && [event window] == window && [event windowNumber] == (window != nil ? [window windowNumber] : 0) &&
              fabs(location.x + origin.x - at.x) < 0.01 && fabs(location.y + origin.y - at.y) < 0.01;
    expect(ok, what);
    if (!ok)
        printf("     window %ld (expected %ld), location %g,%g\n", (long) [event windowNumber],
               window != nil ? (long) [window windowNumber] : 0, location.x, location.y);
}

static NSWindow *makeWindow(NSRect frame) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    return window;
}

static NSPoint inWindow(NSWindow *window, CGFloat x, CGFloat y) {
    NSRect frame = [window frame];
    return NSMakePoint(NSMinX(frame) + x, NSMinY(frame) + y);
}

static void clickButton(NSWindow *window, const char *how) {
    NSPoint at = inWindow(window, 60, 35);
    presses = 0;
    post(makeEvent(kCGEventLeftMouseDown, at, 0));
    post(makeEvent(kCGEventLeftMouseUp, at, 0));
    pump(0.5);
    expect(presses == 1, [NSString stringWithFormat: @"%s: a click presses the button under it once (%d)", how, presses]);
}

static void testEveryType(NSWindow *window, NSString *where) {
    static const struct {
        CGEventType type;
        int button;
        const char *name;
    } events[] = {
            {kCGEventLeftMouseDown, 0, "left mouse down"},       {kCGEventLeftMouseDragged, 0, "left mouse dragged"},
            {kCGEventLeftMouseUp, 0, "left mouse up"},           {kCGEventRightMouseDown, 1, "right mouse down"},
            {kCGEventRightMouseDragged, 1, "right mouse dragged"}, {kCGEventRightMouseUp, 1, "right mouse up"},
            {kCGEventOtherMouseDown, 3, "other mouse down"},     {kCGEventOtherMouseDragged, 3, "other mouse dragged"},
            {kCGEventOtherMouseUp, 3, "other mouse up"},         {kCGEventScrollWheel, 0, "scroll wheel"},
            {kCGEventMouseMoved, 0, "mouse moved"},
    };
    [window setAcceptsMouseMovedEvents: YES];
    for (size_t i = 0; i < sizeof(events) / sizeof(events[0]); i++)
        checkEvent(events[i].type, inWindow(window, 150 + i, 100.5), events[i].button, window,
               [NSString stringWithFormat: @"%@: %s", where, events[i].name]);
    [window setAcceptsMouseMovedEvents: NO];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];

    NSRect screen = [[[NSScreen screens] objectAtIndex: 0] visibleFrame];
    NSPoint base = NSMakePoint(NSMinX(screen) + 100, NSMinY(screen) + 100);
    NSWindow *back = makeWindow(NSMakeRect(base.x, base.y, 300, 200));
    NSWindow *front = makeWindow(NSMakeRect(base.x + 200, base.y + 50, 300, 200));
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(20, 20, 120, 30)];
    [button setTarget: [Target new]];
    [button setAction: @selector(press:)];
    [[back contentView] addSubview: button];
    [back orderFront: nil];
    [front orderFront: nil];
    pump(1);

    clickButton(back, "CGEventPost");
    toPid = YES;
    clickButton(back, "CGEventPostToPid to the own process");
    testEveryType(back, @"CGEventPostToPid");
    // On X11 CGEventPost goes through the X server and comes back as the pointer's own input, so what AppKit does for an
    // event without a window can only be seen with CGEventPostToPid there.
    Class display = NSClassFromString(@"NSDisplay");
    toPid = [NSStringFromClass([[display performSelector: @selector(currentDisplay)] class]) isEqualToString: @"X11Display"];
    // The click may have brought the back window to the front. (Ordering next to a window, not -orderFront:, which cannot
    // raise a window that is on screen already on Wayland.)
    [front orderWindow: NSWindowAbove relativeTo: [back windowNumber]];
    pump(0.5);
    testEveryType(back, [NSString stringWithFormat: @"CGEventPost, scale %g", [back backingScaleFactor]]);

    NSPoint outside = NSMakePoint(base.x + 600, base.y + 10), shared = inWindow(front, 50, 50);
    checkEvent(kCGEventLeftMouseDown, outside, 0, nil, @"outside the windows: a press has no window");
    checkEvent(kCGEventLeftMouseDragged, inWindow(back, 150, 100), 0, nil, @"a drag that began there has none over a window");
    checkEvent(kCGEventLeftMouseUp, inWindow(back, 150, 100), 0, nil, @"nor has its release");
    checkEvent(kCGEventScrollWheel, outside, 0, nil, @"outside the windows: a scroll has no window");
    checkEvent(kCGEventMouseMoved, inWindow(back, 150, 100), 0, nil, @"a move over a window that did not ask for moves has no window");

    checkEvent(kCGEventScrollWheel, shared, 0, front, @"where two windows overlap: the front one");
    [front setIgnoresMouseEvents: YES];
    checkEvent(kCGEventScrollWheel, shared, 0, back, @"the front one ignores mouse events: the one behind it");
    [front setIgnoresMouseEvents: NO];
    [front setAlphaValue: 0];
    checkEvent(kCGEventScrollWheel, shared, 0, back, @"the front one is transparent: the one behind it");
    [front setAlphaValue: 1];
    pump(0.5);
    [back orderWindow: NSWindowAbove relativeTo: [front windowNumber]];
    pump(0.5);
    checkEvent(kCGEventScrollWheel, shared, 0, back, @"the other one was ordered front: that one");
    [back orderOut: nil];
    pump(0.5);
    checkEvent(kCGEventScrollWheel, inWindow(back, 20, 20), 0, nil, @"over a window that was ordered out: no window");
    [back orderFront: nil];
    pump(0.5);
    [front orderWindow: NSWindowAbove relativeTo: [back windowNumber]];
    pump(0.5);

    checkEvent(kCGEventLeftMouseDown, inWindow(back, 150, 100), 0, back, @"a press in the back window");
    checkEvent(kCGEventLeftMouseDragged, shared, 0, back, @"dragged over the front window: still the window of the press");
    checkEvent(kCGEventRightMouseDown, shared, 1, front, @"another button pressed there: the front window");
    checkEvent(kCGEventLeftMouseDragged, outside, 0, back, @"dragged outside the windows: still the window of the press");
    checkEvent(kCGEventRightMouseUp, outside, 1, front, @"the other button released outside: the window it was pressed in");
    checkEvent(kCGEventLeftMouseUp, outside, 0, back, @"released outside the windows: the window of the press");
    checkEvent(kCGEventLeftMouseDown, shared, 0, front, @"the next press: the window under it");
    checkEvent(kCGEventLeftMouseUp, shared, 0, front, @"and its release");

    CGEventRef named = makeEvent(kCGEventLeftMouseDown, shared, 0);
    CGEventSetIntegerValueField(named, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, [back windowNumber]);
    post(named);
    NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskLeftMouseDown
                                        untilDate: [NSDate dateWithTimeIntervalSinceNow: 2]
                                           inMode: NSDefaultRunLoopMode
                                          dequeue: YES];
    expect([event window] == back, @"an event that names a window keeps it");

    CGEventRef unposted = makeEvent(kCGEventLeftMouseDown, shared, 0);
    expect([[NSEvent eventWithCGEvent: unposted] window] == nil, @"an NSEvent made of an event that was not posted has no window");
    CFRelease(unposted);

    if ([[NSScreen screens] count] > 1) {
        NSRect second = [[[NSScreen screens] objectAtIndex: 1] visibleFrame];
        [back setFrame: NSMakeRect(NSMinX(second) + 80, NSMinY(second) + 90, 300, 200) display: YES];
        pump(1);
        testEveryType(back, [NSString stringWithFormat: @"second screen at %g,%g, scale %g", NSMinX(second), NSMinY(second),
                                                        [back backingScaleFactor]]);
        clickButton(back, "second screen");
    } else {
        printf("SKIP second screen: there is one screen\n");
    }

    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    [pool release];
    return failures != 0;
}
