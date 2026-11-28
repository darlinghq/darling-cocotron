// Copyright (C) 2026 Lubos Dolezel
//
// Menu tracking ends when the application resigns, which is announced to the tracking loops with an
// application-defined event (subtype NSApplicationDeactivated) put at the front of the event queue. An
// application that resigned and then became active again before any menu was tracked leaves such an event
// in the queue; the next pop-up menu must not end because of it. An event that arrives while a menu is
// tracked (the application resigns while the menu is open) ends the tracking as before.
// The contract is that of -[NSMenu popUpMenuPositioningItem:atLocation:inView:] and -cancelTracking
// (https://developer.apple.com/documentation/appkit/nsmenu/1526931-popupmenupositioningitem): the call
// returns when the menu is dismissed or an item chosen, not before.
// Build: clang -framework AppKit appkit-menu-popup-stale-deactivation.m (no ARC)
// Run: with a display; the exit status is the number of failures.
#import <AppKit/AppKit.h>
#import "../AppKit/NSMenu.subproj/NSMenuWindow.h"
#include <mach/mach_time.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)

static NSTimeInterval now(void) {
    static mach_timebase_info_data_t timebase;

    if (timebase.denom == 0)
        mach_timebase_info(&timebase);
    return (double) mach_absolute_time() * timebase.numer / timebase.denom / 1e9;
}

static NSEvent *deactivatedEvent(void) {
    return [NSEvent otherEventWithType: NSAppKitDefined location: NSZeroPoint modifierFlags: 0 timestamp: now()
                          windowNumber: 0 context: nil subtype: NSApplicationDeactivated data1: 0 data2: 0];
}

static BOOL menuWindowVisible(void) {
    for (NSWindow *window in [NSApp windows])
        if ([window isKindOfClass: [NSMenuWindow class]] && [window isVisible])
            return YES;
    return NO;
}

static void spin(NSTimeInterval seconds, BOOL (^done)(void)) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];

    while ([end timeIntervalSinceNow] > 0 && !(done != nil && done()))
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

// Pops a menu up and, 300 ms later, runs `atTimer` (while the menu is tracked); returns how long the call took.
static NSTimeInterval popUp(NSWindow *window, void (^atTimer)(NSMenu *), BOOL *menuUp) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"popup"] autorelease];
    [menu addItemWithTitle: @"One" action: NULL keyEquivalent: @""];
    NSTimer *timer = [NSTimer timerWithTimeInterval: 0.3 repeats: NO block: ^(NSTimer *t) {
        *menuUp = menuWindowVisible();
        atTimer(menu);
    }];
    NSTimeInterval start = now();

    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
    [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(50, 50) inView: [window contentView]];
    [timer invalidate];
    return now() - start;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 400, 300)
                                                   styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [window makeKeyAndOrderFront: nil];
    spin(5.0, ^BOOL { return [window isKeyWindow] && [NSApp isActive]; });
    spin(0.5, nil);

    // A leftover event from before the application became active again.
    [NSApp postEvent: deactivatedEvent() atStart: YES];
    spin(0.05, nil);
    [NSApp _windowDidBecomeActive: window];
    BOOL up = NO;
    NSTimeInterval elapsed = popUp(window, ^(NSMenu *menu) { [menu cancelTracking]; }, &up);
    CHECK(up, "stale: no menu window was visible at the timer");
    CHECK(elapsed >= 0.25, "stale: the pop-up ended after %.0f ms", elapsed * 1000);
    printf("%s: leftover event is ignored (%.0f ms)\n", up && elapsed >= 0.25 ? "PASS" : "FAIL", elapsed * 1000);

    // The application resigns while the menu is tracked: the tracking ends.
    up = NO;
    elapsed = popUp(window, ^(NSMenu *menu) { [NSApp postEvent: deactivatedEvent() atStart: YES]; }, &up);
    CHECK(up, "resign: no menu window was visible at the timer");
    CHECK(elapsed >= 0.25 && elapsed < 1.5, "resign: the pop-up ended after %.0f ms", elapsed * 1000);
    CHECK(!menuWindowVisible(), "resign: the menu is still shown");
    printf("%s: resign while tracking ends it (%.0f ms)\n", up && elapsed >= 0.25 && elapsed < 1.5 ? "PASS" : "FAIL", elapsed * 1000);

    printf("%s: %d failure(s)\n", failures == 0 ? "PASS" : "FAIL", failures);
    [pool drain];
    return failures;
}
