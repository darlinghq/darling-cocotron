/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A left press with Control on a view that returns a menu from -menuForEvent: shows that menu and
// sends no -mouseDown:; without a menu, and without Control, the view gets -mouseDown:. Observed on
// macOS 26.7.3 (x86_64). Needs a window server (for example DARLING_APPKIT_BACKEND=x11 on Xvfb).
// Build: clang -fobjc-arc -framework AppKit appkit-control-click-context-menu.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int downs, opened;

// The accessors are written out: the i386 runtime has no synthesized properties.
@interface ClickView : NSView <NSMenuDelegate> {
    BOOL _hasMenu;
}
- (BOOL) hasMenu;
- (void) setHasMenu: (BOOL) flag;
@end
@implementation ClickView
- (BOOL) hasMenu {
    return _hasMenu;
}
- (void) setHasMenu: (BOOL) flag {
    _hasMenu = flag;
}
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}
- (void) mouseDown: (NSEvent *) event {
    downs++;
}
- (NSMenu *) menuForEvent: (NSEvent *) event {
    if (!self.hasMenu)
        return nil;
    NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Context"];
    [menu addItemWithTitle: @"Item" action: NULL keyEquivalent: @""];
    menu.delegate = self;
    return menu;
}
// AppKit tells the view, the delegate or both that the menu opens; the tracking is ended from either.
- (void) dismiss: (NSMenu *) menu {
    opened = 1;
    NSTimer *cancel = [NSTimer timerWithTimeInterval: 0.3 repeats: NO block: ^(NSTimer *timer) {
        [menu cancelTracking];
    }];
    [[NSRunLoop currentRunLoop] addTimer: cancel forMode: NSRunLoopCommonModes];
    [[NSRunLoop currentRunLoop] addTimer: cancel forMode: NSEventTrackingRunLoopMode];
}
- (void) willOpenMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    [self dismiss: menu];
}
- (void) menuWillOpen: (NSMenu *) menu {
    [self dismiss: menu];
}
@end

int main(void) {
    int failures = 0;
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        ClickView *view = [[ClickView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
        window.contentView = view;
        [window makeKeyAndOrderFront: nil];
        [[NSRunLoop mainRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];

        struct {
            const char *name;
            BOOL hasMenu;
            NSEventModifierFlags flags;
            int downs, opened;
        } cases[] = {
            {"Control, menu", YES, NSEventModifierFlagControl, 0, 1},
            {"Control, no menu", NO, NSEventModifierFlagControl, 1, 0},
            {"Control and Command, menu", YES, NSEventModifierFlagControl | NSEventModifierFlagCommand, 0, 1},
            {"no modifier, menu", YES, 0, 1, 0},
        };
        for (int i = 0; i < 4; i++) {
            view.hasMenu = cases[i].hasMenu;
            downs = opened = 0;
            [window sendEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                                                  location: NSMakePoint(50, 50)
                                             modifierFlags: cases[i].flags
                                                 timestamp: [[NSProcessInfo processInfo] systemUptime]
                                              windowNumber: window.windowNumber
                                                   context: nil
                                               eventNumber: 0
                                                clickCount: 1
                                                  pressure: 1]];
            if (downs != cases[i].downs || opened != cases[i].opened) {
                fprintf(stderr, "FAIL: %s: mouseDown %d, menu %d\n", cases[i].name, downs, opened);
                failures++;
            }
        }
    }
    printf("control-click context menu: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
