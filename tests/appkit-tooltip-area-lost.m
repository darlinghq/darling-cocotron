/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A tool tip ends when the pointer leaves the area that raised it. A view may replace that area (-setToolTip: again,
// removing the tool tips) while the tool tip waits to show or is shown; the area the pointer left is then not the
// window's any more and no exit is seen, so the tool tip window must be taken away anyway, and a delayed tool tip of
// a lost area must not show at all, and a replacement area under the pointer starts its own delay. A window that is
// ordered out or closed takes its tool tip with it. A press of a mouse button in the window takes the tool tip away
// too, and it stays away until the pointer has left the area.
// Build without ARC. Prints PASS and exits 0 on success.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSWindow (PrivateToolTipTest)
- (BOOL) platformWindowSetCursorEvent: (id) window;
@end

// NSToolTipWindow is private: reached by name.
static NSWindow *sharedTip(void) {
    return [NSClassFromString(@"NSToolTipWindow") performSelector: @selector(sharedToolTipWindow)];
}

static id trackingAreaOf(NSWindow *tip) {
    return [tip performSelector: @selector(_trackingArea)];
}

@interface ProbeWindow : NSWindow {
@public
    NSPoint probeMousePoint;
}
@end

@implementation ProbeWindow
- (BOOL) isKeyWindow {
    return YES;
}
- (NSPoint) mouseLocationOutsideOfEventStream {
    return probeMousePoint;
}
@end

// Long enough for the shortened tool tip delay set in main() to pass.
static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

static const NSPoint inside = {50, 50}, outside = {250, 180};

static ProbeWindow *makeWindow(NSView **viewOut) {
    ProbeWindow *win = [[ProbeWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                      styleMask: NSWindowStyleMaskBorderless
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];

    [win setReleasedWhenClosed: NO];
    [win setAllowsToolTipsWhenApplicationIsInactive: YES];
    [win setContentView: content];
    [content addSubview: view];
    [view setToolTip: @"first"];
    // only a window on the screen shows tool tips
    [win orderFront: nil];
    *viewOut = view;
    return win;
}

// The pointer enters the area: the tool tip is scheduled and the window remembers the area.
static void enter(ProbeWindow *win) {
    NSWindow *tip = sharedTip();

    win->probeMousePoint = inside;
    [win platformWindowSetCursorEvent: nil];
    CHECK(trackingAreaOf(tip) != nil);
}

static void testLostAreaWhileShown(void) {
    NSView *view;
    ProbeWindow *win = makeWindow(&view);
    NSWindow *tip = sharedTip();

    enter(win);
    // the delayed orderFront: has run
    [tip orderFront: nil];
    CHECK([tip isVisible]);

    // the view replaces its area, the pointer leaves: the area it left is not the window's any more
    [view setToolTip: @"second"];
    win->probeMousePoint = outside;
    [win platformWindowSetCursorEvent: nil];
    CHECK(![tip isVisible]);
    CHECK(trackingAreaOf(tip) == nil);

    [win close];
    [win release];
}

static void testLostAreaBeforeDelayedShow(void) {
    NSView *view;
    ProbeWindow *win = makeWindow(&view);
    NSWindow *tip = sharedTip();

    enter(win);
    // the view removes its tool tips before the delay is over
    [view removeAllToolTips];
    spin();
    CHECK(![tip isVisible]);
    CHECK(trackingAreaOf(tip) == nil);

    [win close];
    [win release];
}

// The area is replaced while the pointer is inside: the delayed show of the lost area is dropped, and the replacement
// area gets its own delay with the next move of the pointer.
static void testReplacedAreaUnderPointerIsRearmed(void) {
    NSView *view;
    ProbeWindow *win = makeWindow(&view);
    NSWindow *tip = sharedTip();

    enter(win);
    id first = trackingAreaOf(tip);
    [view setToolTip: @"second"];
    CHECK(![tip isVisible]);
    // the pointer moves on inside the replacement area
    [win platformWindowSetCursorEvent: nil];
    CHECK(![tip isVisible]);
    CHECK(trackingAreaOf(tip) != nil);
    CHECK(trackingAreaOf(tip) != first);
    spin();
    CHECK([tip isVisible]);

    [win close];
    [win release];
}

// The ordinary path still works: the area is kept, the tool tip shows, and the exit takes it away.
static void testKeptAreaShowsAndExits(void) {
    NSView *view;
    ProbeWindow *win = makeWindow(&view);
    NSWindow *tip = sharedTip();

    enter(win);
    [tip orderFront: nil];
    CHECK([tip isVisible]);
    CHECK(trackingAreaOf(tip) != nil);

    // moving inside the area keeps it
    win->probeMousePoint = NSMakePoint(60, 60);
    [win platformWindowSetCursorEvent: nil];
    CHECK([tip isVisible]);

    win->probeMousePoint = outside;
    [win platformWindowSetCursorEvent: nil];
    CHECK(![tip isVisible]);

    [win close];
    [win release];
}

// A window that leaves the screen takes its tool tip with it, shown or still waiting to show: the window gets no
// more pointer events that could end it.
static void testOrderedOutWindowTakesToolTip(void) {
    NSView *view;
    ProbeWindow *win = makeWindow(&view);
    NSWindow *tip = sharedTip();

    // the window closes while the delayed show is still to come
    enter(win);
    [win close];
    spin();
    CHECK(![tip isVisible]);
    CHECK(trackingAreaOf(tip) == nil);
    [win release];

    // the window is ordered out while the tool tip is shown
    win = makeWindow(&view);
    enter(win);
    spin();
    CHECK([tip isVisible]);
    [win orderOut: nil];
    CHECK(![tip isVisible]);
    CHECK(trackingAreaOf(tip) == nil);

    [win close];
    [win release];
}

static void press(ProbeWindow *win, NSEventType down, NSEventType up) {
    for (int i = 0; i < 2; i++)
        [win sendEvent: [NSEvent mouseEventWithType: i == 0 ? down : up
                                           location: inside
                                      modifierFlags: 0
                                          timestamp: [[NSProcessInfo processInfo] systemUptime]
                                       windowNumber: [win windowNumber]
                                            context: nil
                                        eventNumber: 1
                                         clickCount: 1
                                           pressure: i == 0]];
}

static void testPressTakesToolTipAway(void) {
    const NSEventType buttons[][2] = {{NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp},
                                      {NSEventTypeRightMouseDown, NSEventTypeRightMouseUp}};
    NSWindow *tip = sharedTip();

    for (int i = 0; i < 2; i++) {
        NSView *view;
        ProbeWindow *win = makeWindow(&view);

        // shown, or still waiting to show
        for (int shown = 0; shown < 2; shown++) {
            enter(win);
            if (shown) {
                spin();
                CHECK([tip isVisible]);
            }
            press(win, buttons[i][0], buttons[i][1]);
            CHECK(![tip isVisible]);
            spin();
            CHECK(![tip isVisible]);

            // moving inside the area does not bring it back, entering it again does
            win->probeMousePoint = NSMakePoint(60, 60);
            [win platformWindowSetCursorEvent: nil];
            spin();
            CHECK(![tip isVisible]);
            win->probeMousePoint = outside;
            [win platformWindowSetCursorEvent: nil];
            enter(win);
            spin();
            CHECK([tip isVisible]);
            win->probeMousePoint = outside;
            [win platformWindowSetCursorEvent: nil];
        }

        [win close];
        [win release];
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // tool tips show 50 ms after the pointer enters (registration domain only, nothing is written)
        [[NSUserDefaults standardUserDefaults] registerDefaults: @{@"NSInitialToolTipDelay": @50}];
        testLostAreaWhileShown();
        testLostAreaBeforeDelayedShow();
        testReplacedAreaUnderPointerIsRearmed();
        testKeptAreaShowsAndExits();
        testOrderedOutWindowTakesToolTip();
        testPressTakesToolTipAway();
    }
    if (failures) {
        fprintf(stderr, "FAILED %d\n", failures);
        return 1;
    }
    printf("PASS: a tool tip does not stay when its area is lost or a button is pressed\n");
    return 0;
}
