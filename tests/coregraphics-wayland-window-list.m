// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// CGWindowListCopyWindowInfo() and its siblings list the windows of every process, also where the window system shows a
// client only its own (Wayland: needs a session, WAYLAND_DISPLAY and DARLING_APPKIT_BACKEND=wayland; it also runs on X11,
// where the list always had them). The program starts itself as a second process that has windows and changes them on
// request, and compares what it lists of them with what their owner lists. The windows of a process that was killed are
// gone at once, before anybody waits for it.
//
// The titles of another process's windows are given only to a process that may record the screen (WWDC 2019, session 701).
// Not run on macOS: it shows windows.
#import <AppKit/AppKit.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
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

// The windows of a process in the order of the list. AppKit's own, such as the tool tip of a long title under the pointer,
// have another layer than the windows made here.
static NSString *windowsOf(pid_t pid, BOOL titles) {
    NSMutableString *result = [NSMutableString string];
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID);
    for (NSDictionary *entry in (NSArray *) list) {
        CGRect bounds = CGRectNull;
        if ([[entry objectForKey: (id) kCGWindowOwnerPID] intValue] != pid ||
            [[entry objectForKey: (id) kCGWindowLayer] intValue] != kCGNormalWindowLevel)
            continue;
        CGRectMakeWithDictionaryRepresentation((CFDictionaryRef) [entry objectForKey: (id) kCGWindowBounds], &bounds);
        [result appendFormat: @"%@ [%@] at %g,%g size %g x %g layer %@ alpha %.3f shown %@ store %@ memory %@", [entry objectForKey: (id) kCGWindowNumber],
                              [entry objectForKey: (id) kCGWindowOwnerName], bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height,
                              [entry objectForKey: (id) kCGWindowLayer], [[entry objectForKey: (id) kCGWindowAlpha] doubleValue],
                              [entry objectForKey: (id) kCGWindowIsOnscreen], [entry objectForKey: (id) kCGWindowStoreType],
                              [entry objectForKey: (id) kCGWindowMemoryUsage]];
        NSString *title = [entry objectForKey: (id) kCGWindowName];
        if (titles && [title length] > 0)
            [result appendFormat: @" title '%@'", title];
        [result appendString: @"; "];
    }
    if (list != NULL)
        CFRelease(list);
    return result;
}

static void spin(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    do {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    } while ([end timeIntervalSinceNow] > 0);
}

static NSWindow *newWindow(NSRect frame, NSString *title) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setTitle: title];
    [window windowNumber]; // the window server's window is there from now on
    return window;
}

// The owner: does what each line of its input says, and answers with its own list of its windows.
static int owner(void) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    NSWindow *first = newWindow(NSMakeRect(120, 200, 300, 200), @"First ä€ window");
    NSWindow *second = newWindow(NSMakeRect(400.5, 100, 200, 100), @"Second");
    NSWindow *unshown = newWindow(NSMakeRect(10, 10, 50, 50), @"");
    fcntl(0, F_SETFL, O_NONBLOCK);
    char line[64];
    for (;;) @autoreleasepool {
        ssize_t got = read(0, line, sizeof(line) - 1);
        if (got == 0)
            return 0;
        if (got < 0) {
            spin(0.02);
            continue;
        }
        line[got] = '\0';
        if (strcmp(line, "active") == 0) {
            printf("%d\n", [NSApp isActive]);
            fflush(stdout);
            continue;
        }
        if (strcmp(line, "show") == 0) {
            [second makeKeyAndOrderFront: nil];
            [first makeKeyAndOrderFront: nil];
        } else if (strcmp(line, "change") == 0) {
            [second setAlphaValue: 0.5];
            [second setTitle: [@"" stringByPaddingToLength: 1000 withString: @"€" startingAtIndex: 0]];
            [first setFrame: NSMakeRect(222, 111, 345, 234) display: YES];
        } else if (strcmp(line, "reorder") == 0) {
            [second orderFront: nil];
        } else if (strcmp(line, "hide") == 0) {
            [first orderOut: nil];
        } else if (strcmp(line, "late") == 0) {
            [unshown orderFront: nil];
        } else if (strcmp(line, "close") == 0) {
            [first close];
            [first release];
            first = nil;
        } else if (strcmp(line, "spawn") == 0) {
            // A process that is started and ends has the owner's files, and takes nothing with it.
            pid_t other;
            char *args[] = {"/usr/bin/true", NULL};
            if (posix_spawn(&other, args[0], NULL, NULL, args, environ) == 0)
                waitpid(other, NULL, 0);
            if ((other = fork()) == 0)
                _exit(0);
            waitpid(other, NULL, 0);
        }
        spin(0.3);
        const char *answer = [windowsOf(getpid(), NO) UTF8String];
        printf("%s\n", answer);
        fflush(stdout);
    }
}

