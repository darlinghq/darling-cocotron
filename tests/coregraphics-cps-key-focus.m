// Copyright (C) 2026 Darling contributors
// SPDX-License-Identifier: GPL-3.0-or-later
//
// CPSGetKeyFocusProcess() and CPSSetFrontProcessWithOptions() between processes: this one has no window, two applications
// that it starts have. The second one has two windows. The functions are private; the expected results are Darling's own
// (see CoreGraphicsPrivate.h), not observed on macOS. Needs X11 with a window manager. Prints PASS on success.
#import <AppKit/AppKit.h>
#import "test-argument-words.h"
#include <dlfcn.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

typedef struct { uint32_t hi, lo; } PSN;
static int (*getKeyFocus)(PSN *, unsigned char *);
static int (*setFront)(PSN *, uint32_t, uint32_t);
static int (*releaseKeyFocus)(int32_t);
static int (*modifyNotifications)(uint32_t, uint32_t, uint32_t, uint32_t);
enum { AllWindows = 0x100, UserGenerated = 0x200, NoWindows = 0x400 };

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "ok  " : "FAIL", what);
    failures += !condition;
}

// Writes an A whenever it becomes active, which it does when a window of it gets the keyboard focus.
static int application(int windowCount) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        TestIgnoreArgumentWords();
        [[NSNotificationCenter defaultCenter] addObserverForName: NSApplicationDidBecomeActiveNotification object: nil queue: nil
                                                      usingBlock: ^(NSNotification *note) { write(1, "A", 1); }];
        for (int i = 0; i < windowCount; i++) {
            NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100 + 350 * i, 100, 300, 200)
                                                           styleMask: NSWindowStyleMaskTitled
                                                             backing: NSBackingStoreBuffered defer: NO];
            [window makeKeyAndOrderFront: nil];
        }
        [NSApp activateIgnoringOtherApps: YES];
        [NSApp run];
    }
    return 0;
}

static pid_t start(const char *self, const char *windowCount, int *output) {
    int fds[2];
    pid_t pid = 0;
    char *arguments[] = { (char *) self, (char *) windowCount, NULL };
    posix_spawn_file_actions_t actions;

    pipe(fds);
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, fds[1], 1);
    posix_spawn_file_actions_addclose(&actions, fds[0]);
    if (posix_spawn(&pid, self, &actions, NULL, arguments, environ) != 0)
        pid = 0;
    close(fds[1]);
    *output = fds[0];
    return pid;
}

static BOOL gotFocus(int output) {
    struct pollfd p = { output, POLLIN, 0 };
    char byte;
    return poll(&p, 1, 10000) == 1 && read(output, &byte, 1) == 1;
}

// Until it has written nothing for a second: an application that starts asks for the focus more than once.
static void settle(int output) {
    struct pollfd p = { output, POLLIN, 0 };
    char bytes[16];
    while (poll(&p, 1, 1000) == 1 && read(output, bytes, sizeof(bytes)) > 0)
        ;
}

static pid_t keyFocus(void) {
    PSN psn = { 7, 7 };
    unsigned char bytes[8];
    memset(bytes, 0xaa, sizeof(bytes));
    if (getKeyFocus(&psn, bytes) != 0)
        return psn.hi == 7 && psn.lo == 7 && bytes[0] == 0xaa ? 0 : -1;
    // The flag is one byte.
    return psn.hi == 0 && bytes[0] == 0 && bytes[1] == 0xaa ? (pid_t) psn.lo : -1;
}

// The answer has to hold for half a second. While the focus moves between windows the window manager names no window
// for an instant, and until the application that gets it has noticed, no process is known to have the key focus.
static BOOL waitForKeyFocus(pid_t pid) {
    int held = 0;
    for (int i = 0; i < 200 && held < 10; i++) {
        held = keyFocus() == pid ? held + 1 : 0;
        usleep(50000);
    }
    return held == 10;
}

// The process' windows on the screen, front to back.
static NSArray *windowsOf(pid_t pid) {
    NSArray *all = [(NSArray *) CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID) autorelease];
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *info in all)
        if ([[info objectForKey: (id) kCGWindowOwnerPID] intValue] == pid)
            [result addObject: [info objectForKey: (id) kCGWindowNumber]];
    return result;
}

int main(int argc, char **argv) {
    if (argc > 1)
        return application(atoi(argv[1]));
    alarm(60);
    @autoreleasepool {
        getKeyFocus = (int (*)(PSN *, unsigned char *)) dlsym(RTLD_DEFAULT, "CPSGetKeyFocusProcess");
        setFront = (int (*)(PSN *, uint32_t, uint32_t)) dlsym(RTLD_DEFAULT, "CPSSetFrontProcessWithOptions");
        releaseKeyFocus = (int (*)(int32_t)) dlsym(RTLD_DEFAULT, "CPSReleaseKeyFocusWithID");
        modifyNotifications = (int (*)(uint32_t, uint32_t, uint32_t, uint32_t)) dlsym(RTLD_DEFAULT, "CPSModifyConnectionNotifications");
        expect(getKeyFocus && setFront && releaseKeyFocus && modifyNotifications, "the functions exist");
        if (failures)
            return 1;

        int one, two;
        pid_t first = start(argv[0], "1", &one);
        expect(gotFocus(one) && waitForKeyFocus(first), "the first application has the key focus");
        settle(one);
        pid_t second = start(argv[0], "2", &two);
        expect(gotFocus(two) && waitForKeyFocus(second), "the second application took it over");
        settle(one);
        settle(two);

        PSN psn = { 0, (uint32_t) first };
        expect(setFront(&psn, 0, AllWindows) == 0 && gotFocus(one) && waitForKeyFocus(first), "all windows: the first one has it again");

        NSArray *windows = windowsOf(second);
        expect([windows count] == 2, "the second application has two windows");
        uint32_t front = [[windows objectAtIndex: 0] unsignedIntValue], back = [[windows lastObject] unsignedIntValue];
        settle(two);
        psn.lo = (uint32_t) second;

        expect(setFront(&psn, back, UserGenerated) == kCGErrorCannotComplete, "a window that is not the front one is an error");
        expect(setFront(&psn, 0x7ffffff0, UserGenerated) == kCGErrorCannotComplete, "an unknown window is an error");
        expect(setFront(&psn, 0, NoWindows) == kCGErrorNotImplemented, "no windows is not implemented");
        expect(setFront(&psn, 0, AllWindows | 1) == kCGErrorIllegalArgument, "an unknown option is an error");
        expect(setFront(NULL, 0, AllWindows) != 0 && getKeyFocus(NULL, NULL) != 0, "no serial number is an error");
        expect(keyFocus() == first, "after the errors the focus is where it was");

        expect(setFront(&psn, front, UserGenerated) == 0 && gotFocus(two) && waitForKeyFocus(second), "the front window: the second one has it");
        expect([windowsOf(second) isEqual: windows], "its windows keep their order");

        expect(releaseKeyFocus(0) == kCGErrorInvalidOperation && releaseKeyFocus(1) == kCGErrorInvalidOperation, "there is no key focus to release");
        expect(modifyNotifications(CGMainDisplayID(), 1, 0, 0) != 0, "connection notifications are not implemented");

        kill(first, SIGKILL);
        kill(second, SIGKILL);
        waitpid(first, NULL, 0);
        waitpid(second, NULL, 0);
        expect(setFront(&psn, 0, AllWindows) == kCGErrorNoneAvailable, "a process that ended is an error");
        expect(waitForKeyFocus(0), "without them no process has the key focus, and the results are left alone");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
