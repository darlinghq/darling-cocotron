// Copyright (C) 2026 Lubos Dolezel
//
// -[NSRunningApplication activateWithOptions:] for an application whose window has the input focus already, while another
// application is the front one: it has activated itself and has no window that the focus could move to. The program is
// that one, first as an accessory, then as a regular application; a child process has the window.
// Needs a display with a window manager that focuses new windows (X11), or a Wayland compositor that does.
#import <AppKit/AppKit.h>
#include <CoreGraphics/CGSNativeConnection.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int failures;

static void check_that(BOOL condition, const char *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
    failures += !condition;
}

static void pump(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

static pid_t front(void) { return [[[NSWorkspace sharedWorkspace] frontmostApplication] processIdentifier]; }
static pid_t menuBarOwner(void) { return [[[NSWorkspace sharedWorkspace] menuBarOwningApplication] processIdentifier]; }

static BOOL waitForFront(pid_t pid, double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while (front() != pid && [end timeIntervalSinceNow] > 0)
        pump(0.1);
    pump(0.5);
    return front() == pid;
}

static NSWindow *showWindow(NSRect frame) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
    [window setTitle: @"activate-focused-application"];
    [window makeKeyAndOrderFront: nil];
    return window;
}

static int runChild(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        showWindow(NSMakeRect(100, 100, 300, 200));
        [NSApp activateIgnoringOtherApps: YES];
        pump(120);
    }
    return 0;
}

// The application is in front without a window of it having the focus, then activates the child.
static void activateBoth(NSRunningApplication *child, pid_t owner, const char *policy) {
    pid_t me = getpid(), other = [child processIdentifier];

    printf("%s application:\n", policy);
    [NSApp activateIgnoringOtherApps: YES];
    check_that(waitForFront(me, 3) && [NSApp isActive], "an application without a key window can activate itself");
    check_that(menuBarOwner() == owner, "only a regular one takes the menu bar");
    check_that([child activateWithOptions: NSApplicationActivateIgnoringOtherApps], "it can activate the other application");
    check_that(waitForFront(other, 5), "which is in front then");
    check_that(![NSApp isActive], "and the first one is not active any more");
    check_that([child isActive], "but the other one is");
    check_that(menuBarOwner() == other, "and has the menu bar");
}

int main(int argc, char **argv) {
    if (argc > 1)
        return runChild();
    @autoreleasepool {
        setbuf(stdout, NULL);
        pid_t pid = fork();
        if (pid == 0) {
            execl(argv[0], argv[0], "child", (char *) NULL);
            _exit(127);
        }
        // CoreGraphics is asked without an application object of this process, which would be launched already.
        extern int _CGSGetFrontProcess(pid_t *);
        pid_t now = 0;
        for (int i = 0; i < 100 && (_CGSGetFrontProcess(&now) != 0 || now != pid); i++)
            usleep(100000);
        usleep(1000000);
        if (now != pid) {
            printf("SKIP: the window of the other application did not get the focus\n");
            kill(pid, SIGKILL);
            return 0;
        }

        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        pump(1);
        NSRunningApplication *child = [NSRunningApplication runningApplicationWithProcessIdentifier: pid];

        activateBoth(child, pid, "accessory");
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        activateBoth(child, getpid(), "regular");

        // With a window for the focus, which the window system moves then. A Wayland compositor refuses that without input
        // of the user.
        if (_CGSNativeConnectionKind() == CGSNativeConnectionKindX11) {
            [NSApp activateIgnoringOtherApps: YES];
            NSWindow *window = showWindow(NSMakeRect(500, 100, 200, 100));
            check_that(waitForFront(getpid(), 5) && [window isKeyWindow], "an application with a window can activate itself");
            check_that([child activateWithOptions: NSApplicationActivateIgnoringOtherApps] && waitForFront(pid, 5),
                       "and the other application");
            check_that(![NSApp isActive], "and the first one is not active any more");
        }

        kill(pid, SIGKILL);
        waitpid(pid, NULL, 0);
        check_that(![child activateWithOptions: NSApplicationActivateIgnoringOtherApps], "one that ended is not activated");
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
