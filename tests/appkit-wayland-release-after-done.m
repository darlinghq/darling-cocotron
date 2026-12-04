/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window keeps showing what the application draws when the compositor releases the buffer of the previous frame only after
// it has sent the frame callback of the next one (sway does). The window is drawn continuously, so that it has a new frame
// waiting whenever a frame callback arrives while both of its buffers are still held; then it is made larger with -setFrame:.
// The compositor of tests/wayland-release-after-done-server.c must see a buffer of the new size: a window that asks for a
// frame callback it never commits for stays at the size it had, and the compositor shows the application's larger window
// cropped, and sends no pointer event for the part outside. The window is then made larger and smaller again, and several
// windows are drawn for a short, different time and closed: against a compositor that releases buffers with explicit sync
// (no wl_buffer.release) a window waits for the release points by looking at them every few milliseconds, and that must go on
// through every resize and end with the window. Usage: appkit-wayland-release-after-done; for
// appkit-wayland-release-after-done.sh. Needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY (SKIP otherwise). Prints FAIL
// lines, then PASS or FAILED.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static int failures;
static void expect(BOOL condition, const char *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

@interface DrawnView : NSView {
    int _frame_number;   // declared: the 32-bit Objective-C runtime has no ivars synthesized from a property
}
@property int frame_number;
@end
@implementation DrawnView
@synthesize frame_number = _frame_number;
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithCalibratedRed: (self.frame_number % 10) / 10.0 green: 0.4 blue: 0.7 alpha: 1] set];
    NSRectFill([self bounds]);
}
@end

// Runs the event loop for the given time without drawing.
static void idle(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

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

static long long nowMilliseconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_REALTIME, &now);
    return (long long) now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static double cpuSeconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &now);
    return now.tv_sec + now.tv_nsec / 1e9;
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

        // The window is resized again, to sizes the compositor tells apart, each after continuous drawing of a different length
        // (the compositor's cycle of frame callback and release is 28 ms long, and the window is stuck for a resize at most
        // places of it). After a resize nothing is drawn: the frame of the new size is the last one, and it has to reach the
        // compositor by itself, when the buffers it waits for are released. The drawing of the next loop would present it
        // too, but only after the time that idle() waits, which the script treats as stuck. The script compares "RESIZE
        // <width> <time>" with the time the compositor got a buffer of that width.
        static const int widths[] = {520, 610, 480, 560, 500, 640, 470, 590};
        for (size_t i = 0; i < sizeof(widths) / sizeof(widths[0]); i++) {
            drawContinuously(window, view, 0.3 + 0.007 * i);
            frame = [window frame];
            frame.size = NSMakeSize(widths[i], 340);
            printf("RESIZE %d %lld\n", widths[i], nowMilliseconds());
            fflush(stdout);
            [window setFrame: frame display: YES];
            idle(0.35);
            expect((int) [window frame].size.width == widths[i], "the window has the size it was given");
        }
        // A frame is waiting and nothing more is drawn. A compositor that never releases its buffers leaves the window looking
        // at the release points every few milliseconds; the process time of that wait is printed.
        drawContinuously(window, view, 0.2);
        view.frame_number++;
        [view setNeedsDisplay: YES];
        [window displayIfNeeded];
        double cpuBefore = cpuSeconds();
        NSDate *start = [NSDate date];
        idle(1.5);
        printf("CPU %.0f ms of %.0f ms with a frame waiting\n", (cpuSeconds() - cpuBefore) * 1000,
               -[start timeIntervalSinceNow] * 1000);
        [window close];

        // Windows closed while their buffers are held by the compositor: after a different time each, so that the close falls at
        // different places of the compositor's 28 ms cycle of frame callback and release.
        for (int i = 0; i < 6; i++) {
            NSWindow *other = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 300, 200)
                                                          styleMask: NSWindowStyleMaskTitled
                                                            backing: NSBackingStoreBuffered
                                                              defer: NO];
            DrawnView *otherView = [[DrawnView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
            [other setContentView: otherView];
            [other orderFront: nil];
            long long opened = nowMilliseconds();
            drawContinuously(other, otherView, 0.3 + 0.005 * i);
            printf("WINDOW %lld %lld\n", opened, nowMilliseconds());
            fflush(stdout);
            [other close];
        }
        // Nothing is left to draw: the process must be idle now.
        cpuBefore = cpuSeconds();
        start = [NSDate date];
        idle(1.5);
        double idleCPU = (cpuSeconds() - cpuBefore) * 1000;
        printf("CPU %.0f ms of %.0f ms idle after the windows were closed\n", idleCPU, -[start timeIntervalSinceNow] * 1000);
        // A window that went on looking at release points after it was closed would take about 170 ms here.
        expect(idleCPU < 100, "the process is idle after its windows were closed");
        printf(failures == 0 ? "PASS\n" : "FAILED\n");
    }
    return failures == 0 ? 0 : 1;
}
