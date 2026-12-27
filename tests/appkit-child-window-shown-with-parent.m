// CFLAGS: -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// Child windows ordered in together with their parent are on the screen, also a child of a child, and come back with a
// parent that is ordered out and in. On Wayland they are popups, which some compositors (Sway) never show when they were
// made before their parent had contents, and dismiss when their parent loses the focus. Passes on macOS 15.8 and on X11 as well.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static BOOL waitUntilOnScreen(NSArray *windows)
{
    for (int i = 0; i < 50; i++) {
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 0.1];
        NSEvent *event;
        while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
            [NSApp sendEvent: event];
        NSArray *numbers = [NSWindow windowNumbersWithOptions: 0];
        BOOL all = YES;
        for (NSWindow *window in windows)
            all = all && [numbers containsObject: [NSNumber numberWithInteger: [window windowNumber]]];
        if (all)
            return YES;
    }
    return NO;
}

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static NSWindow *makeWindow(NSRect frame, NSUInteger style)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame styleMask: style backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    return window;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *parent = makeWindow(NSMakeRect(200, 200, 400, 300), NSWindowStyleMaskTitled);
        NSWindow *child = makeWindow(NSMakeRect(250, 250, 60, 60), NSWindowStyleMaskBorderless);
        NSWindow *grandchild = makeWindow(NSMakeRect(260, 260, 20, 20), NSWindowStyleMaskBorderless);

        [parent makeKeyAndOrderFront: nil];
        [parent addChildWindow: child ordered: NSWindowAbove];
        [child addChildWindow: grandchild ordered: NSWindowAbove];
        expect(waitUntilOnScreen(@[ parent, child, grandchild ]), "child windows added right after their parent is ordered in");

        // The window system hides the window only once the run loop turns.
        [parent orderOut: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
        [parent makeKeyAndOrderFront: nil];
        [child orderFront: nil];
        [grandchild orderFront: nil];
        expect(waitUntilOnScreen(@[ parent, child, grandchild ]), "and after it is ordered out and in again");

        NSWindow *other = makeWindow(NSMakeRect(700, 200, 300, 200), NSWindowStyleMaskTitled);
        [other makeKeyAndOrderFront: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
        expect(waitUntilOnScreen(@[ parent, child, grandchild, other ]), "and while another window has the focus");
        [parent makeKeyAndOrderFront: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
        expect(waitUntilOnScreen(@[ parent, child, grandchild, other ]), "and once their parent has it again");
        printf(failures ? "FAIL\n" : "PASS\n");
    }
    return failures != 0;
}
