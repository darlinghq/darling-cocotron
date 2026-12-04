// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Regression tests for large/extra-large rounded push button heights (macOS 26.7.3: 28 and 36 points),
// image-only check box and radio button sizes (macOS 10.14.4), the bezelColor property, and the mouse tracking of a
// button cell (state advance on release inside, no action after release outside).
//
// No display needed. No ARC.

#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond);    \
            failures++;                                                        \
        }                                                                      \
    } while (0)

@interface EventSink : NSObject {
  @public
    int _primaryCount;
}
- (void) primaryFired: (id) sender;
@end

@implementation EventSink
- (void) primaryFired: (id) sender { _primaryCount++; }
@end

@interface TestKeyWindow : NSWindow
@end

@implementation TestKeyWindow
- (BOOL) isKeyWindow { return YES; }
- (BOOL) isMainWindow { return YES; }
@end

static void testLargePushButtonMetrics(void) {
    struct {
        NSControlSize size;
        CGFloat height;
    } cases[] = {
        {NSControlSizeRegular, 21},
        {NSControlSizeSmall, 18},
        {NSControlSizeMini, 15},
        {NSControlSizeLarge, 28},
        {NSControlSizeExtraLarge, 36},
    };

    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 60)];
        [b setBezelStyle: NSBezelStyleRounded];
        [b setTitle: @"Action"];
        [[b cell] setControlSize: cases[i].size];
        [b setFont: [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: cases[i].size]]];

        NSSize intrinsic = [b intrinsicContentSize];
        CHECK(intrinsic.height == cases[i].height);

        [b release];
    }
}

static void testToggleImageOnlySizing(void) {
    // Observed on macOS 10.14.4: the cell is 18 x 18 at every control size, the intrinsic size is that minus the
    // alignment insets.
    NSControlSize sizes[3] = {NSControlSizeRegular, NSControlSizeSmall, NSControlSizeMini};
    const CGFloat expectedSwitch[3][2] = {{14, 14}, {13, 12}, {12, 10}};
    const CGFloat expectedRadio[3][2] = {{15, 16}, {15, 14}, {13, 10}};

    for (int isRadio = 0; isRadio < 2; isRadio++) {
        for (int s = 0; s < 3; s++) {
            NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)];
            [b setButtonType: isRadio ? NSButtonTypeRadio : NSButtonTypeSwitch];
            [b setTitle: @""];
            [b setImagePosition: NSImageOnly];
            [[b cell] setControlSize: sizes[s]];

            NSSize cellSize = [[b cell] cellSize];
            NSSize intrinsic = [b intrinsicContentSize];
            const CGFloat *e = isRadio ? expectedRadio[s] : expectedSwitch[s];
            CHECK(cellSize.width == 18 && cellSize.height == 18);
            CHECK(intrinsic.width == e[0] && intrinsic.height == e[1]);
            [b release];
        }
    }
}

static NSEvent *mouseEvent(NSEventType type, NSPoint pt, NSInteger winNum) {
    return [NSEvent mouseEventWithType: type
                              location: pt
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: winNum
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 1.0];
}

static void testMouseTrackingAndNextState(void) {
    CHECK([NSButtonCell prefersTrackingUntilMouseUp]);

    NSWindow *win = [[TestKeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 120)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
    NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(10, 10, 80, 24)];
    [b setButtonType: NSButtonTypeSwitch];
    [b setAllowsMixedState: YES];
    [b setState: NSControlStateValueOff];
    [[win contentView] addSubview: b];

    // bezelColor is stored and copied.
    CHECK([b bezelColor] == nil);
    [b setBezelColor: [NSColor redColor]];
    CHECK([[b bezelColor] isEqual: [NSColor redColor]]);
    [b setBezelColor: nil];
    CHECK([b bezelColor] == nil);

    EventSink *sink = [[EventSink alloc] init];
    [b setTarget: sink];
    [b setAction: @selector(primaryFired:)];

    // Drag outside and release outside: does not advance state or fire actions.
    NSInteger wn = [win windowNumber];
    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseDragged, NSMakePoint(150, 80), wn) atStart: NO];
    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseUp, NSMakePoint(150, 80), wn) atStart: NO];
    [b mouseDown: mouseEvent(NSEventTypeLeftMouseDown, NSMakePoint(30, 20), wn)];
    CHECK([b state] == NSControlStateValueOff);
    CHECK(sink->_primaryCount == 0);

    // Click inside: uses setNextState (Off -> Mixed) and fires primary + control events.
    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseUp, NSMakePoint(30, 20), wn) atStart: NO];
    [b mouseDown: mouseEvent(NSEventTypeLeftMouseDown, NSMakePoint(30, 20), wn)];
    CHECK([b state] == NSControlStateValueMixed);
    CHECK(sink->_primaryCount == 1);

    // Direct cell trackMouse: unhighlights on completion (non-NSControl caller safety).
    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseUp, NSMakePoint(30, 20), wn) atStart: NO];
    BOOL tracked = [[b cell] trackMouse: mouseEvent(NSEventTypeLeftMouseDown, NSMakePoint(30, 20), wn)
                                 inRect: [b bounds]
                                 ofView: b
                           untilMouseUp: YES];
    CHECK(tracked && ![[b cell] isHighlighted]);

    [b removeFromSuperview];
    [sink release];
    [b release];
    [win release];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testLargePushButtonMetrics();
        testToggleImageOnlySizing();
        testMouseTrackingAndNextState();
    }
    if (failures != 0)
        return 1;
    puts("PASS: appkit-button-metrics-events");
    return 0;
}
