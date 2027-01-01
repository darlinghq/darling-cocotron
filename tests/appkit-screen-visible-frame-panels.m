// Copyright (C) 2026 Darling contributors
//
// What -[NSScreen visibleFrame] says while panels of the desktop come and go. appkit-screen-visible-frame-panels.py runs
// this in a compositor of its own and has the panels; it reads the output. Darling only: a window is shown with "bar".
//
//   appkit-screen-visible-frame-panels SECONDS [bar]
//
// Prints a line for every screen as soon as the application object exists, before the run loop has run, and again whenever
// one of the frames has changed. With "bar" the application is active with a main menu and a window without a title bar, so
// that it shows a menu bar.
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *last = nil;
        [NSApplication sharedApplication];
        if (argc > 2) {
            [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
            NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
            [menu addItemWithTitle: @"Test" action: NULL keyEquivalent: @""];
            [[menu itemAtIndex: 0] setSubmenu: [[NSMenu alloc] initWithTitle: @"Test"]];
            [NSApp setMainMenu: menu];
        }
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: atof(argc > 1 ? argv[1] : "1")];
        NSWindow *window = nil;
        do {
            NSMutableArray *screens = [NSMutableArray array];
            for (NSScreen *screen in [NSScreen screens])
                [screens addObject: [NSString stringWithFormat: @"%@ of %@", NSStringFromRect([screen visibleFrame]),
                                                                NSStringFromRect([screen frame])]];
            NSString *now = [screens componentsJoinedByString: @"; "];
            if (![now isEqualToString: last]) {
                printf("visible %s\n", [now UTF8String]);
                fflush(stdout);
                last = now;
            }
            if (argc > 2 && window == nil) {
                [NSApp finishLaunching];
                window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200) styleMask: NSWindowStyleMaskBorderless
                                                       backing: NSBackingStoreBuffered defer: NO];
                [window makeKeyAndOrderFront: nil];
                [NSApp activateIgnoringOtherApps: YES];
            }
            NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                                   inMode: NSDefaultRunLoopMode dequeue: YES];
            if (event != nil)
                [NSApp sendEvent: event];
        } while ([end timeIntervalSinceNow] > 0);
    }
    return 0;
}
