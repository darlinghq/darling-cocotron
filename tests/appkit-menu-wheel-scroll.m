// Copyright (C) 2026 Lubos Dolezel
//
// A menu higher than the screen, of a pop-up button or a context menu, is no higher than the screen's visible frame,
// and the scroll wheel (and for a pop-up button the arrow keys)
// scrolls its rows while it is tracked. Darling's own menu views are asked where the first row is.
// The wheel scrolls the menu under the pointer, so the context menu is opened there; where the pointer cannot be told
// (Wayland before it has entered a window) its scrolling is not checked.
//
// Build: clang -fobjc-arc -framework AppKit -framework ApplicationServices appkit-menu-wheel-scroll.m
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <unistd.h>

@interface NSView (MenuViews)
- (NSRect) rectForItemAtIndex: (NSInteger) index;
@end

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSView *menuView(NSView *view) {
    if ([view respondsToSelector: @selector(rectForItemAtIndex:)])
        return view;
    for (NSView *child in [view subviews]) {
        NSView *found = menuView(child);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSView *shownMenu(void) {
    for (NSWindow *window in [NSApp windows]) {
        NSView *view = [window isVisible] ? menuView([window contentView]) : nil;
        if (view != nil)
            return view;
    }
    return nil;
}

static void after(NSTimeInterval delay, void (^block)(void)) {
    NSTimer *timer = [NSTimer timerWithTimeInterval: delay repeats: NO block: ^(NSTimer *t) { block(); }];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
}

static void wheel(int lines) {
    CGEventRef event = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, lines);
    [NSApp postEvent: [NSEvent eventWithCGEvent: event] atStart: NO];
    CFRelease(event);
}

static void key(NSWindow *window, unichar character, unsigned short code) {
    NSString *c = [NSString stringWithCharacters: &character length: 1];
    [NSApp postEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0
                                      timestamp: [[NSProcessInfo processInfo] systemUptime]
                                   windowNumber: [window windowNumber] context: nil characters: c
                    charactersIgnoringModifiers: c isARepeat: NO keyCode: code]
             atStart: NO];
}

// Looks at the open menu, scrolls it down and up again, and closes it.
static void probe(const char *name, NSWindow *window, BOOL underPointerOnly) {
    static CGFloat first;
    static BOOL skip;
    skip = NO;
    after(1.0, ^{
        NSView *view = shownMenu();
        NSScreen *screen = [NSScreen mainScreen];
        CHECK(view != nil);
        CGFloat height = NSHeight([[view window] frame]);
        fprintf(stderr, "%s: menu height %g, visible %g\n", name, height, NSHeight([screen visibleFrame]));
        CHECK(height <= NSHeight([screen visibleFrame]));
        first = NSMinY([view rectForItemAtIndex: 0]);
        skip = underPointerOnly && !NSPointInRect([NSEvent mouseLocation], [[view window] frame]);
        if (skip)
            fprintf(stderr, "%s: the pointer is not over the menu, scrolling is not checked\n", name);
        wheel(-10);
    });
    after(2.0, ^{
        CGFloat scrolled = NSMinY([shownMenu() rectForItemAtIndex: 0]);
        fprintf(stderr, "%s: first row at %g, after the wheel at %g\n", name, first, scrolled);
        CHECK(skip || scrolled < first - 20);
        wheel(10);
    });
    after(3.0, ^{
        CHECK(NSMinY([shownMenu() rectForItemAtIndex: 0]) == first);
        // The arrow keys of a pop-up button's menu keep the selection in sight.
        if (!underPointerOnly)
            for (int i = 0; i < 50; i++)
                key(window, NSDownArrowFunctionKey, 125);
    });
    after(10.0, ^{
        if (!underPointerOnly) {
            NSRect row = [shownMenu() rectForItemAtIndex: 50];
            fprintf(stderr, "%s: row 50 at %g after the arrow keys\n", name, NSMinY(row));
            CHECK(NSMinY(row) >= 0 && NSMaxY(row) <= NSHeight([shownMenu() bounds]));
        }
        key(window, 27, 53);
    });
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 300, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(20, 30, 200, 26) pullsDown: NO];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Long"];
        for (int i = 0; i < 100; i++) {
            [popup addItemWithTitle: [NSString stringWithFormat: @"Item %d", i]];
            [menu addItemWithTitle: [NSString stringWithFormat: @"Item %d", i] action: NULL keyEquivalent: @""];
        }
        [[window contentView] addSubview: popup];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];

        // a menu that does not answer must not hang the test
        alarm(60);
        probe("pop-up button", window, NO);
        [popup performClick: nil];
        probe("context menu", window, YES);
        NSPoint pointer = [NSEvent mouseLocation];
        [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(pointer.x - 30, pointer.y + 30) inView: nil];

        printf("%s (%d failures)\n", failures ? "FAILED" : "PASS", failures);
        fflush(stdout);
        _exit(failures ? 1 : 0);
    }
}
