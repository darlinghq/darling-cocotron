// Copyright (C) 2026 Lubos Dolezel
//
// What a window that is not shared (NSWindowSharingNone) leaves behind: after its process is killed, or after it is
// shared again, pictures of the screen are as before, with another window in each. With CG_TEST_COMPOSITOR=1 (there is
// a compositing window manager) that window shows OpenGL content drawn only once, which pictures must keep. Without it
// the window is a plain one, as without such a manager it has to draw again, which an OpenGL view does not hear of.
// Needs X11 and a screen that can be read. A 32-bit process cannot leave a window out: it shows in its pictures while
// it exists.

#import <Cocoa/Cocoa.h>
#import <OpenGL/gl.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>

#ifdef __LP64__
static const BOOL leavesOut = YES;
#else
static const BOOL leavesOut = NO;
#endif

extern char **environ;
static int failures;

@interface GreenView : NSOpenGLView {
    BOOL _drawn;
}
@end

@implementation GreenView
- (void) drawRect: (NSRect) rect {
    if (_drawn)
        return;
    _drawn = YES;
    [[self openGLContext] makeCurrentContext];
    glClearColor(0, 1, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [[self openGLContext] flushBuffer];
}
@end

static void run(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]))
        [NSApp sendEvent: event];
}

static NSWindow *newWindow(CGFloat x, NSColor *color) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(x, 100, 120, 120)
        styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    window.backgroundColor = color;
    window.level = NSScreenSaverWindowLevel;
    return window;
}

// How many pure pixels of the color (0 red, 1 green, 2 blue) a picture of the screen has, -1 when there is none
static int count(int color) {
    CGImageRef image = CGDisplayCreateImage(CGMainDisplayID());
    if (image == NULL)
        return -1;
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
    const uint8_t *p = CFDataGetBytePtr(data), *end = p + CFDataGetLength(data);
    int result = 0;
    for (; p + 3 < end; p += 4) // blue, green, red
        result += p[2 - color] == 255 && p[(3 - color) % 3] == 0 && p[(4 - color) % 3] == 0;
    CFRelease(data);
    CGImageRelease(image);
    return result;
}

static void check(const char *what, BOOL red, BOOL blue) {
    BOOL r = NO, g = NO, b = NO;
    // A window system takes its time to show a change.
    for (int i = 0; i < 40; i++) {
        @autoreleasepool {
            r = count(0) > 0;
            g = count(1) > 0;
            b = count(2) > 0;
        }
        if (r == red && g && b == blue)
            break;
        run(0.1);
    }
    printf("%s: red %d, green %d, blue %d\n", what, r, g, b);
    if (r != red || !g || b != blue) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        if (argc == 2 && strcmp(argv[1], "--child") == 0) {
            NSWindow *window = newWindow(300, [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]);
            window.sharingType = NSWindowSharingNone;
            [window orderFrontRegardless];
            for (;;)
                run(1);
        }
        const char *compositor = getenv("CG_TEST_COMPOSITOR");
        NSWindow *green = newWindow(100, [NSColor colorWithDeviceRed: 0 green: 1 blue: 0 alpha: 1]);
        if (compositor != NULL && strcmp(compositor, "1") == 0)
            [green.contentView addSubview: [[GreenView alloc] initWithFrame: NSMakeRect(0, 0, 120, 120)]];
        [green orderFrontRegardless];
        run(1);
        check("before", NO, NO);

        char path[PATH_MAX];
        uint32_t size = sizeof(path);
        _NSGetExecutablePath(path, &size);
        char *arguments[] = { path, "--child", NULL };
        pid_t child = 0;
        posix_spawn(&child, path, NULL, NULL, arguments, environ);
        run(3);
        check("another process has a window that is not shared", !leavesOut, NO);
        kill(child, SIGKILL);
        waitpid(child, NULL, 0);
        run(2);
        check("that process is killed", NO, NO);
        check("and later", NO, NO);

        NSWindow *blue = newWindow(500, [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1]);
        blue.sharingType = NSWindowSharingNone;
        [blue orderFrontRegardless];
        run(1);
        check("a window of this process is not shared", NO, !leavesOut);
        blue.sharingType = NSWindowSharingReadOnly;
        run(1);
        check("it is shared again", NO, YES);

        printf(failures ? "FAILED\n" : "PASSED\n");
        return failures != 0;
    }
}
