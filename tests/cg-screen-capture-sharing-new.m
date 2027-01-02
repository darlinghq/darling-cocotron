// Copyright (C) 2026 Darling contributors
//
// A window that is not shared (NSWindowSharingNone) is in no picture of the screen when a window comes over it that has not
// been drawn yet. On X11 such a window starts with what the screen showed there. Another process shows a green window over the
// red one that is not shared, and draws it only 0.15 s later, 20 times: as a new one, as one that was hidden, and as one that
// grows. Pictures are taken as fast as possible meanwhile. The last green window is drawn once, and then its process is
// stopped: it has to be in the pictures. Needs X11 and a screen that can be read; without a compositing window manager the
// windows are asked to draw themselves anyway. A 32-bit process cannot leave a window out: the red one is in its pictures.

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

static void run(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]))
        [NSApp sendEvent: event];
}

static NSWindow *newWindow(NSRect frame, NSColor *color) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame styleMask: NSWindowStyleMaskBorderless
        backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    window.backgroundColor = color;
    window.level = NSScreenSaverWindowLevel;
    return window;
}

static int child(void) {
    NSColor *green = [NSColor colorWithDeviceRed: 0 green: 1 blue: 0 alpha: 1];
    for (int i = 0;; i++) {
        @autoreleasepool {
            NSWindow *window = newWindow(NSMakeRect(90, 90, 220, 220), green);
            [window orderFrontRegardless];
            usleep(150000); // it is not drawn
            run(0.1);
            if (i == 20) {
                raise(SIGSTOP);
                return 0;
            }
            [window orderOut: nil];
            run(0.1);
            [window orderFrontRegardless];
            usleep(150000);
            run(0.1);
            [window setFrame: NSMakeRect(20, 90, 60, 220) display: YES];
            run(0.1);
            [window setFrame: NSMakeRect(20, 90, 290, 220) display: NO];
            usleep(150000);
            run(0.1);
            [window close];
            run(0.1);
            [window release];
        }
    }
}

// How many pure red and green pixels a picture of the screen has. NO when there is none.
static BOOL look(int *red, int *green) {
    CGImageRef image = CGDisplayCreateImage(CGMainDisplayID());
    if (image == NULL)
        return NO;
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
    const uint8_t *p = CFDataGetBytePtr(data), *end = p + CFDataGetLength(data);
    *red = *green = 0;
    for (; p + 3 < end; p += 4) { // blue, green, red
        *red += p[0] == 0 && p[1] == 0 && p[2] == 255;
        *green += p[0] == 0 && p[1] == 255 && p[2] == 0;
    }
    CFRelease(data);
    CGImageRelease(image);
    return YES;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        if (argc == 2 && strcmp(argv[1], "--child") == 0)
            return child();

        int red = 0, green = 0, pictures = 0, withRed = 0, withGreen = 0, missing = 0, status = 0;
        NSWindow *window = newWindow(NSMakeRect(100, 100, 200, 200), [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]);
        [window orderFrontRegardless];
        run(1);
        BOOL shown = look(&red, &green) && red > 0;
        printf("shared: red %d\n", red);
        window.sharingType = NSWindowSharingNone;
        run(1);

        char path[PATH_MAX];
        uint32_t size = sizeof(path);
        _NSGetExecutablePath(path, &size);
        char *arguments[] = { path, "--child", NULL };
        pid_t pid = 0;
        posix_spawn(&pid, path, NULL, NULL, arguments, environ);
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 60];
        while (waitpid(pid, &status, WUNTRACED | WNOHANG) == 0 && [end timeIntervalSinceNow] > 0) {
            @autoreleasepool {
                missing += !look(&red, &green);
                withRed += red > 0;
                withGreen += green > 0;
                pictures++;
                run(0.001);
            }
        }
        run(1);
        BOOL stays = look(&red, &green) && green > 0;
        kill(pid, SIGKILL);
        waitpid(pid, NULL, 0);
        printf("%d pictures: %d missing, %d with red, %d with green; the last green window: %d pixels\n", pictures, missing,
            withRed, withGreen, green);
        BOOL passed = shown && WIFSTOPPED(status) && missing == 0 && withGreen > 0 && stays && (withRed == 0 || !leavesOut);
        printf(passed ? "PASSED\n" : "FAILED\n");
        return !passed;
    }
}
