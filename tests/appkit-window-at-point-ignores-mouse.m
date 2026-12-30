// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics
// Copyright (C) 2026 Darling contributors
//
// +[NSWindow windowNumberAtPoint:belowWindowWithWindowNumber:] names the frontmost window that a press of the mouse at the
// point would hit, so not one that ignores the mouse (-[NSWindow ignoresMouseEvents]), of this process or of another one.
// The program starts itself as the second process. Needs an X server with a window manager or a Wayland compositor, and no
// other windows at the place of the test. That the press itself goes the same way is checked by
// tests/appkit-window-ignores-mouse-wayland.m. Not run on macOS: it shows windows.
#import <AppKit/AppKit.h>
#include <CoreGraphics/CoreGraphics.h>
#include <mach-o/dyld.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
static int failures;

#define CHECK(cond, what) \
    do { \
        BOOL ok_ = (cond); \
        printf("%s: %s\n", ok_ ? "PASS" : "FAIL", what); \
        failures += !ok_; \
    } while (0)

static void run(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
        [NSApp sendEvent: event];
}

static NSWindow *makeWindow(BOOL ignoresMouse) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 240, 180)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setIgnoresMouseEvents: ignoresMouse];
    [window orderFrontRegardless];
    run(0.5);
    return window;
}

static NSInteger below(NSWindow *bound) {
    return [NSWindow windowNumberAtPoint: NSMakePoint(320, 290) belowWindowWithWindowNumber: bound != nil ? [bound windowNumber] : 0];
}

static NSInteger front(void) {
    return below(nil);
}

static BOOL listed(NSInteger number) {
    NSArray *list = [(NSArray *) CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID) autorelease];
    for (NSDictionary *window in list)
        if ([[window objectForKey: (id) kCGWindowNumber] integerValue] == number)
            return YES;
    return NO;
}

// The second process: a window at the same place, which ignores the mouse (i) or takes it (t) as told.
static int child(void) {
    NSWindow *window = makeWindow(NO);
    char command;
    do {
        printf("%ld\n", (long) [window windowNumber]);
        fflush(stdout);
        if (read(STDIN_FILENO, &command, 1) != 1)
            break;
        [window setIgnoresMouseEvents: command == 'i'];
        run(0.3);
    } while (command != 'q');
    return 0;
}

int main(int argc, char **argv) {
    [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    if (argc > 1 && strcmp(argv[1], "child") == 0)
        return child();
    setvbuf(stdout, NULL, _IOLBF, 0);
    alarm(60);

    CHECK(front() == 0, "there is no window at the point before the test");
    NSWindow *one = makeWindow(NO);
    CHECK(front() == [one windowNumber], "a window that takes the mouse is found");
    [one setIgnoresMouseEvents: YES];
    CHECK(front() == 0, "it is not found any more, at once, when it ignores the mouse");
    CHECK(listed([one windowNumber]), "it is still in the list of the windows on the screen");
    [one setIgnoresMouseEvents: NO];
    CHECK(front() == [one windowNumber], "it is found again when it stops to ignore the mouse");

    // Which of two windows is in front is for the window system to say.
    NSWindow *two = makeWindow(NO);
    NSWindow *upper = front() == [two windowNumber] ? two : one, *lower = upper == two ? one : two;
    CHECK(front() == [upper windowNumber] && below(upper) == [lower windowNumber], "one of two windows is in front of the other");
    [upper setIgnoresMouseEvents: YES];
    CHECK(front() == [lower windowNumber], "the window below one that ignores the mouse is found");
    CHECK(below(upper) == [lower windowNumber], "a window that ignores the mouse can be the one to search below");
    CHECK(below(lower) == 0, "nothing is below the lower window");
    [lower setIgnoresMouseEvents: YES];
    CHECK(front() == 0, "none is found when both ignore the mouse");
    [upper setIgnoresMouseEvents: NO];
    CHECK(front() == [upper windowNumber] && below(upper) == 0, "a lower window that ignores the mouse is passed over too");
    [upper orderOut: nil];
    run(0.3);
    CHECK(front() == 0, "a window that is ordered out is not found");
    [upper setIgnoresMouseEvents: YES];
    [upper orderFrontRegardless];
    run(0.3);
    CHECK(front() == 0, "nor one that was told to ignore the mouse while it was ordered out");
    [upper orderOut: nil];
    [lower orderOut: nil];
    makeWindow(YES);
    CHECK(front() == 0, "nor one that ignored the mouse before it was first shown");

    NSWindow *titled = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 240, 180)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskMiniaturizable
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [titled setReleasedWhenClosed: NO];
    [titled makeKeyAndOrderFront: nil];
    run(0.5);
    CHECK(front() == [titled windowNumber], "a window with a title bar is found");
    [titled miniaturize: nil];
    run(1);
    // Some Wayland compositors have no minimising: there the window stays on the screen, and a press still hits it.
    if (getenv("WAYLAND_DISPLAY") != NULL && ![titled isMiniaturized])
        CHECK(front() == [titled windowNumber], "a window that the compositor does not minimise is still found");
    else
        CHECK([titled isMiniaturized] && front() == 0, "but not when it is minimised");
    [titled close];
    run(0.3);

    // The window of another process
    char path[4096], line[32];
    uint32_t size = sizeof(path);
    int toChild[2], fromChild[2], status;
    pid_t pid = 0;
    if (_NSGetExecutablePath(path, &size) != 0 || pipe(toChild) != 0 || pipe(fromChild) != 0)
        return 2;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, toChild[0], STDIN_FILENO);
    posix_spawn_file_actions_adddup2(&actions, fromChild[1], STDOUT_FILENO);
    char *arguments[] = {path, "child", NULL};
    if (posix_spawn(&pid, path, &actions, NULL, arguments, environ) != 0)
        return 2;
    FILE *answers = fdopen(fromChild[0], "r");
#define TELL(command) (write(toChild[1], command, 1) == 1 && fgets(line, sizeof(line), answers) != NULL)
    NSInteger other = fgets(line, sizeof(line), answers) != NULL ? atol(line) : 0;
    CHECK(other != 0 && front() == other, "the window of another process is found, also below one of ours that ignores the mouse");
    CHECK(TELL("i") && listed(other) && front() == 0, "but not when it ignores the mouse");
    CHECK(TELL("t") && front() == other, "and again when it does not");
    write(toChild[1], "q", 1);
    waitpid(pid, &status, 0);

    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
