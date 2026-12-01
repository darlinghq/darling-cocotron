/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window keeps showing what the application draws when the compositor releases the buffer of the previous frame only after
// it has sent the frame callback of the next one (sway does). The window is drawn continuously, so that it has a new frame
// waiting whenever a frame callback arrives while both of its buffers are still held; then it is made larger with -setFrame:.
// The compositor of tests/wayland-release-after-done-server.c must see a buffer of the new size: a window that asks for a
// frame callback it never commits for stays at the size it had, and the compositor shows the application's larger window
// cropped, and sends no pointer event for the part outside. Usage: appkit-wayland-release-after-done; for
// appkit-wayland-release-after-done.sh. Needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY (SKIP otherwise). Prints FAIL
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

@interface DrawnView : NSView
@property int frame_number;
@end
@implementation DrawnView
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithCalibratedRed: (self.frame_number % 10) / 10.0 green: 0.4 blue: 0.7 alpha: 1] set];
    NSRectFill([self bounds]);
}
@end

// Draws the window again every few milliseconds for the given time.
static void drawContinuously(NSWindow *window, DrawnView *view, NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
        view.frame_number++;
        [view setNeedsDisplay: YES];
        [window displayIfNeeded];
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
        DrawnView *view = [[DrawnView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
        [window setContentView: view];
        [window orderFront: nil];
        drawContinuously(window, view, 1.0);
        NSRect frame = [window frame];
        frame.size = NSMakeSize(450, 340);
        [window setFrame: frame display: YES];
        drawContinuously(window, view, 1.5);
        expect((int) [window frame].size.width == 450, "the window is 450 wide");
        [window close];
        printf(failures == 0 ? "PASS\n" : "FAILED\n");
    }
    return failures == 0 ? 0 : 1;
}
