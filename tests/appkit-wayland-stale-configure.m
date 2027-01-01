/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// The size an application asks for with -setFrame: is authoritative until it has been committed: a configure that was received
// before that was made before the compositor saw the size and must not take it back. The compositor of
// tests/wayland-stale-configure-server.c has limits on the width of a window, as sway does. The window of this program is made
// 80 points wide and, 300 ms later, 440 wide (the compositor has not answered the frame of the narrow buffer yet, so the
// window cannot commit the new size): the answer to the size limits that go out with the second size, made before the
// compositor has seen a buffer of it, makes the window 114 wide, and is not obeyed. Then the window is made 450 wide, which the
// compositor does not show: it answers the buffer at once with a configure for 320x250, before the frame callback, and that
// is obeyed, as the window must end the size the compositor shows. Last the window is made 330 wide and then 430: the answer to
// the size limits that go out with the second size says 330, and is received when the window has committed the new size, which
// the compositor had not seen when it sent it. It is not obeyed either. Usage: appkit-wayland-stale-configure; for
// appkit-wayland-stale-configure.sh. Needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY (SKIP otherwise). Prints FAIL
// lines, then PASS or FAILED.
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
        [window setFrame: frame display: YES];
        spin(0.05);
        expect((int) [window frame].size.width == 440, "a configure that answers the older, narrow state leaves the window 440 wide");
        // The compositor answers the frame of the narrow buffer, and shows the 440 wide buffer without another configure.
        spin(0.6);
        expect((int) [window frame].size.width == 440, "the window stays 440 wide when its buffer is shown");
        // The window is made 450 wide, a size the compositor does not show: it answers the buffer with a configure for 320x250
        // before it sends the frame callback, and the window ends the size the compositor shows.
        frame.size = NSMakeSize(450, 340);
        [window setFrame: frame display: YES];
        spin(1.0);
        expect((int) [window frame].size.width == 320 && (int) [window frame].size.height == 250,
               "a configure that answers the size the application chose, before the frame callback, is obeyed");
        frame.size = NSMakeSize(330, 340);
        [window setFrame: frame display: YES];
        spin(0.5);
        expect((int) [window frame].size.width == 330, "the window is 330 wide");
        frame.size = NSMakeSize(430, 340);
        [window setFrame: frame display: YES];
        spin(0.5);
        expect((int) [window frame].size.width == 430,
               "a configure sent before the compositor saw the 430 wide buffer, and received after the commit, is not obeyed");
        [window close];
        printf(failures == 0 ? "PASS\n" : "FAILED\n");
    }
    return failures == 0 ? 0 : 1;
}
