// Copyright (C) 2026 Darling Developers
//
// NSComboButton: in the split style a click on the menu part opens the menu and a click on the title performs the
// action. The unified style hides the menu control: a click performs the action and press and hold opens the menu
// (https://developer.apple.com/documentation/appkit/nscombobutton/style-swift.enum/unified).
// A menu that is still empty has its delegate asked to fill it (-menuNeedsUpdate:) before the click is decided.
// The menu is cancelled in -menuWillOpen:, so nothing is tracked. Needs a window server. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

@interface Watcher : NSObject <NSMenuDelegate> {
@public
    int opened, actions;
}
@end
@implementation Watcher
- (void) menuWillOpen: (NSMenu *) menu {
    opened++;
    [menu cancelTracking];
}
- (void) primary: (id) sender {
    actions++;
}
@end

@interface Filler : Watcher {
@public
    int asked;
}
@end
@implementation Filler
- (void) menuNeedsUpdate: (NSMenu *) menu {
    asked++;
    [menu removeAllItems];
    [menu addItemWithTitle: @"Item" action: NULL keyEquivalent: @""];
}
@end

static void reset(Watcher *watcher) {
    watcher->opened = watcher->actions = 0;
    if ([watcher isKindOfClass: [Filler class]])
        ((Filler *) watcher)->asked = 0;
}

// Records the age of the press that its menu is handed.
@interface Button : NSComboButton {
@public
    NSTimeInterval pressed, handedOn;
}
@end
@implementation Button
// Sent for a cancelled menu too, with the event that the menu was handed.
- (void) didCloseMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    handedOn = [event timestamp] - pressed;
}
@end

static NSEvent *mouse(NSEventType type, NSPoint point, NSWindow *window) {
    return [NSEvent mouseEventWithType: type
                              location: point
                         modifierFlags: 0
                             timestamp: [[NSProcessInfo processInfo] systemUptime]
                          windowNumber: [window windowNumber]
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 0];
}

// A press at `point`, released at once when `release` is set and held otherwise.
static void press(NSComboButton *button, NSPoint point, BOOL release) {
    if (release)
        [NSApp postEvent: mouse(NSLeftMouseUp, point, [button window]) atStart: NO];
    [button mouseDown: mouse(NSLeftMouseDown, point, [button window])];
    [NSApp discardEventsMatchingMask: NSLeftMouseUpMask beforeEvent: nil];
}

// A press at `point`, moved to `end` and released there, all queued before the button sees the press.
static void drag(NSComboButton *button, NSPoint point, NSPoint end, BOOL dragged) {
    if (dragged)
        [NSApp postEvent: mouse(NSLeftMouseDragged, end, [button window]) atStart: NO];
    [NSApp postEvent: mouse(NSLeftMouseUp, end, [button window]) atStart: NO];
    [button mouseDown: mouse(NSLeftMouseDown, point, [button window])];
    [NSApp discardEventsMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask beforeEvent: nil];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        alarm(60);
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        Watcher *watcher = [[Watcher alloc] init];
        Filler *filler = [[Filler alloc] init];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Actions"];
        Button *button = [Button comboButtonWithTitle: @"Do"
                                                               menu: menu
                                                             target: watcher
                                                             action: @selector(primary:)];
        [button setFrame: NSMakeRect(10, 10, 80, 24)];
        [[window contentView] addSubview: button];
        [window makeKeyAndOrderFront: nil];
        NSPoint arrow = NSMakePoint(80, 22), title = NSMakePoint(30, 22);

        [menu addItemWithTitle: @"Item" action: NULL keyEquivalent: @""];
        [menu setDelegate: watcher];

        press(button, arrow, YES);
        expect(watcher->opened == 1 && watcher->actions == 0, "split style, arrow: the menu opens, no action");
        reset(watcher);
        press(button, title, YES);
        expect(watcher->opened == 0 && watcher->actions == 1, "split style, title: only the action");

        [button setStyle: NSComboButtonStyleUnified];
        reset(watcher);
        press(button, title, YES);
        expect(watcher->opened == 0 && watcher->actions == 1, "unified style, click: only the action");
        reset(watcher);
        press(button, arrow, YES);
        expect(watcher->opened == 0 && watcher->actions == 1, "unified style, click where split has its arrow: too");
        reset(watcher);
        button->pressed = [[NSProcessInfo processInfo] systemUptime];
        press(button, title, NO);
        expect(watcher->opened == 1 && watcher->actions == 0, "unified style, press and hold: the menu opens");
        expect(button->handedOn > 0.4, "the menu is handed an event of the time it opens");

        NSPoint outside = NSMakePoint(200, 150);
        reset(watcher);
        drag(button, title, outside, YES);
        expect(watcher->opened == 0 && watcher->actions == 0, "unified style, dragged off: neither menu nor action");
        reset(watcher);
        drag(button, title, outside, NO);
        expect(watcher->opened == 0 && watcher->actions == 0, "unified style, released outside: neither");

        [button setEnabled: NO];
        reset(watcher);
        press(button, title, YES);
        press(button, arrow, YES);
        expect(watcher->opened == 0 && watcher->actions == 0, "a disabled button does nothing");
        [button setEnabled: YES];

        // An empty menu without a delegate that fills it leaves the click to the button.
        [button setStyle: NSComboButtonStyleSplit];
        [menu removeAllItems];
        reset(watcher);
        press(button, arrow, YES);
        expect(watcher->opened == 0 && watcher->actions == 1, "empty menu, no filling delegate: the action");

        [menu setDelegate: filler];
        [button setTarget: filler];
        press(button, arrow, YES);
        expect(filler->asked == 1 && filler->opened == 1 && filler->actions == 0,
               "split style, arrow: the delegate of the empty menu is asked once and the menu opens");
        [menu removeAllItems];
        reset(filler);
        press(button, title, YES);
        expect(filler->asked == 0 && filler->actions == 1, "split style, title: only the action");

        [button setStyle: NSComboButtonStyleUnified];
        reset(filler);
        press(button, title, YES);
        expect(filler->asked == 0 && filler->actions == 1, "unified style, click: only the action");
        reset(filler);
        press(button, title, NO);
        expect(filler->asked == 1 && filler->opened == 1 && filler->actions == 0,
               "unified style, press and hold: the delegate is asked and the menu opens");

        [menu setDelegate: nil];
        [menu release];
        [watcher release];
        [filler release];
    }
    printf(failures ? "FAILED: %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
