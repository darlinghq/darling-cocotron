// SPDX-License-Identifier: MIT
// Run with a window server and the in-window menu strip (DarlingInWindowMenuBar), like
// appkit-menu-bar-arrow-keys.m. All input is posted to this test's windows.
// A window too narrow for all titles of its menu bar shows an arrow at the end of the bar. The menu
// that opens from the arrow lists just the menus whose titles do not fit; with the mouse and with the
// keyboard, each row opens the menu it names. Left and Right go round the titles that fit and the arrow.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

@interface NSView (MenuTrackingTest)
- (NSMenuItem *) trackForEvent: (NSEvent *) event;
- (NSUInteger) overflowIndex;
- (NSUInteger) itemIndexAtPoint: (NSPoint) point;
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

@interface Input : NSObject <NSMenuDelegate> {
@public
    NSWindow *window;
    NSView *barView;
    NSMenu *bar;
    NSMutableArray *opened;
    NSUInteger hidden, step;
    CGFloat listHeight;
    BOOL usesKeyboard;
    CGFloat start;   // where in the bar to click, 0 for the arrow at its end
    NSArray *arrows; // the Left and Right keys to press, one per tick
}
@end

@implementation Input
- (void) menuWillOpen: (NSMenu *) menu {
    [opened addObject: [menu title]];
}
- (void) timeout: (NSTimer *) timer {
    printf("FAIL: menu tracking did not finish\n");
    exit(1);
}
- (NSPoint) clickPoint {
    return [barView convertPoint: NSMakePoint(start > 0 ? start : NSMaxX([barView bounds]) - 4, NSMidY([barView bounds])) toView: nil];
}
// The view that lists the menus which do not fit: it shows the bar's menu in another window.
- (NSView *) list {
    for (NSWindow *other in [NSApp windows]) {
        NSView *view = other != window && [other isVisible] ? menuView([other contentView], bar) : nil;
        if (view != nil)
            return view;
    }
    return nil;
}
- (void) tick: (NSTimer *) timer {
    NSUInteger row = step - 1;

    if (step++ == 0) {
        [NSApp postEvent: mouseEvent(NSLeftMouseUp, window, [self clickPoint]) atStart: NO];
        return;
    }
    if (arrows != nil) {
        BOOL right = row < [arrows count] && [[arrows objectAtIndex: row] boolValue];
        if (row >= [arrows count])
            [NSApp postEvent: keyEvent(window, 033, 53) atStart: NO];
        else
            [NSApp postEvent: keyEvent(window, right ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey, right ? 124 : 123) atStart: NO];
        return;
    }
    if (row == 0)
        listHeight = NSHeight([[self list] bounds]);
    if (row >= hidden || [self list] == nil) {
        // One Escape closes the innermost menu or all of them; what is left of the ticks ends the rest.
        [NSApp postEvent: keyEvent(window, 033, 53) atStart: NO];
        return;
    }
    if (usesKeyboard) {
        // Down to the row; Right opens its menu, Left closes it again.
        [NSApp postEvent: keyEvent(window, NSDownArrowFunctionKey, 125) atStart: NO];
        [NSApp postEvent: keyEvent(window, NSRightArrowFunctionKey, 124) atStart: NO];
        [NSApp postEvent: keyEvent(window, NSLeftArrowFunctionKey, 123) atStart: NO];
        return;
    }
    // The rows are as high as each other, between a margin of 4 points at the top and at the bottom.
    NSView *list = [self list];
    CGFloat height = (NSHeight([list bounds]) - 8) / hidden;
    NSPoint point = [list convertPoint: NSMakePoint(20, 4 + (row + 0.5) * height) toView: nil];
    point = [window convertScreenToBase: [[list window] convertBaseToScreen: point]];
    [NSApp postEvent: mouseEvent(NSMouseMoved, window, point) atStart: NO];
}
- (void) track {
    step = 0;
    opened = [NSMutableArray new];
    NSTimer *events = [NSTimer timerWithTimeInterval: 0.8 target: self
            selector: @selector(tick:) userInfo: nil repeats: YES];
    NSTimer *deadline = [NSTimer timerWithTimeInterval: 20 target: self
            selector: @selector(timeout:) userInfo: nil repeats: NO];
    [[NSRunLoop currentRunLoop] addTimer: events forMode: NSEventTrackingRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer: deadline forMode: NSEventTrackingRunLoopMode];
    [barView trackForEvent: mouseEvent(NSLeftMouseDown, window, [self clickPoint])];
    [events invalidate];
    [deadline invalidate];
}
@end

