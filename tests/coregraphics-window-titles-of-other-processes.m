// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// CGWindowListCopyWindowInfo() gives the title of another process's window (kCGWindowName) to a process that may record the
// screen, and leaves it out for one that may not (WWDC 2019, session 701). The program starts itself as a second process
// (argument "child") that shows a window, and changes its title for every byte it reads.
// Needs a display. Not run on macOS: it shows a window.
#import <AppKit/AppKit.h>
#include <signal.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

static int failures;

static void check_that(BOOL condition, const char *what, NSString *got) {
    printf("%s: %s (%s)\n", condition ? "PASS" : "FAIL", what, got != nil ? [got UTF8String] : "none");
    failures += !condition;
}

static NSArray *titles(void) {
    return [NSArray arrayWithObjects: @"first title", [NSString stringWithUTF8String: "Gr\xc3\xb6\xc3\x9f" "e \xe2\x80\x94 \xe6\x97\xa5\xe6\x9c\xac"], nil];
}

static int runChild(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        for (NSString *title in titles()) {
            char next;
            [window setTitle: title];
            [window orderFront: nil];
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
            write(1, "+", 1);
            if (read(0, &next, 1) != 1)
                break;
        }
    }
    return 0;
}

// The title in the entry of the process's window of that size, found = NO without such an entry
static NSString *titleOfWindow(pid_t pid, BOOL *found) {
    NSArray *list = [(NSArray *) CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID) autorelease];
    *found = NO;
    for (NSDictionary *entry in list) {
        CGRect bounds = CGRectNull;
        CGRectMakeWithDictionaryRepresentation((CFDictionaryRef) [entry objectForKey: (id) kCGWindowBounds], &bounds);
        if ([[entry objectForKey: (id) kCGWindowOwnerPID] intValue] != pid || bounds.size.width != 300)
            continue;
        *found = YES;
        return [entry objectForKey: (id) kCGWindowName];
    }
    return nil;
}

int main(int argc, char **argv) {
    if (argc > 1)
        return runChild();
    setbuf(stdout, NULL);
    @autoreleasepool {
        int in[2], out[2];
        pipe(in);
        pipe(out);
        pid_t pid = fork();
        if (pid == 0) {
            dup2(in[0], 0);
            dup2(out[1], 1);
            close(in[1]);
            close(out[0]);
            execl(argv[0], argv[0], "child", (char *) NULL);
            _exit(127);
        }
        close(in[0]);
        close(out[1]);

        // Darling keeps no screen recording permission: it gives the titles also where it cannot capture.
        BOOL allowed = access("/Volumes/SystemRoot/proc", F_OK) == 0 || CGPreflightScreenCaptureAccess();
        printf("titles expected: %d\n", allowed);
        for (NSString *title in titles()) {
            char ready;
            BOOL found = NO;
            if (read(out[0], &ready, 1) != 1) {
                printf("FAIL: the second process has no window\n");
                failures++;
                break;
            }
            NSString *got = titleOfWindow(pid, &found);
            check_that(found, "the other process's window is listed", found ? @"yes" : nil);
            check_that(allowed ? [got isEqual: title] : got == nil, "with its title if the screen may be recorded", got);
            write(in[1], "n", 1);
        }
        kill(pid, SIGKILL);
        waitpid(pid, NULL, 0);
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
