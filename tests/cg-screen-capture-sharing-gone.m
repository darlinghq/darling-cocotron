// Copyright (C) 2026 Darling contributors
//
// A window that is not shared (NSWindowSharingNone) is in no picture of the screen right after it has gone either, when the
// screen can still show it: a compositing window manager has not drawn yet, or the window below, whose process is stopped
// here, does not draw itself again. The red window is hidden, closed, or goes with its process, many times, while pictures
// are taken as fast as possible, over a small window and over one that fills the screen: a compositing window manager can
// let that one draw on the screen itself. Needs a window system that lets the screen be read. A 32-bit process cannot leave
// a window out: it always gets an image, with whatever the screen shows.

#import <Cocoa/Cocoa.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>

#ifdef __LP64__
static const BOOL leavesOut = YES;
#else
static const BOOL leavesOut = NO;
#endif

extern char **environ;
static char path[PATH_MAX];

static pid_t start(char *role) {
    pid_t pid = 0;
    char *arguments[] = { path, "--child", role, NULL };
    posix_spawn(&pid, path, NULL, NULL, arguments, environ);
    return pid;
}

static void run(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSWindow *newWindow(NSRect frame, NSColor *color) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame styleMask: NSWindowStyleMaskBorderless
        backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    window.backgroundColor = color;
    return window;
}

static int child(const char *role) {
    [NSApplication sharedApplication];
    BOOL fills = strcmp(role, "below, filling the screen") == 0;
    if (fills || strcmp(role, "below") == 0) {
        [newWindow(fills ? [[NSScreen mainScreen] frame] : NSMakeRect(50, 50, 300, 300), [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1]) orderFrontRegardless];
        run(1);
        raise(SIGSTOP);
        return 0;
    }
    if (strcmp(role, "kept") == 0) {
        NSWindow *window = newWindow(NSMakeRect(100, 100, 200, 200), [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]);
        window.sharingType = NSWindowSharingNone;
        window.level = NSScreenSaverWindowLevel;
        [window orderFrontRegardless];
        for (;;)
            run(1);
    }
    for (;;) {
        @autoreleasepool {
            NSWindow *window = newWindow(NSMakeRect(100, 100, 200, 200), [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]);
            if (strcmp(role, "shared") != 0)
                window.sharingType = NSWindowSharingNone;
            window.level = NSScreenSaverWindowLevel;
            [window orderFrontRegardless];
            // The shared window stays longer: a 32-bit process can take more than 60 ms to get one onto a composited
            // screen, and it is only there to show that pictures can have the window.
            run(strcmp(role, "shared") == 0 ? 0.4 : 0.06);
            if (strcmp(role, "ended") == 0)
                raise(SIGKILL);
            if (strcmp(role, "hidden") == 0)
                [window orderOut: nil];
            else
                [window close];
            run(0.04);
            [window release];
        }
    }
}

// How many red pixels a picture of the screen has, -1 when there is none.
static int red(void) {
    CGImageRef image = CGDisplayCreateImage(CGMainDisplayID());
    if (image == NULL)
        return -1;
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
    const uint8_t *p = CFDataGetBytePtr(data), *end = p + CFDataGetLength(data);
    int result = 0;
    for (; p + 3 < end; p += 4)
        result += p[2] == 255 && p[1] == 0 && p[0] == 0;
    CFRelease(data);
    CGImageRelease(image);
    return result;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        uint32_t size = sizeof(path);
        _NSGetExecutablePath(path, &size);
        if (argc == 3)
            return child(argv[2]);
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        int failures = 0;
        char *roles[] = { "shared", "hidden", "closed", "ended" };
        for (int k = 0; k < 8; k++) {
            int i = k / 2; // the shared window first, which shows that the pictures would have it
            BOOL restarts = strcmp(roles[i], "ended") == 0;
            char *under = k % 2 == 0 ? "below" : "below, filling the screen";
            pid_t below = start(under);
            sleep(3);
            pid_t window = start(roles[i]);
            sleep(2);
            int pictures = 0, showing = 0, none = 0;
            // Six seconds of windows that come and go, and five after the last of them
            CFAbsoluteTime begin = CFAbsoluteTimeGetCurrent(), now;
            BOOL last = NO;
            while ((now = CFAbsoluteTimeGetCurrent()) < begin + 11) {
                @autoreleasepool {
                    if (!last && now > begin + 6) {
                        last = YES;
                        kill(window, SIGKILL);
                        waitpid(window, NULL, 0);
                    } else if (!last && restarts && waitpid(window, NULL, WNOHANG) == window)
                        window = start(roles[i]);
                    int pixels = red();
                    pictures++;
                    none += pixels < 0;
                    showing += pixels > 0;
                }
            }
            kill(below, SIGKILL);
            waitpid(below, NULL, 0);
            printf("%s, the other window %s: %d pictures, %d with the window, %d times none\n", roles[i], under, pictures, showing, none);
            // The window that is shared shows that the pictures would have it.
            if (i == 0 ? showing == 0 : (leavesOut ? showing > 0 : none > 0) || pictures == 0) {
                printf("FAIL: %s\n", roles[i]);
                failures++;
            }
        }
        // While the window that is not shared is shown, no picture has it, or in a 32-bit process every one.
        pid_t kept = start("kept");
        sleep(3);
        int pictures = 0, showing = 0;
        for (CFAbsoluteTime begin = CFAbsoluteTimeGetCurrent(); CFAbsoluteTimeGetCurrent() < begin + 3; pictures++) {
            @autoreleasepool {
                showing += red() > 0;
            }
        }
        kill(kept, SIGKILL);
        waitpid(kept, NULL, 0);
        printf("kept on the screen: %d pictures, %d with the window\n", pictures, showing);
        if (pictures == 0 || showing != (leavesOut ? 0 : pictures)) {
            printf("FAIL: kept\n");
            failures++;
        }
        printf(failures ? "FAILED\n" : "PASSED\n");
        return failures != 0;
    }
}
