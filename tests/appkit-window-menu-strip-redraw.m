// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// The in-window menu strip is drawn again when the menu it shows changes after the window is on screen: the main menu is
// replaced, an item is added, removed, renamed or hidden, or a title's submenu is renamed. Needs a window system (X11
// or Wayland) and a menu strip in the window (DarlingMenuBarStyle main or window). Prints one PASS or FAIL line per
// check and exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static void runFor(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];

    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: until inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

static NSMenuItem *titleItem(NSString *title) {
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: @""] autorelease];

    [item setSubmenu: [[[NSMenu alloc] initWithTitle: title] autorelease]];
    return item;
}

static NSMenu *barMenu(void) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];

    [menu addItem: titleItem(@"App")];
    return menu;
}

// The strip is a subview of the window's frame view.
static NSView *strip(NSWindow *window) {
    for (NSView *view in [[[window contentView] superview] subviews])
        if ([view isKindOfClass: NSClassFromString(@"NSMainMenuView")])
            return view;
    return nil;
}

static void redrawnBy(NSWindow *window, NSString *what, void (^change)(void)) {
    [window displayIfNeeded];
    expect(![strip(window) needsDisplay], [what stringByAppendingString: @": drawn before the change"]);
    change();
    expect([strip(window) needsDisplay], [what stringByAppendingString: @": the strip is marked for drawing"]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp setMainMenu: barMenu()];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        [NSApp finishLaunching];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        runFor(2);

        expect(strip(window) != nil && ![strip(window) isHidden], @"the window has a menu strip");
        redrawnBy(window, @"the main menu replaced", ^{
            [NSApp setMainMenu: barMenu()];
        });
        redrawnBy(window, @"an item added", ^{
            [[NSApp mainMenu] addItem: titleItem(@"File")];
        });
        redrawnBy(window, @"an item renamed", ^{
            [[[NSApp mainMenu] itemAtIndex: 1] setTitle: @"Document"];
        });
        redrawnBy(window, @"a title's submenu renamed", ^{
            [[[[NSApp mainMenu] itemAtIndex: 1] submenu] setTitle: @"Edit"];
        });
        redrawnBy(window, @"an item hidden", ^{
            [[[NSApp mainMenu] itemAtIndex: 1] setHidden: YES];
        });
        redrawnBy(window, @"an item removed", ^{
            [[NSApp mainMenu] removeItemAtIndex: 1];
        });
    }
    return failures ? 1 : 0;
}
