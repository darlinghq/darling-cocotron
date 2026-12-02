/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Fullscreen on the Wayland backend (xdg_toplevel set_fullscreen / unset_fullscreen),
// seen through the AppKit API. Needs a compositor that honours the requests, such as a
// headless sway: run with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY set; prints
// SKIP otherwise. A titled window that is made fullscreen has the fullscreen style bit and
// the frame of its screen (with a content view that fills it) once the compositor has answered,
// and returns to its previous size when it leaves fullscreen. A borderless window the size of the screen is promoted
// without asking, and gets the origin of its screen even when the application grew it from a window that was not at
// the screen's origin (the pointer position of a window is its origin plus the point in it), again when it is grown a
// second time after it was shrunk back.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

// Games make their borderless window the key window, which is what lets the backend take it for a fullscreen one.
@interface KeyBorderlessWindow : NSWindow
@end

@implementation KeyBorderlessWindow
- (BOOL) canBecomeKeyWindow { return YES; }
@end

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

// Runs the event loop until the condition holds or two seconds pass.
static BOOL waitFor(BOOL (^condition)(void)) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 2.0];
    while ([until timeIntervalSinceNow] > 0) {
        if (condition())
            return YES;
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
    return condition();
}

int main(void) {
    const char *backend = getenv("DARLING_APPKIT_BACKEND");
    if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
        printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
        return 0;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect screen = [[NSScreen mainScreen] frame];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(60, 60, 400, 300)
                                                       styleMask: NSTitledWindowMask | NSClosableWindowMask |
                                                                  NSResizableWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window makeKeyAndOrderFront: nil];
        waitFor(^BOOL { return [window isVisible]; });
        NSSize before = [[window contentView] frame].size;

        [window toggleFullScreen: nil];
        BOOL entered = waitFor(^BOOL {
            return ([window styleMask] & NSWindowStyleMaskFullScreen) != 0 &&
                   fabs([[window contentView] frame].size.width - screen.size.width) < 2;
        });
        expect(entered, "toggleFullScreen: gives the fullscreen style and the screen's width");
        expect(fabs([[window contentView] frame].size.height - screen.size.height) < 2, "and its height");
        // A fullscreen window is the screen's frame and its content fills it (the menu strip is out of the way).
        NSRect frame = [window frame];
        expect(fabs(frame.origin.x - screen.origin.x) < 2 && fabs(frame.origin.y - screen.origin.y) < 2 &&
               fabs(frame.size.width - screen.size.width) < 2 && fabs(frame.size.height - screen.size.height) < 2,
               "the frame of a fullscreen window is the screen's frame");
        expect(NSEqualSizes([[window contentView] frame].size, frame.size),
               "the content view of a fullscreen window is as large as its frame");

        [window toggleFullScreen: nil];
        BOOL left = waitFor(^BOOL {
            return ([window styleMask] & NSWindowStyleMaskFullScreen) == 0 &&
                   fabs([[window contentView] frame].size.width - before.width) < 2;
        });
        expect(left, "leaving fullscreen restores the previous size");
        expect(fabs([[window contentView] frame].size.height - before.height) < 2,
               "and the previous height, with the menu strip back");
        [window orderOut: nil];
        [window release];

        // A borderless window of exactly the screen's size is how borderless fullscreen is done.
        NSWindow *borderless = [[NSWindow alloc] initWithContentRect: screen
                                                           styleMask: NSBorderlessWindowMask
                                                             backing: NSBackingStoreBuffered
                                                               defer: NO];
        [borderless makeKeyAndOrderFront: nil];
        BOOL covers = waitFor(^BOOL {
            NSRect frame = [borderless frame];
            return fabs(frame.size.width - screen.size.width) < 2 && fabs(frame.size.height - screen.size.height) < 2;
        });
        expect(covers, "a screen-sized borderless window keeps the screen's size");
        [borderless orderOut: nil];
        [borderless release];

        // A window that is grown to the screen's size from a window below and beside the screen's origin, keeping its top
        // edge, is fullscreen with a frame that still has the old origin: the frame has to become the screen's.
        KeyBorderlessWindow *grown = [[KeyBorderlessWindow alloc]
                initWithContentRect: NSMakeRect(screen.origin.x + 60, screen.origin.y + 60, 400, 300)
                          styleMask: NSBorderlessWindowMask
                            backing: NSBackingStoreBuffered
                              defer: NO];
        [grown makeKeyAndOrderFront: nil];
        waitFor(^BOOL { return [grown isVisible]; });
        NSRect windowed = [grown frame];
        NSRect target = NSMakeRect(windowed.origin.x, NSMaxY(windowed) - screen.size.height, screen.size.width,
                                   screen.size.height);
        expect(fabs(target.origin.x - screen.origin.x) >= 2 && fabs(target.origin.y - screen.origin.y) >= 2,
               "the window is grown from an origin other than the screen's");
        [grown setFrame: target display: YES];
        BOOL placed = waitFor(^BOOL {
            NSRect frame = [grown frame];
            return fabs(frame.origin.x - screen.origin.x) < 2 && fabs(frame.origin.y - screen.origin.y) < 2;
        });
        expect(placed, "a borderless window grown to the screen's size takes the screen's origin");

        // Leaving fullscreen and entering it again: the window is back to the application's frame, which has the old origin
        // again, and the second fullscreen takes the origin of the screen just as the first did.
        [grown setFrame: windowed display: YES];
        waitFor(^BOOL { return NO; });  // two seconds for the compositor to answer unset_fullscreen
        NSRect shrunk = [grown frame];
        expect(fabs(shrunk.size.width - windowed.size.width) < 2 && fabs(shrunk.size.height - windowed.size.height) < 2,
               "a window shrunk back from the screen's size has its old size again");
        [grown setFrame: target display: YES];
        BOOL placedAgain = waitFor(^BOOL {
            NSRect frame = [grown frame];
            return fabs(frame.size.width - screen.size.width) < 2 && fabs(frame.origin.x - screen.origin.x) < 2 &&
                   fabs(frame.origin.y - screen.origin.y) < 2;
        });
        expect(placedAgain, "a window grown to the screen's size again takes the screen's origin again");
        [grown orderOut: nil];
        [grown release];
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures ? 1 : 0;
}
