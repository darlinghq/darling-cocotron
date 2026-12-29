// Copyright (C) 2026 Darling contributors
//
// A ScreenCast portal shows every window. Where only that gives a picture of the screen, it is not asked as long as a
// window that is not shared (NSWindowSharingNone) exists, in this process or another one, on the screen or not. Where a
// program can read the screen itself (X11 without Xwayland) it is never asked. A picture that was asked for before such a
// window came is not used when the window has gone again: it can be from the time in between. The other process uses the
// backend that the argument names (DARLING_APPKIT_BACKEND), by default the same one. The test asks no portal and needs none.
// In a 32-bit process on X11 it has to be the first program on the display with a window that is not shared, see
// tests/cg-screen-capture-sharing.m.

#import <Cocoa/Cocoa.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>

extern bool CGSMayAskPortal(uint32_t *unshared); // of CoreGraphics, private
extern bool CGSAllowsPortalCapture(uint32_t unshared); // the same
extern CGImageRef CGSCopyScreenImage(CGRect rect, bool showsCursor); // the same
extern char **environ;

static int failures;
static BOOL readable;

static void expect(const char *what, BOOL expected) {
    uint32_t unshared;
    BOOL allowed = CGSMayAskPortal(&unshared);
    printf("%s: %s\n", what, allowed ? "a portal may be asked" : "no portal");
    if (allowed != (expected && !readable)) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

// The window that has gone can be in a picture that comes now, when the portal was asked before.
static void expectDropped(uint32_t before) {
    BOOL allowed = CGSAllowsPortalCapture(before);
    printf("a picture asked for before that: %s\n", allowed ? "used" : "dropped");
    if (allowed) {
        printf("FAIL: a picture asked for before that\n");
        failures++;
    }
}

static void run(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0)
        @autoreleasepool {
            NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
            if (event)
                [NSApp sendEvent: event];
        }
}

static NSWindow *newWindow(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
        styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    [window orderFrontRegardless];
    return window;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        if (argc == 2 && strcmp(argv[1], "--child") == 0) {
            newWindow().sharingType = NSWindowSharingNone;
            run(60);
            return 0;
        }
        CGImageRef screen = CGSCopyScreenImage(CGRectMake(0, 0, 10, 10), false);
        readable = screen != NULL;
        CGImageRelease(screen);
        printf("the screen can%s be read without a portal\n", readable ? "" : "not");

        NSWindow *window = newWindow();
        run(1);
        expect("a shared window", YES);
        window.sharingType = NSWindowSharingNone;
        run(0.5);
        expect("not shared", NO);
        [window orderOut: nil];
        run(0.5);
        expect("not shared and hidden", NO);
        window.sharingType = NSWindowSharingReadWrite;
        run(0.5);
        expect("shared again", YES);

        uint32_t before = 0;
        CGSMayAskPortal(&before);
        @autoreleasepool {
            NSWindow *brief = newWindow();
            brief.sharingType = NSWindowSharingNone;
            run(0.1);
            [brief close];
            [brief release];
        }
        run(0.5);
        expect("closed", YES);
        expectDropped(before);

        CGSMayAskPortal(&before);
        if (argc == 2)
            setenv("DARLING_APPKIT_BACKEND", argv[1], 1);
        char path[PATH_MAX];
        uint32_t size = sizeof(path);
        pid_t pid;
        _NSGetExecutablePath(path, &size);
        char *arguments[] = { path, "--child", NULL };
        posix_spawn(&pid, path, NULL, NULL, arguments, environ);
        run(3);
        expect("another process's window that is not shared", NO);
        kill(pid, SIGKILL);
        waitpid(pid, NULL, 0);
        run(0.5);
        expect("that process has ended", YES);
        expectDropped(before);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