static int report(BOOL passed, const char *what, NSArray *opened) {
    printf("%s: %s (opened: %s)\n", passed ? "PASS" : "FAIL", what,
           [[opened componentsJoinedByString: @" "] UTF8String]);
    return passed ? 0 : 1;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        Input *input = [[Input alloc] init];
        NSArray *titles = @[ @"One", @"Two", @"Three", @"Four", @"Five", @"Six", @"Seven", @"Eight", @"Nine" ];
        input->bar = [[NSMenu alloc] initWithTitle: @"Menu test"];
        for (NSString *title in titles) {
            NSMenu *menu = [[NSMenu alloc] initWithTitle: title];
            [menu setDelegate: input];
            [menu addItemWithTitle: @"Item" action: @selector(description) keyEquivalent: @""];
            [[input->bar addItemWithTitle: title action: NULL keyEquivalent: @""] setSubmenu: menu];
        }
        [NSApp setMainMenu: input->bar];
        input->window = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 300, 300, 100)
                styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
        [input->window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        input->barView = menuView([[input->window contentView] superview], input->bar);
        if (input->barView == nil) {
            printf("FAIL: window menu bar is missing\n");
            return 1;
        }
        NSUInteger first = [input->barView overflowIndex];
        if (first == NSNotFound || first == 0 || first > [titles count] - 2) {
            printf("FAIL: the test needs a bar with room for some of the titles\n");
            return 1;
        }
        input->hidden = [titles count] - first;
        NSArray *expected = [titles subarrayWithRange: NSMakeRange(first, input->hidden)];

        // A menu with the same titles tells how high the list has to be, to less than half a row.
        NSMenu *same = [[NSMenu alloc] initWithTitle: @"Same"];
        for (NSString *title in expected)
            [same addItemWithTitle: title action: NULL keyEquivalent: @""];

        int failures = 0;
        [input track];
        failures += report([input->opened isEqual: expected], "the mouse opens the menu of each row", input->opened);
        BOOL height = fabs(input->listHeight - [same size].height) < 8;
        printf("%s: the list has a row for each title that does not fit (%lu; height %g, expected %g)\n",
               height ? "PASS" : "FAIL", (unsigned long) input->hidden, input->listHeight, [same size].height);
        failures += !height;
        input->usesKeyboard = YES;
        [input track];
        failures += report([input->opened isEqual: expected], "the keyboard opens the menu of each row", input->opened);

        // Opened with the arrow's list, whose menu is the bar's
        [input->bar setDelegate: input];
        input->arrows = @[ @YES, @NO, @NO, @YES, @YES ];
        NSString *list = [input->bar title], *lastThatFits = [titles objectAtIndex: first - 1];
        [input track];
        failures += report([input->opened isEqual: @[ list, @"One", list, lastThatFits, list, @"One" ]],
                           "Right, Left, Left, Right, Right go round the titles that fit and the arrow", input->opened);

        // The first title that does not fit is cut off by the arrow, but can be clicked
        for (CGFloat x = NSMaxX([input->barView bounds]) - 1; x > 0 && input->start == 0; x--)
            if ([input->barView itemIndexAtPoint: NSMakePoint(x, NSMidY([input->barView bounds]))] == first)
                input->start = x;
        if (input->start == 0)
            printf("SKIP: no part of a title that does not fit is shown\n");
        else {
            input->arrows = @[ @YES, @YES ];
            [input track];
            failures += report([input->opened isEqual: @[ [titles objectAtIndex: first], list, @"One" ]],
                               "Right from the title that is cut off goes to the arrow", input->opened);
        }
        return failures ? 1 : 0;
    }
}
