// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// -[NSWindow sharingType] is what every process's window list says of the window in kCGWindowSharingState, so that a
// program that captures windows leaves those alone that must not be read. A process that may not record the screen is not
// told the state of other processes' windows (WWDC 2019, session 701): macOS lists them as not shared.
//
// The program starts itself as a second process and lists its windows. No window is shown, except for the last part, which
// is for Darling only. The first parts pass on macOS 26.7.3. There the getter answers 0 after every change of a window that
// has a window device, whatever was set and published; that is not what the property is documented to do, and not tested.
#import <AppKit/AppKit.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
static int failures;
#define CHECK(cond, what)                                                      \
    do {                                                                       \
        if (cond)                                                              \
            printf("PASS: %s\n", what);                                        \
        else {                                                                 \
            printf("FAIL: %s (line %d)\n", what, __LINE__);                    \
            failures++;                                                        \
        }                                                                      \
    } while (0)

static NSWindow *newWindow(BOOL defer) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 100, 100) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: defer];
    [window setReleasedWhenClosed: NO];
    return window;
}

// kCGWindowSharingState of a window, -1 when the window is not listed.
static int listedState(NSInteger number) {
    int result = -1;
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID);
    for (NSDictionary *entry in (NSArray *) list) {
        if ([[entry objectForKey: (id) kCGWindowNumber] integerValue] == number)
            result = [[entry objectForKey: (id) kCGWindowSharingState] intValue];
    }
    if (list != NULL)
        CFRelease(list);
    return result;
}

// The second process: a window of each kind and one that nothing is set of.
static int owner(void) {
    NSInteger numbers[4];
    for (NSUInteger i = 0; i < 4; i++) {
        NSWindow *window = newWindow(NO);
        if (i < 3)
            [window setSharingType: i];
        numbers[i] = [window windowNumber];
    }
    printf("%ld %ld %ld %ld\n", (long) numbers[0], (long) numbers[1], (long) numbers[2], (long) numbers[3]);
    fflush(stdout);
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 30]];
    return 0;
}

static void checkOtherProcess(void) {
    char path[4096], line[256] = "";
    uint32_t size = sizeof(path);
    int out[2];
    pid_t child = 0;
    long numbers[4] = {0};

    if (_NSGetExecutablePath(path, &size) != 0 || pipe(out) != 0)
        return;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, out[1], 1);
    posix_spawn_file_actions_addclose(&actions, out[0]);
    char *args[] = {path, "owner", NULL};
    posix_spawn(&child, path, &actions, NULL, args, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(out[1]);
    FILE *from = fdopen(out[0], "r");
    fgets(line, sizeof(line), from);
    CHECK(sscanf(line, "%ld %ld %ld %ld", &numbers[0], &numbers[1], &numbers[2], &numbers[3]) == 4, "the second process has windows");

    // Darling keeps no screen recording permission: it gives the sharing state also where it cannot capture.
    BOOL allowed = access("/Volumes/SystemRoot/proc", F_OK) == 0 || CGPreflightScreenCaptureAccess();
    int states[4];
    for (int i = 0; i < 4; i++)
        states[i] = listedState(numbers[i]);
    printf("  screen capture access %d, states of the other process's windows %d %d %d %d\n", allowed, states[0], states[1], states[2], states[3]);
    CHECK(states[0] == kCGWindowSharingNone, "another process sees that a window must not be read");
    CHECK(states[1] == (allowed ? kCGWindowSharingReadOnly : kCGWindowSharingNone) &&
                  states[2] == (allowed ? kCGWindowSharingReadWrite : kCGWindowSharingNone) && states[3] == states[1],
          "and that the others can be, when it may record the screen");
    if (child > 0) {
        kill(child, SIGKILL);
        waitpid(child, NULL, 0);
    }
    fclose(from);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyProhibited];
        if (argc > 1 && strcmp(argv[1], "owner") == 0)
            return owner();

        NSWindow *window = newWindow(NO);
        CHECK([window sharingType] == NSWindowSharingReadOnly, "a new window can be read");
        CHECK(listedState([window windowNumber]) == kCGWindowSharingReadOnly, "and is listed so");
        for (NSUInteger bad = 3; bad < 8; bad += 4) {
            BOOL raised = NO;
            @try {
                [window setSharingType: bad];
            } @catch (NSException *exception) {
                raised = YES;
            }
            CHECK(raised && [window sharingType] == NSWindowSharingReadOnly && listedState([window windowNumber]) == kCGWindowSharingReadOnly,
                  "another value raises an exception and changes nothing");
        }
        [window setSharingType: NSWindowSharingNone];
        CHECK([window sharingType] == NSWindowSharingNone && listedState([window windowNumber]) == kCGWindowSharingNone, "a window that must not be read");
        window = newWindow(NO);
        [window setSharingType: NSWindowSharingReadWrite];
        CHECK(listedState([window windowNumber]) == kCGWindowSharingReadWrite, "a window that can be read and written");
        [window setSharingType: NSWindowSharingReadOnly];
        CHECK(listedState([window windowNumber]) == kCGWindowSharingReadOnly, "a window that can only be read again");
        window = newWindow(YES);
        CHECK([window sharingType] == NSWindowSharingReadOnly, "a new window without a window device");
        [window setSharingType: NSWindowSharingNone];
        CHECK([window sharingType] == NSWindowSharingNone, "keeps what is set");
        checkOtherProcess();

        if (access("/Volumes/SystemRoot/proc", F_OK) == 0) {
            // The window device made later, and one that is made again for another visual, have the state too.
            [window setOpaque: NO];
            [window setBackgroundColor: [NSColor clearColor]];
            [window orderFront: nil];
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
            CHECK([window windowNumber] > 0 && listedState([window windowNumber]) == kCGWindowSharingNone, "it is listed so once it is shown");
        }
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILURES: %d\n", failures);
    return failures != 0;
}
