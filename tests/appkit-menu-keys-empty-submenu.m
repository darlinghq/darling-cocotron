// SPDX-License-Identifier: MIT
// Run with a window server and the in-window menu strip (DarlingInWindowMenuBar), like
// appkit-menu-border-selection.m. All input is posted to this test's windows.
// Down, Up and a letter do nothing in an open submenu that shows no items, because it is empty or because
// its only item is hidden, also while the pointer rests on another item of the parent menu. Escape then
// closes the submenu, and a second one ends the tracking.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface NSView (MenuTrackingTest)
- (NSMenuItem *) trackForEvent: (NSEvent *) event;
- (NSUInteger) itemIndexAtPoint: (NSPoint) point rect: (NSRect *) rect;
@end

static NSView *menuView(NSView *view, NSMenu *menu) {
    if ([view menu] == menu)
        return view;
    for (NSView *child in [view subviews]) {
        NSView *found = menuView(child, menu);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSEvent *mouseEvent(NSEventType type, NSWindow *window, NSPoint point) {
    return [NSEvent mouseEventWithType: type location: point modifierFlags: 0
                            timestamp: [NSDate timeIntervalSinceReferenceDate]
                         windowNumber: [window windowNumber] context: nil
                          eventNumber: 0 clickCount: 1 pressure: 0];
}

static NSEvent *keyEvent(NSWindow *window, unichar character, unsigned short keyCode) {
    NSString *string = [NSString stringWithCharacters: &character length: 1];
    return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0
                           timestamp: [NSDate timeIntervalSinceReferenceDate]
                        windowNumber: [window windowNumber] context: nil characters: string
         charactersIgnoringModifiers: string isARepeat: NO keyCode: keyCode];
}

// The menus opened, in order, as "One Two ...".
static NSMutableString *opened;
static int openMenus;

@interface Input : NSObject <NSMenuDelegate> {
@public
    NSWindow *window;
    NSView *barView;
    NSMenu *outer;
    NSUInteger step;
    int openAfterKeys;
}
@end

@implementation Input
- (void) menuWillOpen: (NSMenu *) menu {
    [opened appendFormat: @"%@ ", [menu title]];
    openMenus++;
}
- (void) menuDidClose: (NSMenu *) menu {
    openMenus--;
}
- (void) timeout: (NSTimer *) timer {
    printf("FAIL: menu tracking did not finish (opened: %s)\n", [opened UTF8String]);
    exit(1);
}
- (void) movePointerToSecondItem {
    for (NSWindow *candidate in [NSApp windows]) {
        NSView *view = menuView([candidate contentView], outer);
        NSPoint point = NSMakePoint(NSMidX([view bounds]), 0);
        NSRect rect;
        for (; view != nil && point.y < NSMaxY([view bounds]); point.y++) {
            if ([view itemIndexAtPoint: point rect: &rect] != 1)
                continue;
            point.y += 3;
            [NSApp postEvent: mouseEvent(NSMouseMoved, candidate, [view convertPoint: point toView: nil]) atStart: NO];
            return;
        }
    }
    printf("FAIL: the second item of the open menu was not found\n");
    exit(1);
}
- (void) tick: (NSTimer *) timer {
    switch (step++) {
    case 0: {
        // The release of the press that opened the first menu: the menu stays open.
        NSPoint point = [barView convertPoint: NSMakePoint(15, NSMidY([barView bounds])) toView: nil];
        [NSApp postEvent: mouseEvent(NSLeftMouseUp, window, point) atStart: NO];
        break;
    }
    case 1:
        [self movePointerToSecondItem];
        break;
    case 2:
    case 3:
    case 4:
        // half a second after the pointer moved, the menu opens the submenu of the item then selected
        break;
    case 5:
    case 8:
        [NSApp postEvent: keyEvent(window, NSUpArrowFunctionKey, 126) atStart: NO];
        break;
    case 6:
        [NSApp postEvent: keyEvent(window, NSRightArrowFunctionKey, 124) atStart: NO];
        break;
    case 7:
        [NSApp postEvent: keyEvent(window, NSDownArrowFunctionKey, 125) atStart: NO];
        break;
    case 9:
        [NSApp postEvent: keyEvent(window, 'i', 34) atStart: NO];
        break;
    case 10:
        openAfterKeys = openMenus;
        [NSApp postEvent: keyEvent(window, 033, 53) atStart: NO];
        break;
    default:
        [NSApp postEvent: keyEvent(window, 033, 53) atStart: NO];
        [timer invalidate];
        break;
    }
}
@end

static int checkSubmenu(BOOL hidden) {
    int failures = 0;
    const char *kind = hidden ? "a submenu with a hidden item" : "an empty submenu";
    Input *input = [[Input alloc] init];
    [opened setString: @""];
    openMenus = 0;
    NSMenu *inner = [[NSMenu alloc] initWithTitle: @"Inner"];
    if (hidden)
        [[inner addItemWithTitle: @"Item" action: @selector(description) keyEquivalent: @""] setHidden: YES];
    NSMenu *outer = [[NSMenu alloc] initWithTitle: @"Outer"];
    [[outer addItemWithTitle: @"Parent" action: NULL keyEquivalent: @""] setSubmenu: inner];
    [outer addItemWithTitle: @"Other" action: @selector(description) keyEquivalent: @""];
    input->outer = outer;
    [inner setDelegate: input];
    [outer setDelegate: input];
    NSMenu *bar = [[NSMenu alloc] initWithTitle: @"Menu test"];
    [[bar addItemWithTitle: @"Outer" action: NULL keyEquivalent: @""] setSubmenu: outer];
    [NSApp setMainMenu: bar];
    input->window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 360, 200)
            styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
    [input->window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    input->barView = menuView([[input->window contentView] superview], bar);
    if (input->barView == nil) {
        printf("FAIL: window menu bar is missing\n");
        return 1;
    }

    NSTimer *events = [NSTimer timerWithTimeInterval: 0.2 target: input
            selector: @selector(tick:) userInfo: nil repeats: YES];
    NSTimer *deadline = [NSTimer timerWithTimeInterval: 5 target: input
            selector: @selector(timeout:) userInfo: nil repeats: NO];
    [[NSRunLoop currentRunLoop] addTimer: events forMode: NSEventTrackingRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer: deadline forMode: NSEventTrackingRunLoopMode];
    NSPoint point = [input->barView convertPoint: NSMakePoint(15, NSMidY([input->barView bounds])) toView: nil];
    NSMenuItem *chosen = nil;
    @try {
        chosen = [input->barView trackForEvent: mouseEvent(NSLeftMouseDown, input->window, point)];
    } @catch (NSException *exception) {
        printf("FAIL: a key in %s raised %s\n", kind, [[exception name] UTF8String]);
        return 1;
    }
    [events invalidate];
    [deadline invalidate];

    BOOL order = [opened isEqualToString: @"Outer Inner "] && input->openAfterKeys == 2;
    printf("%s: %s stays open through Down, Up and a letter (opened: %s)\n", order ? "PASS" : "FAIL", kind, [opened UTF8String]);
    failures += !order;
    BOOL ended = chosen == nil && openMenus == 0 && input->step == 12;
    printf("%s: two Escapes then close %s and end the tracking\n", ended ? "PASS" : "FAIL", kind);
    failures += !ended;
    [input->window orderOut: nil];
    return failures;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        opened = [NSMutableString new];
        // an exception leaves the tracking half done, so the second check runs only after a clean first one
        return checkSubmenu(NO) || checkSubmenu(YES) ? 1 : 0;
    }
}
