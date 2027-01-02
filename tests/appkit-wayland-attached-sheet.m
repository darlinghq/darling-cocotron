// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A sheet that fits in its window is attached to it on Wayland and has no frame of its own, also when the window
// draws its frame itself: a sheet has no title bar on macOS. Needs a compositor that lets a client place no toplevel
// (DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY). Prints PASS or FAIL lines.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>

static int failures;

static void expect(const char *what, BOOL ok) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void spin(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

static void *ivarOf(NSWindow *window, const char *name) {
    id platform = [window performSelector: @selector(platformWindow)];
    Ivar ivar = class_getInstanceVariable([platform class], name);
    return ivar != NULL ? (char *) platform + ivar_getOffset(ivar) : NULL;
}

static NSWindow *makeWindow(NSRect rect, NSWindowStyleMask mask) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: rect styleMask: mask
                                                     backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    return window;
}

int main(void) {
    @autoreleasepool {
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
            puts("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY");
            return 77;
        }
        alarm(60);
        [NSApplication sharedApplication];
        [NSApp finishLaunching];

        NSWindow *window = makeWindow(NSMakeRect(100, 100, 600, 400),
                                      NSWindowStyleMaskTitled | NSWindowStyleMaskClosable);
        [window makeKeyAndOrderFront: nil];
        spin(1);

        NSWindow *sheet = makeWindow(NSMakeRect(0, 0, 300, 160), NSWindowStyleMaskTitled);
        [window beginSheet: sheet completionHandler: ^(NSModalResponse code) {}];
        spin(1.5);

        id *owner = ivarOf(sheet, "_subsurfaceOwner");
        BOOL *decorated = ivarOf(sheet, "_clientDecorated");
        expect("the window system window was found", owner != NULL && decorated != NULL);
        if (failures == 0) {
            expect("the sheet is attached to its window",
                   *owner == [window performSelector: @selector(platformWindow)]);
            expect("the attached sheet has no frame of its own", !*decorated);
        }
        [window endSheet: sheet];
        spin(0.5);
    }
    printf("SUMMARY failures=%d\n", failures);
    return failures != 0;
}
