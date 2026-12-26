// Copyright (C) 2026 Lubos Dolezel
//
// -[NSMenu popUpMenuPositioningItem:atLocation:inView:] shows the menu and tracks it until an item is chosen
// or the tracking is cancelled; it does not return before that
// (https://developer.apple.com/documentation/appkit/nsmenu/1526931-popupmenupositioningitem). A menu
// popped up from a window must therefore stay up whether or not an earlier menu was shown and dismissed
// from another window before that window was created, on every window-system backend. The test creates a
// window, pops a menu up from it, cancels the tracking from a timer about 300 ms later, and repeats this
// with a new window each time, once keeping the earlier windows open and once closing them. Each pop-up
// must still be up (its menu window visible) when the timer fires and must return NO after the cancel.
//
// Closing a window moves the focus away from it, and the application used to take that for another
// application being activated, when a window ordered in at that moment had not been given the focus yet:
// the application resigned, which posted the event that ends menu tracking, and the next pop-up found it
// at once. The failure is timing dependent, so the closing rounds are repeated.
// Anything else that takes the activation while the test runs (another program on the same display, or one that
// an earlier, timed-out run left behind in the guest) ends the menu tracking too, as on macOS. The test counts
// the resignations so that a failure tells the two apart.
// Build: clang -framework AppKit appkit-menu-popup-new-window.m (no ARC)
// Run: with DARLING_APPKIT_BACKEND=x11 or wayland and a display; the exit status is the number of failures.
#import <AppKit/AppKit.h>
#import "../AppKit/NSMenu.subproj/NSMenuWindow.h"
#include <stdio.h>
#include <stdlib.h>

static int failures;
static int resignations;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)

static NSMenuWindow *openMenuWindow(void) {
    for (NSWindow *window in [NSApp windows])
        if ([window isKindOfClass: [NSMenuWindow class]] && [window isVisible])
            return (NSMenuWindow *) window;
    return nil;
}

static void spin(NSTimeInterval seconds, BOOL (^done)(void)) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];

    while ([end timeIntervalSinceNow] > 0 && !(done != nil && done()))
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

static void round_(int number, BOOL closeWindow, NSWindow **keep) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300 + 20 * number, 300, 400, 300)
                                                   styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [window makeKeyAndOrderFront: nil];
    // Wait for the window to be key and the application active (a compositor makes it key a moment later).
    spin(5.0, ^BOOL { return [window isKeyWindow] && [NSApp isActive]; });
    spin(0.3, nil);
    CHECK([window isKeyWindow], "round %d: window not key", number);

    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"popup"] autorelease];
    [menu addItemWithTitle: @"One" action: NULL keyEquivalent: @""];
    [menu addItemWithTitle: @"Two" action: NULL keyEquivalent: @""];

    __block BOOL timerFired = NO, menuUpAtTimer = NO;
    NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
    int resignedBefore = resignations;
    NSTimer *timer = [NSTimer timerWithTimeInterval: 0.3 repeats: NO block: ^(NSTimer *t) {
        timerFired = YES;
        menuUpAtTimer = openMenuWindow() != nil;
        [menu cancelTracking];
    }];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];

    BOOL chosen = [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(50, 50) inView: [window contentView]];
    NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - start;

    if (resignations != resignedBefore)
        fprintf(stderr, "NOTE round %d: the application resigned active during the pop-up; is another program using this display?\n",
                number);
    CHECK(timerFired, "round %d: the pop-up returned before the cancel timer fired (after %.0f ms)", number, elapsed * 1000);
    CHECK(menuUpAtTimer, "round %d: no menu window was visible when the timer fired", number);
    CHECK(!chosen, "round %d: the pop-up returned YES", number);
    CHECK(elapsed >= 0.25, "round %d: the pop-up returned after %.0f ms", number, elapsed * 1000);
    printf("%s round %d (%s): %.0f ms\n", timerFired && menuUpAtTimer && elapsed >= 0.25 ? "PASS" : "FAIL",
           number, closeWindow ? "earlier windows closed" : "earlier windows kept", elapsed * 1000);
    fflush(stdout);
    [timer invalidate];
    spin(0.3, nil);
    if (closeWindow)
        [window close];
    else
        *keep = window;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSWindow *kept = nil;
    int i;

    [NSApplication sharedApplication];
    [[NSNotificationCenter defaultCenter] addObserverForName: NSApplicationDidResignActiveNotification object: nil
                                                       queue: nil usingBlock: ^(NSNotification *note) { resignations++; }];
    for (i = 0; i < 4; i++)
        round_(i, NO, &kept);
    for (i = 4; i < 12; i++)
        round_(i, YES, &kept);
    printf("%s: %d failure(s)\n", failures == 0 ? "PASS" : "FAIL", failures);
    [pool drain];
    return failures;
}