typedef struct {
    pid_t pid;
    int to;
    FILE *from;
} Owner;

static Owner startOwner(void) {
    Owner result = {0};
    char path[4096];
    uint32_t size = sizeof(path);
    int in[2], out[2];
    if (_NSGetExecutablePath(path, &size) != 0 || pipe(in) != 0 || pipe(out) != 0)
        return result;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, in[0], 0);
    posix_spawn_file_actions_adddup2(&actions, out[1], 1);
    for (int i = 0; i < 2; i++) {
        posix_spawn_file_actions_addclose(&actions, in[i]);
        posix_spawn_file_actions_addclose(&actions, out[i]);
    }
    char *args[] = {path, "owner", NULL};
    if (posix_spawn(&result.pid, path, &actions, NULL, args, environ) != 0)
        result.pid = 0;
    posix_spawn_file_actions_destroy(&actions);
    close(in[0]);
    close(out[1]);
    result.to = in[1];
    result.from = fdopen(out[0], "r");
    return result;
}

static NSString *ask(Owner *owner, const char *what) {
    char line[8192];
    write(owner->to, what, strlen(what));
    if (fgets(line, sizeof(line), owner->from) == NULL)
        return @"no answer";
    line[strcspn(line, "\n")] = '\0';
    return [NSString stringWithUTF8String: line];
}

// Whether both list the same now. The compositor may still answer the last change, so the owner is asked again for a while.
static BOOL listsMatch(Owner *owner, const char *command, NSUInteger count) {
    NSString *theirs = ask(owner, command), *ours = nil;
    for (int i = 0; i < 5; i++) {
        ours = windowsOf(owner->pid, NO);
        if ([ours isEqualToString: theirs] && [[ours componentsSeparatedByString: @"; "] count] == count + 1)
            return YES;
        theirs = ask(owner, "again");
    }
    printf("  owner lists: %s\n  this process: %s\n", [theirs UTF8String], [ours UTF8String]);
    return NO;
}

static NSDictionary *firstWindowOf(pid_t pid) {
    NSArray *list = [(NSArray *) CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID) autorelease];
    for (NSDictionary *entry in list)
        if ([[entry objectForKey: (id) kCGWindowOwnerPID] intValue] == pid)
            return entry;
    return nil;
}

