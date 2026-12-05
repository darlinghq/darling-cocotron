/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Contract: an application that resigned while the window system's focus stayed in its windows (the focus does
// not arrive again, so no new focus report follows) is the front process and the menu bar owner again once a
// window of it is reported active.
// Prints PASS, FAIL, or SKIP when the window system's keyboard focus never arrives in the window (no window
// server focus, or a backend that does not report its keyboard focus). Needs a window server for the windows.
// Build: clang -framework AppKit appkit-application-reactivation-restores-front-process.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

extern void *_CGSNativeConnectionKeyboardFocus(void);

@interface NSWindow (BackendCallbacks)
- (void) platformWindowActivated: (id) window displayIfNeeded: (BOOL) displayIfNeeded;
- (void) platformWindowDeactivated: (id) window checkForAppDeactivation: (BOOL) check;
@end

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *a = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 200, 100)
                                                  styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
        [a orderFront: nil];
        [a platformWindowActivated: nil displayIfNeeded: NO];
        spin(0.3);
        CHECK([NSApp isActive], "application not active with a window holding the focus");
        pid_t me = getpid();
        if (_CGSNativeConnectionKeyboardFocus() == NULL ||
            [[[NSWorkspace sharedWorkspace] frontmostApplication] processIdentifier] != me) {
            printf("SKIP: the window system's focus never arrived in the window\n");
            return 0;
        }

        // The window is reported inactive and the application resigns; the window system's focus is not touched.
        [a platformWindowDeactivated: nil checkForAppDeactivation: NO];
        spin(0.3);
        CHECK(![NSApp isActive], "application still active after its only shown window was reported inactive");

        // The window is reported active again.
        [a platformWindowActivated: nil displayIfNeeded: NO];
        spin(0.3);
        CHECK([NSApp isActive], "application not active again");
        CHECK([[[NSWorkspace sharedWorkspace] frontmostApplication] processIdentifier] == me,
              "the application is not the front application after it is active again");
        CHECK([[[NSWorkspace sharedWorkspace] menuBarOwningApplication] processIdentifier] == me,
              "the application does not own the menu bar after it is active again");
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
