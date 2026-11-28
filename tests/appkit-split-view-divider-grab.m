// Copyright (C) 2026 Lubos Dolezel
//
// Where a mouse press grabs a split view divider: a thin divider is grabbed within two points on both sides of it,
// thick and pane splitter dividers on the divider only, and the delegate can change the zone.
// The expected zones were observed on macOS 10.14.4 and 26.7.3 (black-box probe of presses at offsets from a divider).
// The test named quirk pins the QUIRK in -[NSSplitView _effectiveRectOfDividerAtIndex:].
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdarg.h>

static int failures;

static void fail(const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    fprintf(stderr, "FAIL ");
    vfprintf(stderr, format, ap);
    fprintf(stderr, "\n");
    va_end(ap);
    failures++;
}

static NSWindow *window;
static int eventNumber = 1;

static NSEvent *mouse(NSEventType type, NSPoint location, NSTimeInterval time) {
    return [NSEvent mouseEventWithType: type
                              location: location
                         modifierFlags: 0
                             timestamp: time
                          windowNumber: [window windowNumber]
                               context: nil
                           eventNumber: eventNumber++
                            clickCount: 1
                              pressure: 1];
}

// Presses at a point of the split view, drags 30 points along the split axis and releases
static void drag(NSSplitView *split, NSPoint from, BOOL vertical) {
    NSPoint to = vertical ? NSMakePoint(from.x + 30, from.y) : NSMakePoint(from.x, from.y + 30);
    NSPoint a = [split convertPoint: from toView: nil];
    NSPoint b = [split convertPoint: to toView: nil];
    NSTimeInterval time = [NSDate timeIntervalSinceReferenceDate];
    NSEvent *down = mouse(NSLeftMouseDown, a, time);

    for (int i = 1; i <= 6; i++)
        [NSApp postEvent: mouse(NSLeftMouseDragged, NSMakePoint(a.x + (b.x - a.x) * i / 6, a.y + (b.y - a.y) * i / 6),
                                time + 0.01 * i)
                 atStart: NO];
    [NSApp postEvent: mouse(NSLeftMouseUp, b, time + 0.2) atStart: NO];
    [NSApp sendEvent: down];
    // the events a press that grabbed nothing left behind would end the next drag at once
    while ([NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate distantPast] inMode: NSDefaultRunLoopMode dequeue: YES] != nil)
        ;
}

static CGFloat firstLength(NSSplitView *split) {
    NSRect frame = [[[split subviews] objectAtIndex: 0] frame];

    return [split isVertical] ? NSWidth(frame) : NSHeight(frame);
}

@interface Zone : NSObject {
    NSRect extra;
    BOOL useExtra;
    BOOL disabled;
}
@property NSRect extra;
@property BOOL useExtra;
@property BOOL disabled;
@end
@implementation Zone
@synthesize extra, useExtra, disabled;
- (NSRect) splitView: (NSSplitView *) split
           effectiveRect: (NSRect) proposed
            forDrawnRect: (NSRect) drawn
        ofDividerAtIndex: (NSInteger) index {
    return disabled ? NSZeroRect : drawn;       // only the divider as drawn, or none
}
- (NSRect) splitView: (NSSplitView *) split additionalEffectiveRectOfDividerAtIndex: (NSInteger) index {
    return useExtra ? extra : NSZeroRect;
}
@end

static NSSplitView *makeSplit(BOOL vertical, NSSplitViewDividerStyle style) {
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)] autorelease];

    [split setVertical: vertical];
    [split setDividerStyle: style];
    for (int i = 0; i < 2; i++)
        [split addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease]];
    [window setContentView: split];
    [split adjustSubviews];
    [split setPosition: 200 ofDividerAtIndex: 0];
    return split;
}

// Whether a press `offset` points from the divider's start along the split axis moves the divider
static BOOL grabs(NSSplitView *split, BOOL vertical, CGFloat offset) {
    [split setPosition: 200 ofDividerAtIndex: 0];
    CGFloat before = firstLength(split);
    CGFloat start = before + offset + 0.5;
    drag(split, vertical ? NSMakePoint(start, 200) : NSMakePoint(300, start), vertical);
    return firstLength(split) != before;
}

static void test_quirk_thin_divider_grab_zone(void) {
    for (int vertical = 0; vertical < 2; vertical++) {
        NSSplitView *split = makeSplit(vertical, NSSplitViewDividerStyleThin);

        // the divider is the point at offset 0 (it is 1 point thick)
        for (int offset = -2; offset <= 2; offset++)
            if (!grabs(split, vertical, offset))
                    fail("thin %s divider: a press at offset %d does not drag it", vertical ? "vertical" : "stacked", offset);
        if (grabs(split, vertical, -5))
            fail("thin %s divider: a press at offset -5 drags it", vertical ? "vertical" : "stacked");
        if (grabs(split, vertical, 6))
            fail("thin %s divider: a press at offset 6 drags it", vertical ? "vertical" : "stacked");
    }
}

static void test_thick_divider_grab_zone(void) {
    for (int vertical = 0; vertical < 2; vertical++) {
        NSSplitView *split = makeSplit(vertical, NSSplitViewDividerStyleThick);

        if (!grabs(split, vertical, 0) || !grabs(split, vertical, 8))
            fail("thick %s divider: a press on the divider does not drag it", vertical ? "vertical" : "stacked");
        if (grabs(split, vertical, -2))
            fail("thick %s divider: a press 2 points before it drags it", vertical ? "vertical" : "stacked");
        if (grabs(split, vertical, 11))
            fail("thick %s divider: a press 2 points after it drags it", vertical ? "vertical" : "stacked");
    }
}

static void test_delegate_zone(void) {
    NSSplitView *split = makeSplit(YES, NSSplitViewDividerStyleThin);
    Zone *zone = [[[Zone alloc] init] autorelease];

    [split setDelegate: (id) zone];
    if (grabs(split, YES, -2))
        fail("the delegate's effective rect (the drawn one) still lets a press 2 points before the divider drag it");
    if (!grabs(split, YES, 0))
        fail("the delegate's effective rect: a press on the divider does not drag it");
    zone.useExtra = YES;
    zone.extra = NSMakeRect(180, 100, 10, 50);
    [split setPosition: 200 ofDividerAtIndex: 0];
    CGFloat before = firstLength(split);
    drag(split, NSMakePoint(185, 120), YES);
    if (firstLength(split) == before)
        fail("a press in the delegate's additional effective rect does not drag the divider");
    // An empty effective rectangle makes the divider undraggable (the documented way to fix a divider)
    zone.useExtra = NO;
    zone.disabled = YES;
    if (grabs(split, YES, 0))
        fail("a divider whose effective rect the delegate made empty can still be dragged");
    [split setDelegate: nil];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        [window makeKeyAndOrderFront: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
        test_quirk_thin_divider_grab_zone();
        test_thick_divider_grab_zone();
        test_delegate_zone();
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
