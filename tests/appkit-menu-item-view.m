/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A menu item's view is shown in place of the item's title, gets the mouse, and its text the keys, while the menu is tracked,
// and leaves the menu window when the menu closes (NSMenuItem.view and "Views in Menu Items" in Apple's
// documentation). The events are made by the test. Needs a window server: run it under a private X server of at
// least 800x600, with DARLING_APPKIT_BACKEND=x11 and DISPLAY naming that server. The test starts none.
//
// Build: clang -fobjc-arc -framework AppKit appkit-menu-item-view.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface ProbeView : NSView {
    int _downs, _drags, _ups, _moves;
    void (^_onDown)(ProbeView *);
    void (^_onUp)(ProbeView *);
}
@property int downs, drags, ups, moves;
@property(copy) void (^onDown)(ProbeView *);
@property(copy) void (^onUp)(ProbeView *);
@end

@implementation ProbeView
@synthesize downs = _downs, drags = _drags, ups = _ups, moves = _moves, onDown = _onDown, onUp = _onUp;
- (void) viewDidMoveToWindow { self.moves++; }
- (void) mouseDown: (NSEvent *) event { self.downs++; if (self.onDown) self.onDown(self); }
- (void) mouseDragged: (NSEvent *) event { self.drags++; }
- (void) mouseUp: (NSEvent *) event { self.ups++; if (self.onUp) self.onUp(self); }
@end

// Stands for a view of an application that cannot be archived and unarchived.
@interface Untouchable : NSView
@end

@implementation Untouchable
- (void) encodeWithCoder: (NSCoder *) coder {
    fprintf(stderr, "FAIL: a view of the application was archived\n");
    abort();
}
@end

static void post(NSView *view, NSEventType type, CGFloat across) {
    NSPoint point = [view convertPoint: NSMakePoint(NSWidth(view.bounds) * across, NSMidY(view.bounds)) toView: nil];
    [NSApp postEvent: [NSEvent mouseEventWithType: type location: point modifierFlags: 0
                                        timestamp: NSProcessInfo.processInfo.systemUptime
                                     windowNumber: view.window.windowNumber context: nil eventNumber: 0
                                       clickCount: 1 pressure: 1]
             atStart: NO];
}

static void key(NSWindow *window, unichar character) {
    NSString *c = [NSString stringWithCharacters: &character length: 1];
    [NSApp postEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0
                                      timestamp: NSProcessInfo.processInfo.systemUptime
                                   windowNumber: window.windowNumber context: nil characters: c
                    charactersIgnoringModifiers: c isARepeat: NO keyCode: 0]
             atStart: NO];
}

// Shows the menu and runs one step at a time while it is tracked; the menu is cancelled after the last one.
static BOOL track(NSMenu *menu, NSArray<dispatch_block_t> *steps) {
    __block NSUInteger next = 0;
    NSTimer *timer = [NSTimer timerWithTimeInterval: 0.3 repeats: YES block: ^(NSTimer *t) {
        if (next < steps.count)
            steps[next++]();
        else
            [menu cancelTracking];
    }];
    [NSRunLoop.currentRunLoop addTimer: timer forMode: NSRunLoopCommonModes];
    [NSRunLoop.currentRunLoop addTimer: timer forMode: NSEventTrackingRunLoopMode];
    NSPoint corner = NSMakePoint(40, NSMaxY(NSScreen.mainScreen.visibleFrame) - 20);
    BOOL chosen = [menu popUpMenuPositioningItem: nil atLocation: corner inView: nil];
    [timer invalidate];
    return chosen;
}

static NSMenuItem *viewItem(NSMenu *menu, NSView *view) {
    NSMenuItem *item = [menu addItemWithTitle: @"" action: NULL keyEquivalent: @""];
    item.view = view;
    return item;
}

