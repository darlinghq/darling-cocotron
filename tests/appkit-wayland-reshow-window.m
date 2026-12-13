/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// Regression coverage for darlinghq/darling#3454: on the Wayland backend a window that was ordered out and is shown
// again must be mapped again, or no window is on screen while the application runs (Xcode: Welcome window,
// New Project chooser, Cancel). The application has finished launching, so a map may be deferred by
// -[NSApplication _mayTakeInputFocus] (mapWouldTakeFocusFromOthers); a map still deferred after the run loop has
// spun is the symptom and fails.
// Cases, each followed by a 2 s run loop spin and a report of what AppKit and the backend say:
//   (a) orderFront, orderOut, orderFront
//   (b) makeKeyAndOrderFront, orderOut, makeKeyAndOrderFront
//   (c) close (releasedWhenClosed NO), then makeKeyAndOrderFront
//   (d) A shown, A ordered out, B shown and B closed, then A makeKeyAndOrderFront (Welcome, chooser, Cancel)
//   (e) a sheet begun on B and ended, B closed, then A re-shown
// Usage: appkit-wayland-reshow-window [pump]. Without an argument the steps of a case follow each other without
// the run loop turning (an order out followed by an order in is coalesced in -[WaylandWindow hideWindow]); with
// "pump" the run loop spins 0.5 s between the steps, so every order out takes effect.
// FAIL: the window is not visible to AppKit, the backend has no live mapped surface for it, or its map is deferred.
// The backend state comes from Darling-private WaylandWindow methods, so the test needs the Wayland backend
// (DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY); otherwise it prints SKIP and exits 0 before opening a window.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>

@interface NSWindow (DarlingTest)
- (id) platformWindow;
@end

// WaylandWindow (AppKit/Wayland.backend/WaylandWindow.h)
@interface NSObject (WaylandWindowTest)
- (BOOL) isMapped;
- (BOOL) isOrderedIn;
- (BOOL) isMapDeferred;
- (void *) surface;
- (void *) toplevel;
- (void *) xdgSurface;
@end

static BOOL pumpBetween;
static int failures, inconclusive;

static void pump(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

static void step(void) {
    if (pumpBetween)
        pump(0.5);
}

static NSWindow *makeWindow(NSString *title, NSRect frame) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSTitledWindowMask | NSClosableWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setTitle: title];
    return window;
}

static void checkWindow(const char *name, NSWindow *window) {
    pump(2);
    id platform = [window platformWindow];
    BOOL visible = [window isVisible];
    if (![platform respondsToSelector: @selector(isMapped)] || ![platform respondsToSelector: @selector(toplevel)]) {
        failures++;
        printf("FAIL %s: visible=%d, not a Wayland backend window (%s)\n", name, visible,
               platform ? [NSStringFromClass([platform class]) UTF8String] : "no platform window");
        return;
    }
    BOOL mapped = [platform isMapped];
    BOOL orderedIn = [platform isOrderedIn];
    BOOL deferred = [platform isMapDeferred];
    BOOL surface = [platform surface] != NULL;
    BOOL toplevel = [platform toplevel] != NULL;
    BOOL xdgSurface = [platform xdgSurface] != NULL;
    BOOL live = mapped && toplevel && xdgSurface && surface;
    BOOL active = [NSApp isActive];
    // a map deferred while the application is inactive is designed behaviour (WaylandWindow.m), not a failure
    BOOL undecided = visible && !live && deferred && !active;
    BOOL ok = visible && live && !deferred;
    if (undecided) {
        inconclusive++;
        printf("INCONCLUSIVE: %s map deferred while app inactive\n", name);
    } else if (!ok)
        failures++;
    printf("%s %s: %s visible=%d key=%d mapped=%d orderedIn=%d mapDeferred=%d surface=%d xdgSurface=%d toplevel=%d appActive=%d\n",
           undecided ? "inconclusive" : ok ? "ok" : "FAIL", name,
           ok ? "mapped" : deferred ? "map deferred" : !visible ? "not visible to AppKit" : "not live",
           visible, [window isKeyWindow], mapped, orderedIn, deferred, surface, xdgSurface, toplevel, active);
}

static void closeAll(NSWindow *first, NSWindow *second) {
    [first orderOut: nil];
    [second orderOut: nil];
    pump(0.5);
}

int main(int argc, char **argv) {
    const char *backend = getenv("DARLING_APPKIT_BACKEND");
    if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
        printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
        return 0;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        pumpBetween = argc > 1 && strcmp(argv[1], "pump") == 0;
        printf("steps %s\n", pumpBetween ? "pumped" : "back to back");
        NSRect frameA = NSMakeRect(100, 300, 400, 300), frameB = NSMakeRect(200, 200, 300, 200);

        // The first show of window A is part of every case: it is what the application had on screen before.
        NSWindow *a = makeWindow(@"A", frameA);
        [a makeKeyAndOrderFront: nil];
        pump(1);
        checkWindow("(0) first show", a);
        [a orderOut: nil];
        pump(0.5);

        [a orderFront: nil];
        step();
        [a orderOut: nil];
        step();
        [a orderFront: nil];
        checkWindow("(a) orderFront, orderOut, orderFront", a);
        [a orderOut: nil];
        pump(0.5);

        [a makeKeyAndOrderFront: nil];
        step();
        [a orderOut: nil];
        step();
        [a makeKeyAndOrderFront: nil];
        checkWindow("(b) makeKeyAndOrderFront, orderOut, makeKeyAndOrderFront", a);
        pump(0.5);

        [a close];
        step();
        [a makeKeyAndOrderFront: nil];
        checkWindow("(c) close, makeKeyAndOrderFront", a);
        [a orderOut: nil];
        pump(0.5);

        NSWindow *b = makeWindow(@"B", frameB);
        [a makeKeyAndOrderFront: nil];
        pump(1);
        [a orderOut: nil];
        step();
        [b makeKeyAndOrderFront: nil];
        pump(1);
        [b close];
        step();
        [a makeKeyAndOrderFront: nil];
        checkWindow("(d) A out, B shown and closed, A makeKeyAndOrderFront", a);
        closeAll(a, b);

        [a makeKeyAndOrderFront: nil];
        pump(1);
        [b makeKeyAndOrderFront: nil];
        pump(1);
        NSWindow *sheet = makeWindow(@"Sheet", NSMakeRect(0, 0, 250, 120));
        [b beginSheet: sheet completionHandler: nil];
        pump(1);
        [b endSheet: sheet];
        step();
        [sheet orderOut: nil];
        [a orderOut: nil];
        step();
        [b close];
        step();
        [a makeKeyAndOrderFront: nil];
        checkWindow("(e) sheet on B ended, B closed, A re-shown", a);
        [a orderOut: nil];
        pump(0.5);
    }
    printf(failures ? "FAIL\n" : inconclusive ? "INCONCLUSIVE\n" : "PASS\n");
    return failures ? 1 : 0;
}
