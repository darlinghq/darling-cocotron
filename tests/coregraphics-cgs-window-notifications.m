// Copyright (C) 2026 Darling contributors
// SPDX-License-Identifier: GPL-3.0-or-later
//
// CGSRequestNotificationsForWindows(): this process hears of the changes of another process' windows. The function is
// private; the numbers and the data are those of public projects, the errors are Darling's own (see CGSServerSPI.h), and
// nothing of it was checked on macOS. Needs X11. Prints PASS on success.
#import <AppKit/AppKit.h>
#import "test-argument-words.h"
#include <dlfcn.h>
#include <poll.h>
#include <pthread.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

typedef uint32_t ConnectionID, WindowID;
typedef void (*NotifyProc)(uint32_t type, void *data, uint32_t length, void *arg, ConnectionID cid);
extern ConnectionID CGSMainConnectionID(void);
extern CGError CGSRegisterConnectionNotifyProc(ConnectionID, NotifyProc, uint32_t, void *);
static CGError (*removeProc)(ConnectionID, NotifyProc, uint32_t, void *);
static CGError (*request)(ConnectionID, const WindowID *, int);

enum { Closed = 804, Moved = 806, Resized = 807, Reordered = 808, OrderedIn = 815, OrderedOut = 816 };
static const uint32_t types[] = { Closed, Moved, Resized, Reordered, OrderedIn, OrderedOut };

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "ok  " : "FAIL", what);
    failures += !condition;
}

// Two windows; does what a letter on its standard input says to the first one, and answers with the letter.
static int application(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        TestIgnoreArgumentWords();
        [NSApp finishLaunching];
        NSWindow *windows[2];
        for (int i = 0; i < 2; i++) {
            windows[i] = [[NSWindow alloc] initWithContentRect: NSMakeRect(100 + 50 * i, 100 + 50 * i, 300, 200)
                                                     styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                       backing: NSBackingStoreBuffered defer: NO];
            [windows[i] setReleasedWhenClosed: NO];
            [windows[i] makeKeyAndOrderFront: nil];
        }
        uint32_t numbers[2] = { (uint32_t) [windows[0] windowNumber], (uint32_t) [windows[1] windowNumber] };
        write(1, numbers, sizeof(numbers));
        for (;;) {
            NSEvent *event = [NSApp nextEventMatchingMask: NSUIntegerMax untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                                   inMode: NSDefaultRunLoopMode dequeue: YES];
            if (event != nil)
                [NSApp sendEvent: event];
            struct pollfd p = { 0, POLLIN, 0 };
            char letter;
            if (poll(&p, 1, 0) != 1)
                continue;
            if (read(0, &letter, 1) != 1)
                return 0;
            NSRect frame = [windows[0] frame];
            switch (letter) {
                case 'm': [windows[0] setFrameOrigin: NSMakePoint(frame.origin.x + 40, frame.origin.y + 30)]; break;
                case 'M': [windows[1] setFrameOrigin: NSMakePoint(400, 400)]; break;
                case 's': frame.size.width += 60; [windows[0] setFrame: frame display: YES]; break;
                case 'f': [windows[0] orderFront: nil]; break;
                case 'b': [windows[1] orderFront: nil]; break;
                case 'o': [windows[0] orderOut: nil]; break;
                case 'i': [windows[0] orderFront: nil]; break;
            }
            write(1, &letter, 1);
        }
    }
}

static char argument;
static uint32_t watched, other;
static int counts[1000], wrong, offMain;

static void notified(uint32_t type, void *data, uint32_t length, void *arg, ConnectionID cid) {
    if (length != 4 || arg != &argument || cid != CGSMainConnectionID() || type >= 1000 || *(uint32_t *) data != watched)
        wrong++;
    else
        counts[type]++;
    offMain += !pthread_main_np();
}

static void run(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
}

static int input, output;

// Has the other process do it, and says whether exactly the notifications of these types came.
static BOOL gives(char letter, uint32_t type1, uint32_t type2) {
    char answer = 0;
    memset(counts, 0, sizeof(counts));
    write(input, &letter, 1);
    read(output, &answer, 1);
    for (int i = 0; i < 100 && (type1 == 0 || counts[type1] == 0); i++)
        run(0.02);
    run(0.4);
    BOOL result = answer == letter;
    for (int i = 0; i < 6; i++) {
        BOOL expected = types[i] == type1 || types[i] == type2;
        if (types[i] == type2 && type2 != type1)
            continue; // allowed, not required
        if (expected != (counts[types[i]] > 0))
            result = NO;
    }
    if (!result)
        for (int i = 0; i < 6; i++)
            printf("     %u: %d\n", types[i], counts[types[i]]);
    return result;
}