// Overwrites the list in the file the processes share while their owner holds its entries: nothing a program lists
// may end it or keep it.
static void damageList(Owner *owner) {
    int fd = open("/var/run/.cgs-window-id", O_RDWR);
    struct stat st;
    if (fd < 0 || fstat(fd, &st) != 0 || st.st_size <= 4096) {
        CHECK(0, "the processes share a list");
        return;
    }
    size_t size = (size_t) st.st_size;
    unsigned char *bytes = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    unsigned char *kept = malloc(size);
    memcpy(kept, bytes, size);
    srandom(1);
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    for (int round = 0; round < 300; round++) {
        // Everything the same value, everything random, and a few random bytes in a good list.
        memcpy(bytes + 4096, kept + 4096, size - 4096);
        if (round % 3 == 0)
            memset(bytes + 4096, round, size - 4096);
        else if (round % 3 == 1)
            for (size_t i = 4096; i < size; i++)
                bytes[i] = (unsigned char) random();
        else
            for (int i = 0; i < 400; i++)
                bytes[4096 + 4096 + random() % 2048] = (unsigned char) random();
        @autoreleasepool {
            CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID);
            for (NSDictionary *entry in (NSArray *) list)
                [entry description];
            CFRelease(list);
        }
    }
    printf("  300 damaged lists in %.0f ms\n", (CFAbsoluteTimeGetCurrent() - start) * 1000);
    memcpy(bytes + 4096, kept + 4096, size - 4096);
    munmap(bytes, size);
    free(kept);
    close(fd);
    CHECK(listsMatch(owner, "again", 2), "a damaged list ends no process");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "owner") == 0)
            return owner();

        Owner child = startOwner();
        CHECK(child.pid != 0 && listsMatch(&child, "again", 3), "the windows of another process are listed before they are shown");
        CHECK(listsMatch(&child, "show", 3), "shown windows, in the order of their owner");
        NSDictionary *entry = firstWindowOf(child.pid);
        // Darling keeps no screen recording permission: it gives the titles also where it cannot capture.
        BOOL titles = access("/Volumes/SystemRoot/proc", F_OK) == 0 || CGPreflightScreenCaptureAccess();
        printf("  titles expected %d, title %s\n", titles, [[[entry objectForKey: (id) kCGWindowName] description] UTF8String]);
        if (getenv("WAYLAND_DISPLAY") == NULL)
            printf("SKIP: on X11 no title of another process is listed\n");
        else
            CHECK(entry != nil && (titles ? [[entry objectForKey: (id) kCGWindowName] isEqual: @"First ä€ window"]
                                          : [entry objectForKey: (id) kCGWindowName] == nil),
                  "the title is given to a process that may record the screen only");
        CHECK(listsMatch(&child, "change", 3), "a moved and resized window, and another opacity");
        CHECK(listsMatch(&child, "reorder", 3), "the other window in front");
        CHECK(listsMatch(&child, "hide", 3), "a hidden window");

        CGWindowID number = [[firstWindowOf(child.pid) objectForKey: (id) kCGWindowNumber] unsignedIntValue];
        const void *numbers[] = {(const void *) (uintptr_t) number};
        CFArrayRef array = CFArrayCreate(NULL, numbers, 1, NULL);
        NSArray *described = [(NSArray *) CGWindowListCreateDescriptionFromArray(array) autorelease];
        CFArrayRef created = CGWindowListCreate(kCGWindowListOptionIncludingWindow, number);
        CHECK(number != 0 && [described count] == 1 && created != NULL && CFArrayGetCount(created) == 1 &&
                      CFArrayGetValueAtIndex(created, 0) == numbers[0],
              "CGWindowListCreate() and CGWindowListCreateDescriptionFromArray() know the window");

        CHECK(listsMatch(&child, "close", 2), "a closed window is gone");
        CHECK(listsMatch(&child, "spawn", 2), "the owner's own children change nothing");

        Owner other = startOwner();
        CHECK(listsMatch(&other, "show", 3) && listsMatch(&child, "again", 2), "a third process next to it");
        // The third process has the focus now. On Wayland a window that an inactive application orders in is not mapped until
        // the application is active; it is on screen in the list of its owner, and so in that of every process.
        BOOL inactive = [ask(&child, "active") isEqualToString: @"0"];
        CHECK((inactive || getenv("WAYLAND_DISPLAY") == NULL) && listsMatch(&child, "late", 2) &&
                      [windowsOf(child.pid, NO) rangeOfString: @"size 50 x 50 layer 0 alpha 1.000 shown 1"].length != 0,
              "a window that waits for the activation of its application is on screen");
        kill(other.pid, SIGKILL);
        fgetc(other.from); // the pipe ends with the process
        usleep(100000);
        CHECK([windowsOf(other.pid, NO) length] == 0, "a killed process has no windows, before it is waited for");
        waitpid(other.pid, NULL, 0);
        CHECK(listsMatch(&child, "again", 2), "the others keep theirs");

        damageList(&child);
        kill(child.pid, SIGKILL);
        waitpid(child.pid, NULL, 0);
        CHECK([windowsOf(child.pid, NO) length] == 0, "nor has any other");
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILURES: %d\n", failures);
    return failures != 0;
}