int main(void) {
    alarm(60);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Views"];
        menu.autoenablesItems = NO;
        [menu addItemWithTitle: @"Plain" action: NULL keyEquivalent: @""];
        ProbeView *probe = [[ProbeView alloc] initWithFrame: NSMakeRect(0, 0, 150, 50)];
        probe.autoresizingMask = NSViewWidthSizable;
        NSView *inner = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        [probe addSubview: inner];
        NSMenuItem *item = viewItem(menu, probe);
        NSSlider *slider = [[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        slider.maxValue = 100;
        viewItem(menu, slider);
        ProbeView *leaving = [[ProbeView alloc] initWithFrame: NSMakeRect(0, 0, 100, 30)];
        NSMenuItem *leavingItem = viewItem(menu, leaving);
        NSTextView *text = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];
        viewItem(menu, text);
        CHECK(inner.enclosingMenuItem == item);

        BOOL chosen = track(menu, @[
            ^{
                CHECK(probe.window != nil && probe.window == slider.window);
                CHECK(NSHeight(probe.frame) == 50 && NSWidth(probe.frame) == 200 && NSWidth(slider.frame) == 200);
                CHECK(NSWidth(probe.window.frame) >= 200 && NSHeight(probe.window.frame) >= 104);
                post(probe, NSEventTypeMouseMoved, 0.5);
            },
            ^{ CHECK(item.highlighted); post(probe, NSEventTypeLeftMouseDown, 0.5);
               post(probe, NSEventTypeLeftMouseDragged, 0.7); post(probe, NSEventTypeLeftMouseUp, 0.7); },
            ^{ CHECK(probe.downs == 1 && probe.drags == 1 && probe.ups == 1 && probe.window.visible);
               post(slider, NSEventTypeLeftMouseDown, 0.5); post(slider, NSEventTypeLeftMouseDragged, 0.9);
               post(slider, NSEventTypeLeftMouseUp, 0.9); },
            ^{ CHECK(slider.doubleValue > 60 && slider.window.visible);
               [text.window makeFirstResponder: text]; key(text.window, 'x'); },
            // Text in a view takes the keys, until the mouse highlights another item.
            ^{ CHECK([text.string isEqualToString: @"x"]); post(probe, NSEventTypeMouseMoved, 0.4); },
            ^{ CHECK(text.window.firstResponder != text);
               leaving.onDown = ^(ProbeView *view) { [view.enclosingMenuItem.menu removeItem: leavingItem]; };
               post(leaving, NSEventTypeLeftMouseDown, 0.5); },
            ^{ CHECK(leaving.downs == 1 && leaving.window == nil && probe.window.visible);
               probe.onUp = ^(ProbeView *view) { [view.enclosingMenuItem.menu cancelTracking]; };
               post(probe, NSEventTypeLeftMouseDown, 0.5); post(probe, NSEventTypeLeftMouseUp, 0.5); },
            ^{ CHECK(!"cancelTracking from the view left the menu open"); },
        ]);
        CHECK(!chosen);
        CHECK(probe.window == nil && probe.superview == nil && slider.superview == nil);
        CHECK(!item.highlighted && probe.moves == 2 && NSWidth(probe.frame) == 150);

        // A copy has no view, and the original keeps its own.
        Untouchable *untouchable = [[Untouchable alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)];
        NSMenuItem *kept = viewItem([[NSMenu alloc] initWithTitle: @"Copied"], untouchable);
        NSMenuItem *copy = [kept copy];
        CHECK(copy.view == nil && kept.view == untouchable && untouchable.enclosingMenuItem == kept);

        // Shown a second time, and in a submenu, from where cancelTracking ends the whole tracking.
        probe.onUp = nil;
        track(menu, @[ ^{ CHECK(probe.window.visible && probe.moves == 3); } ]);
        NSMenu *outer = [[NSMenu alloc] initWithTitle: @"Outer"];
        outer.autoenablesItems = NO;
        [outer addItemWithTitle: @"More" action: NULL keyEquivalent: @""].submenu = menu;
        track(outer, @[
            ^{ key(NSApp.windows.lastObject, NSDownArrowFunctionKey);
               key(NSApp.windows.lastObject, NSRightArrowFunctionKey); },
            ^{ CHECK(probe.window.visible);
               probe.onUp = ^(ProbeView *view) { [view.enclosingMenuItem.menu cancelTracking]; };
               post(probe, NSEventTypeLeftMouseDown, 0.5); post(probe, NSEventTypeLeftMouseUp, 0.5); },
            ^{ CHECK(!"cancelTracking of a submenu left the menu open"); },
        ]);
        CHECK(probe.window == nil);

        // A menu without views opens and closes as before.
        NSMenu *plain = [[NSMenu alloc] initWithTitle: @"Plain"];
        [plain addItemWithTitle: @"Only" action: NULL keyEquivalent: @""];
        CHECK(!track(plain, @[]));
    }
    printf("menu item view: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