int main(int argc, char **argv) {
    if (argc > 1)
        return application();
    alarm(60);
    @autoreleasepool {
        request = (CGError (*)(ConnectionID, const WindowID *, int)) dlsym(RTLD_DEFAULT, "CGSRequestNotificationsForWindows");
        removeProc = (CGError (*)(ConnectionID, NotifyProc, uint32_t, void *)) dlsym(RTLD_DEFAULT, "CGSRemoveConnectionNotifyProc");
        expect(request != NULL, "the function exists");
        if (request == NULL)
            return 1;

        int in[2], out[2];
        pid_t child = 0;
        char *arguments[] = { argv[0], "child", NULL };
        posix_spawn_file_actions_t actions;
        pipe(in);
        pipe(out);
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_adddup2(&actions, in[0], 0);
        posix_spawn_file_actions_adddup2(&actions, out[1], 1);
        posix_spawn_file_actions_addclose(&actions, in[1]);
        posix_spawn_file_actions_addclose(&actions, out[0]);
        posix_spawn(&child, argv[0], &actions, NULL, arguments, environ);
        close(in[0]);
        close(out[1]);
        input = in[1];
        output = out[0];
        uint32_t numbers[2] = { 0, 0 };
        read(output, numbers, sizeof(numbers));
        watched = numbers[0];
        other = numbers[1];
        run(1.5);

        ConnectionID cid = CGSMainConnectionID();
        for (int i = 0; i < 6; i++)
            CGSRegisterConnectionNotifyProc(cid, notified, types[i], &argument);

        uint32_t unknown = 0x7ffffff0;
        expect(request(cid, &unknown, 1) == kCGErrorIllegalArgument, "a window that does not exist is an error");
        expect(request(cid, NULL, 1) == kCGErrorIllegalArgument, "no list is an error");
        expect(request(cid + 1000, &watched, 1) == kCGErrorInvalidConnection, "an unknown connection is an error");
        expect(gives('m', 0, 0), "nothing before a request");

        expect(request(cid, &watched, 1) == kCGErrorSuccess, "watch the first window");
        run(0.3);
        expect(gives('m', Moved, 0), "it moves");
        expect(gives('M', 0, 0), "the other one moves: nothing");
        expect(gives('s', Resized, Moved), "it gets another size");
        expect(gives('b', 0, 0), "the other one is ordered front: nothing");
        expect(gives('f', Reordered, 0), "it is ordered front");
        expect(gives('o', OrderedOut, 0), "it is ordered out");
        expect(gives('i', OrderedIn, Reordered), "it is ordered in");

        expect(request(cid, &other, 1) == kCGErrorSuccess && gives('m', 0, 0), "a request replaces the one before");
        uint32_t both[2] = { watched, other };
        expect(request(cid, both, 2) == kCGErrorSuccess && gives('m', Moved, 0), "both windows");
        expect(request(cid, &watched, 1) == kCGErrorSuccess, "the first one alone");

        expect(removeProc(cid, notified, Moved, NULL) == kCGErrorIllegalArgument, "removing another registration is an error");
        expect(removeProc(cid, notified, Moved, &argument) == kCGErrorSuccess && gives('m', 0, 0), "a proc that is removed is not called");
        CGSRegisterConnectionNotifyProc(cid, notified, Moved, &argument);

        expect(request(cid, NULL, 0) == kCGErrorSuccess && gives('m', 0, 0), "no window ends the notifications");
        expect(request(cid, &watched, 1) == kCGErrorSuccess, "watch the first window again");
        memset(counts, 0, sizeof(counts));
        close(input); // which ends the other process
        waitpid(child, NULL, 0);
        for (int i = 0; i < 100 && counts[Closed] == 0; i++)
            run(0.02);
        run(0.4);
        expect(counts[Closed] == 1 && counts[Moved] == 0 && counts[Resized] == 0 && counts[Reordered] == 0, "it goes with its process");
        expect(request(cid, &watched, 1) == kCGErrorIllegalArgument, "then it is unknown");
        expect(wrong == 0, "every proc got the window, the length, its argument and the connection");
        expect(offMain == 0, "on the main thread");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
