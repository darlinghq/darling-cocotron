// CFLAGS: -framework Foundation -framework AppKit -framework ApplicationServices
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A pointer warp with the mouse connected to the cursor, and the mouse-look loop of a program that warps the pointer back
// to the centre of its window every frame, whether or not the mouse moved: it reads the location, takes the distance from
// the centre as the motion of the frame, and warps. The total has to be the motion the driver made (a motion that falls
// between the read and the warp of its frame is lost on every window system, so a tenth may be missing), and the pointer
// has to stay at the centre once the mouse rests. And a warp of another thread, which the main thread waits for.
// Driven by appkit-warp-recentre.sh.
// Usage: appkit-warp-recentre [window|capture]
// capture: the display is captured and the window covers it (set CAPTURE=1 for the driver).
// Prints the measured values, then PASS/FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
static double nsDX, nsDY;
static int nsCount;

static void expect(BOOL ok, const char *what) {
    fprintf(stderr, "%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void pump(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    do {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.004]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil) {
            if ([event type] == NSMouseMoved) {
                nsDX += [event deltaX];
                nsDY += [event deltaY];
                nsCount++;
            }
            [NSApp sendEvent: event];
        }
    } while ([end timeIntervalSinceNow] > 0);
}

static CGPoint location(void) {
    CGEventRef event = CGEventCreate(NULL);
    CGPoint p = CGEventGetLocation(event);
    CFRelease(event);
    return p;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        const char *mode = argc > 1 ? argv[1] : "window";
        BOOL capture = strcmp(mode, "capture") == 0;
        NSRect content = NSMakeRect(200, 200, 600, 400);
        NSUInteger style = NSTitledWindowMask;
        if (capture) {
            CGDisplayCapture(kCGDirectMainDisplay);
            content = [[NSScreen mainScreen] frame];
            style = NSBorderlessWindowMask;
        }
        NSWindow *window = [[NSWindow alloc] initWithContentRect: content
                                                       styleMask: style
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"warp-recentre"];
        [window setAcceptsMouseMovedEvents: YES];
        if (capture)
            [window setLevel: CGShieldingWindowLevel()];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        [NSApp finishLaunching];
        pump(1.0);
        fprintf(stderr, "READY\n");
        // The driver places the window and moves the pointer over it.
        pump(3.0);

        CGFloat primaryHeight = NSHeight([[[NSScreen screens] objectAtIndex: 0] frame]);
        NSRect frame = [window frame];
        CGPoint center = CGPointMake(floor(NSMidX(frame)), floor(primaryHeight - NSMidY(frame)));

        // 0. a warp of another thread, while this one waits for that thread
        CGPoint corner = CGPointMake(center.x - 100, center.y - 80);
        dispatch_semaphore_t warped = dispatch_semaphore_create(0);
        __block CGPoint seenThere = CGPointZero;
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            CGWarpMouseCursorPosition(corner);
            seenThere = location();
            dispatch_semaphore_signal(warped);
        });
        BOOL returned = dispatch_semaphore_wait(warped, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0;
        CGPoint seen = location();
        fprintf(stderr, "warp of another thread: %s, corner (%.0f, %.0f), location (%.1f, %.1f)\n",
                returned ? "returned" : "still waits", corner.x, corner.y, seen.x, seen.y);
        expect(returned, "a warp of another thread does not wait for the main thread");
        // The X11 backend moves the pointer in the next turn of the run loop.
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend != NULL && strcmp(backend, "x11") == 0)
            fprintf(stderr, "SKIP the main thread sees the target of a warp of another thread at once (X11)\n");
        else {
            expect(fabs(seenThere.x - corner.x) < 1.5 && fabs(seenThere.y - corner.y) < 1.5, "a thread that warps sees the target at once");
            expect(fabs(seen.x - corner.x) < 1.5 && fabs(seen.y - corner.y) < 1.5,
                   "the main thread sees the target of a warp of another thread at once");
        }
        pump(0.6);
        seen = location();
        expect(fabs(seen.x - corner.x) < 1.5 && fabs(seen.y - corner.y) < 1.5, "the pointer stays there");

        // 1. one warp, then one motion of the mouse
        CGError err = CGWarpMouseCursorPosition(center);
        CGPoint at = location();
        fprintf(stderr, "warp: error %d, centre (%.0f, %.0f), location (%.1f, %.1f)\n", (int) err, center.x, center.y, at.x, at.y);
        pump(0.6);
        at = location();
        expect(err == kCGErrorSuccess && fabs(at.x - center.x) < 1.5 && fabs(at.y - center.y) < 1.5,
               "the location after a warp is the target");
        int32_t dx = 0, dy = 0;
        CGGetLastMouseDelta(&dx, &dy);
        nsDX = nsDY = 0;
        nsCount = 0;
        fprintf(stderr, "STEP 1\n");
        pump(1.5);
        at = location();
        CGGetLastMouseDelta(&dx, &dy);
        fprintf(stderr, "after motion (10, 5): location - centre (%.1f, %.1f), NSEvent deltas (%.0f, %.0f) in %d events, last delta (%d, %d)\n",
                at.x - center.x, at.y - center.y, nsDX, nsDY, nsCount, dx, dy);
        expect(fabs(at.x - center.x - 10) < 1.5 && fabs(at.y - center.y - 5) < 1.5, "a motion after a warp starts from the target");
        expect(fabs(nsDX - 10) < 1.5 && fabs(nsDY - 5) < 1.5 && abs(dx - 10) <= 1 && abs(dy - 5) <= 1,
               "the deltas of a motion after a warp are the motion");

        // 2. the loop: 20 motions of (10, 0), the pointer is warped back every frame
        CGWarpMouseCursorPosition(center);
        pump(0.6);
        CGGetLastMouseDelta(&dx, &dy);
        nsDX = nsDY = 0;
        nsCount = 0;
        double totalX = 0, totalY = 0;
        int frames = 0, lastDX = 0, lastDY = 0;
        fprintf(stderr, "STEP 2\n");
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 5.0];
        while ([end timeIntervalSinceNow] > 0) {
            // The frame: the program draws (and reads no events) for a while after the warp, then takes the events.
            usleep(16000);
            pump(0.001);
            at = location();
            if (fabs(at.x - center.x) >= 0.5 || fabs(at.y - center.y) >= 0.5) {
                totalX += at.x - center.x;
                totalY += at.y - center.y;
                frames++;
            }
            CGWarpMouseCursorPosition(center);
            CGGetLastMouseDelta(&dx, &dy);
            lastDX += dx;
            lastDY += dy;
        }
        pump(0.5);
        at = location();
        fprintf(stderr, "loop: motion by location (%.1f, %.1f) in %d frames, NSEvent deltas (%.0f, %.0f), CGGetLastMouseDelta (%d, %d), final offset (%.1f, %.1f)\n",
                totalX, totalY, frames, nsDX, nsDY, lastDX, lastDY, at.x - center.x, at.y - center.y);
        expect(totalX > 179 && totalX < 202 && fabs(totalY) < 2, "the loop saw the motion of the mouse, once");
        expect(fabs(at.x - center.x) < 1.5 && fabs(at.y - center.y) < 1.5, "the pointer rests at the centre");
        expect(abs(lastDX - 200) <= 2 && abs(lastDY) <= 2, "CGGetLastMouseDelta adds up to the motion");

        // 3. two warps with no events read between them: the motion of the mouse between them counts, the way of a warp does not
        CGWarpMouseCursorPosition(corner);
        pump(0.6);
        CGGetLastMouseDelta(&dx, &dy);
        CGWarpMouseCursorPosition(center);
        fprintf(stderr, "STEP 3\n");
        usleep(800000);
        CGWarpMouseCursorPosition(center);
        pump(0.6);
        CGGetLastMouseDelta(&dx, &dy);
        fprintf(stderr, "two warps: CGGetLastMouseDelta (%d, %d)\n", dx, dy);
        expect(abs(dx - 10) <= 1 && abs(dy) <= 1, "the deltas after two warps are the motion between them");

        // 4. warps while another thread shows and hides a window, which takes the window system's events in that thread: the
        // program must survive it
        CGSConnectionID connection = CGSMainConnectionID();
        CGSWindowID other = 0;
        CGSRegionRef region = NULL;
        CGRect rect = CGRectMake(900, 700, 60, 60);
        CGSNewRegionWithRect(&rect, &region);
        CGError made = CGSNewWindow(connection, 0, 0, 0, region, &other);
        __block _Atomic BOOL stop = NO;
        dispatch_semaphore_t stopped = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            while (!stop) {
                CGSOrderWindow(connection, other, kCGSOrderAbove, 0);
                CGSOrderWindow(connection, other, kCGSOrderOut, 0);
            }
            dispatch_semaphore_signal(stopped);
        });
        int warps = 0;
        for (end = [NSDate dateWithTimeIntervalSinceNow: 5]; [end timeIntervalSinceNow] > 0; warps++) {
            CGWarpMouseCursorPosition(CGPointMake(center.x + warps % 7, center.y));
            if (warps % 5 == 0)
                pump(0);
        }
        stop = YES;
        // Whether the other thread comes back from its last call is not the subject here.
        for (int i = 0; i < 20 && dispatch_semaphore_wait(stopped, DISPATCH_TIME_NOW) != 0; i++)
            pump(0.1);
        fprintf(stderr, "%d warps while another thread orders a window\n", warps);
        expect(made == kCGErrorSuccess && warps > 0, "the program survives warps while another thread orders a window");

        if (failures)
            fprintf(stderr, "FAILED %d\n", failures);
        else
            fprintf(stderr, "ALL PASSED\n");
    }
    return failures != 0;
}
