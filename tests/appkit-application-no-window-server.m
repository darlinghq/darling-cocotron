/*
 * Copyright (C) 2027 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// Without any display (no X11 server, no Wayland compositor) a program that creates an NSApplication keeps
// running: there are no screens, a shown window has number 0 and the run loop sleeps. Observed on macOS with
// the window server lookups denied by a sandbox (a denied connection, not a Mac without a window server): a
// program that shows a window keeps running, its window number is 0 and so is CGMainDisplayID().
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>

extern uint32_t CGSMainConnectionID(void);

static int failures;
static void expect(BOOL condition, const char *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static double processorSeconds(void) {
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec +
           (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

// The 32-bit runtime needs the instance variables of properties spelled out
@interface Stopper : NSObject {
    BOOL _fired;
}
@property BOOL fired;
@end

@implementation Stopper
@synthesize fired = _fired;
- (void) stop: (NSTimer *) timer {
    self.fired = YES;
    [NSApp stop: nil];
    // -stop: takes effect after an event
    [NSApp postEvent: [NSEvent otherEventWithType: NSEventTypeApplicationDefined
                                         location: NSZeroPoint
                                    modifierFlags: 0
                                        timestamp: 0
                                     windowNumber: 0
                                          context: nil
                                          subtype: 0
                                            data1: 0
                                            data2: 0]
             atStart: NO];
}
@end

@interface ContextView : NSView {
    int _opened, _closed;
}
@property int opened, closed;
@end

@implementation ContextView
@synthesize opened = _opened, closed = _closed;
- (void) willOpenMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    self.opened++;
}
- (void) didCloseMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    self.closed++;
}
@end

int main(void) {
    // Before anything looks for a window system
    unsetenv("DISPLAY");
    unsetenv("WAYLAND_DISPLAY");
    unsetenv("WAYLAND_SOCKET");
    unsetenv("DARLING_APPKIT_BACKEND");
    unsetenv("DARLING_POCKET_DISPLAY");
    // On macOS, and wherever a display is still reachable, there is nothing to test
    if (CGMainDisplayID() != 0) {
        printf("SKIP: a window server is reachable, this test needs none\n");
        return 77;
    }

    @autoreleasepool {
        @try {
            NSApplication *app = [NSApplication sharedApplication];
            expect(app != nil && app == NSApp, "+sharedApplication returns NSApp");
            expect(CGSMainConnectionID() == 0, "the process has no window system connection");
            expect(CGMainDisplayID() == 0, "there is no main display");
            expect([NSScreen screens] != nil && [NSScreen screens].count == 0, "+[NSScreen screens] is empty");
            expect([NSScreen mainScreen] == nil, "+[NSScreen mainScreen] is nil");

            NSRect frame = NSMakeRect(10, 20, 300, 200);
            NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                           styleMask: NSWindowStyleMaskTitled
                                                             backing: NSBackingStoreBuffered
                                                               defer: YES];
            expect(NSEqualRects(window.frame, frame), "a window gets the frame it asks for");
            NSTextView *text = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
            window.contentView = text;
            [window makeKeyAndOrderFront: nil];
            expect([window makeFirstResponder: text], "a text view of the window becomes first responder");
            [window display];
            expect(window.isVisible, "the window counts as shown");
            expect(window.windowNumber == 0, "the shown window has number 0");

            NSMenu *menu = [[NSMenu alloc] initWithTitle: @"menu"];
            [menu addItemWithTitle: @"One" action: NULL keyEquivalent: @""];
            __block int ended = 0;
            [[NSNotificationCenter defaultCenter] addObserverForName: NSMenuDidEndTrackingNotification
                                                              object: menu
                                                               queue: nil
                                                          usingBlock: ^(NSNotification *note) { ended++; }];
            BOOL chosen = [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(10, 10) inView: text];
            expect(!chosen && ended == 1, "menu tracking ends at once with nothing chosen");

            // A pop-up button's own list tracks in a second loop
            NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 25)
                                                               pullsDown: NO];
            button.menu = menu;
            [menu addItemWithTitle: @"Two" action: NULL keyEquivalent: @""];
            [button selectItemAtIndex: 1];
            [text addSubview: button];
            [button performClick: nil];
            expect(button.indexOfSelectedItem == 1 && ended == 2, "a pop-up button's list ends at once too");

            ContextView *context = [[ContextView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
            [text addSubview: context];
            NSEvent *press = [NSEvent mouseEventWithType: NSEventTypeRightMouseDown
                                                location: NSMakePoint(10, 10)
                                           modifierFlags: 0
                                               timestamp: 0
                                            windowNumber: window.windowNumber
                                                 context: nil
                                             eventNumber: 0
                                              clickCount: 1
                                                pressure: 1];
            [NSMenu popUpContextMenu: menu withEvent: press forView: context];
            expect(ended == 3, "a context menu ends at once too");
            expect(context.opened == 1 && context.closed == 1, "its view hears that the menu opens and that it closed");

            Stopper *stopper = [Stopper new];
            [NSTimer scheduledTimerWithTimeInterval: 2.0
                                             target: stopper
                                           selector: @selector(stop:)
                                           userInfo: nil
                                            repeats: NO];
            double before = processorSeconds();
            [app run];
            double used = processorSeconds() - before;
            printf("the run took %.2f s of processor time\n", used);
            expect(stopper.fired, "-run fires a timer and stops");
            expect(used < 1.0, "-run sleeps while it waits");
            expect(NSEqualRects(window.frame, frame), "the window stays where it was");
        } @catch (NSException *e) {
            printf("raised %s: %s\n", e.name.UTF8String, e.reason.UTF8String);
            expect(NO, "no exception");
        }
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
