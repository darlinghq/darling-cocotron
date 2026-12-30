// Copyright (C) 2026 Darling contributors
//
// A window that its process does not share (NSWindowSharingNone) is in no picture of the screen that another process
// takes: CGDisplayCreateImage, CGWindowListCreateImage of all windows and the frames of a CGDisplayStream show what is
// behind it. It is there again once it is shared. Needs a window system that lets the screen be read. A 32-bit process
// cannot call the X libraries that leave a window out: its pictures arrive all the same, with the window in them.
// The window is out of the pictures when the setter returns. Where the setter does not wait for that, pictures show it on
// a slow or busy machine: run the test and the window system on one processor (taskset -c 0) to see it.

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <IOSurface/IOSurfaceRef.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>

#ifdef __LP64__
static const BOOL leavesOut = YES;
#else
static const BOOL leavesOut = NO;
#endif

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

extern char **environ;

// A red window of 200 x 200 points.
static NSWindow *showWindow(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
        styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
    window.backgroundColor = [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1];
    [window orderFrontRegardless];
    return window;
}

// A byte from standard input is the new sharing type of the window, as a digit.
static int child(void) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    NSWindow *window = showWindow();
    dispatch_source_t input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(input, ^{
        char digit;
        if (read(0, &digit, 1) != 1) exit(0);
        window.sharingType = digit - '0';
    });
    dispatch_resume(input);
    [NSApp run];
    return 0;
}

static int red(const uint8_t *base, size_t rowBytes, size_t width, size_t height) {
    int result = 0;
    for (size_t y = 0; y < height; y++)
        for (size_t x = 0; x < width; x++) {
            const uint8_t *p = base + y * rowBytes + 4 * x;
            result += p[2] == 255 && p[1] == 0 && p[0] == 0;
        }
    return result;
}

static int redInImage(CGImageRef image) {
    if (image == NULL) return -1;
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    uint8_t *pixels = calloc(width * height, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space,
        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    CGContextRelease(context);
    CGImageRelease(image);
    int result = red(pixels, width * 4, width, height);
    free(pixels);
    return result;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 2 && strcmp(argv[1], "--child") == 0)
            return child();
        char path[PATH_MAX];
        uint32_t size = sizeof(path);
        int input[2];
        pid_t pid;
        posix_spawn_file_actions_t actions;
        [NSApplication sharedApplication];
        setvbuf(stdout, NULL, _IONBF, 0);
        _NSGetExecutablePath(path, &size);
        pipe(input);
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_adddup2(&actions, input[0], 0);
        posix_spawn_file_actions_addclose(&actions, input[1]);
        char *arguments[] = { path, "--child", NULL };
        posix_spawn(&pid, path, &actions, NULL, arguments, environ);
        sleep(3);

        CGDirectDisplayID display = CGMainDisplayID();
        CGSize screen = CGDisplayBounds(display).size;
        int whole = 40000 * [NSScreen mainScreen].backingScaleFactor * [NSScreen mainScreen].backingScaleFactor;
        __block int streamed = -1;
        dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
        CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(display, screen.width, screen.height, 'BGRA', NULL, queue,
            ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
                if (status == kCGDisplayStreamFrameStatusStopped) streamed = -1;
                if (status != kCGDisplayStreamFrameStatusFrameComplete) return;
                IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
                streamed = red(IOSurfaceGetBaseAddress(surface), IOSurfaceGetBytesPerRow(surface), screen.width, screen.height);
                IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
            });
        CHECK(CGDisplayStreamStart(stream) == kCGErrorSuccess);
        // Read only (the state of a new window), none, read and write, none, read only
        const char *types = " 0201";
        for (int i = 0; i < 5; i++) {
            if (i > 0) write(input[1], &types[i], 1);
            sleep(1);
            BOOL shared = types[i] != '0';
            int image = redInImage(CGDisplayCreateImage(display));
            int list = redInImage(CGWindowListCreateImage(CGRectInfinite, kCGWindowListOptionOnScreenOnly, kCGNullWindowID,
                                                          kCGWindowImageDefault));
            dispatch_sync(queue, ^{});
            printf("%s: red pixels in the display's image %d, the window list's %d, the stream's frame %d\n",
                   shared ? "shared" : "not shared", image, list, streamed);
            CHECK(image == (shared || !leavesOut ? whole : 0) && list == image);
            CHECK(streamed == (shared || !leavesOut ? 40000 : 0));
        }
        kill(pid, SIGKILL);
        waitpid(pid, NULL, 0);

        // The capturing program's own window, as the control panel of a screen recorder is, with the stream still running
        NSWindow *window = showWindow();
        window.sharingType = NSWindowSharingNone;
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
        int image = redInImage(CGDisplayCreateImage(display));
        int list = redInImage(CGWindowListCreateImage(CGRectInfinite, kCGWindowListOptionOnScreenOnly, kCGNullWindowID,
                                                      kCGWindowImageDefault));
        dispatch_sync(queue, ^{});
        printf("own window not shared: red pixels in the display's image %d, the window list's %d, the stream's frame %d\n",
               image, list, streamed);
        CHECK(image == (leavesOut ? 0 : whole) && list == image);
        CHECK(streamed == (leavesOut ? 0 : 40000));
        CGDisplayStreamStop(stream);
        dispatch_sync(queue, ^{});
        window.sharingType = NSWindowSharingReadOnly;
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
        int shown = 0;
        for (int i = 0; i < 200; i++) {
            window.sharingType = NSWindowSharingNone;
            shown += redInImage(CGDisplayCreateImage(display)) > 0;
            window.sharingType = NSWindowSharingReadOnly;
            redInImage(CGDisplayCreateImage(display));
        }
        printf("right after the setter: %d of 200 pictures show the window\n", shown);
        CHECK(!leavesOut || shown == 0);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
