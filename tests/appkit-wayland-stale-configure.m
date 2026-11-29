/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// The size an application asks for with -setFrame: is authoritative until the compositor has seen it: a configure that arrives
// before that answers an older state and must not take the size back. The window of this program is made 80 points wide and,
// 300 ms later, 440 wide, while the compositor of tests/wayland-stale-configure-server.c (which keeps a floor under the width
// of a window, as sway does) answers the size limits that go out with the second size, before it has seen a buffer of it,
// with a configure that makes the window 114 wide; 700 ms after it sees the 440 wide buffer it configures the window 320x250, which, as the answer to the size the
// application chose, is obeyed. Usage: appkit-wayland-stale-configure; for appkit-wayland-stale-configure.sh. Needs
// DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY (SKIP otherwise). Prints FAIL lines, then PASS or FAILED.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;
static void expect(BOOL condition, const char *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static void spin(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
            printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
            return 0;
        }
        [NSApplication sharedApplication];
        if (![NSStringFromClass([[NSClassFromString(@"NSDisplay") performSelector: @selector(currentDisplay)] class])
                    isEqualToString: @"WaylandDisplay"]) {
            printf("SKIP: the Wayland backend is not in use\n");
            return 0;
        }
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window orderFront: nil];
        spin(1.0);
        NSRect frame = [window frame];
        frame.size = NSMakeSize(80, 340);
        [window setFrame: frame display: YES];
        spin(0.3);
        // The window is made 440 wide. Its size limits go out with the request, and the compositor, which still has only the
        // narrow buffer, answers them with a configure that makes the window 114 wide before it has seen the new size.
        frame.size = NSMakeSize(440, 340);
        [window setFrame: frame display: NO];
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.3, false);
        expect((int) [window frame].size.width == 440, "a configure that answers the older, narrow state leaves the window 440 wide");
        // The window is drawn now; the configure that answers the 440 wide buffer arrives.
        [window display];
        spin(1.2);
        expect((int) [window frame].size.width == 320 && (int) [window frame].size.height == 250,
               "the configure that answers the size the application chose is obeyed");
        [window close];
        printf(failures == 0 ? "PASS\n" : "FAILED\n");
    }
    return failures == 0 ? 0 : 1;
}
