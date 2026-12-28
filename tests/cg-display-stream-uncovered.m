// Copyright (C) 2026 Darling contributors
//
// Display streams of chosen windows (the _kCGSDisplayStream* properties) just after the window above one of them went away:
// a red window of one process, shared or not, over a blue one of another process, which is busy or stopped and has not drawn
// the uncovered part again. The screen still shows the red pixels there. They must be in no frame of the blue window, nor of
// the screen without the red window's process. Each stream is the first one of a new process, or its first one after
// a pause. A busy process draws its window a little later, so that the frame has all of it; the window of a stopped one is
// in no frame. After a pause it can also be there as a whole: with a compositing window manager its pixels are kept
// meanwhile, and its process has drawn them for the stream before. In a 32-bit process no such stream starts.

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <IOSurface/IOSurfaceRef.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>

static int failures;

extern char **environ;

static void on(int signalNumber, dispatch_block_t block) {
    signal(signalNumber, SIG_IGN);
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, signalNumber, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(source, block);
    dispatch_resume(source);
}

// The red window hides at SIGUSR1 and is there again at SIGUSR2. The blue one's process is busy from SIGUSR1 on, for 100 ms
// at a time.
static int show(BOOL red, BOOL shared) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: red ? NSMakeRect(150, 150, 100, 100) : NSMakeRect(100, 100, 200, 200)
        styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
    window.backgroundColor = [NSColor colorWithDeviceRed: red green: 0 blue: !red alpha: 1];
    if (!shared)
        window.sharingType = NSWindowSharingNone;
    [window orderFrontRegardless];
    on(SIGUSR1, ^{
        if (red)
            [window orderOut: nil];
        else
            [NSTimer scheduledTimerWithTimeInterval: 0.105 repeats: YES block: ^(NSTimer *timer) { usleep(100000); }];
    });
    on(SIGUSR2, ^{ [window orderFrontRegardless]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        int number = (int) window.windowNumber;
        write(1, &number, sizeof(number));
    });
    [NSApp run];
    return 0;
}

// The blue and red pixels of the first frame, both -1 when the stream does not start
static void look(NSDictionary *properties, size_t width, size_t height, int *pixels) {
    __block int blue = 0, red = 0;
    __block BOOL looked = NO;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
    CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), width, height, 'BGRA',
        (CFDictionaryRef) properties, queue,
        ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
            if (status != kCGDisplayStreamFrameStatusFrameComplete || looked)
                return;
            looked = YES;
            IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
            for (size_t y = 0; y < height; y++) {
                const uint32_t *row = (const uint32_t *) ((char *) IOSurfaceGetBaseAddress(surface) + y * IOSurfaceGetBytesPerRow(surface));
                for (size_t x = 0; x < width; x++) {
                    blue += row[x] == 0xff0000ff;
                    red += row[x] == 0xffff0000;
                }
            }
            IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
            dispatch_semaphore_signal(done);
        });
    pixels[0] = pixels[1] = -1;
    if (CGDisplayStreamStart(stream) != kCGErrorSuccess)
        return;
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0) {
        pixels[0] = blue;
        pixels[1] = red;
    }
    CGDisplayStreamStop(stream);
    dispatch_sync(queue, ^{});
}

// Says when it is ready, and takes the frame when it is told to.
static int picture(const char *kind, int number, BOOL again) {
    int pixels[2];
    char byte = 0;
    [NSApplication sharedApplication];
    BOOL window = strcmp(kind, "window") == 0;
    CGSize screen = CGDisplayBounds(CGMainDisplayID()).size;
    NSDictionary *properties = window ? @{ @"_kCGSDisplayStreamWindow": @(number) } :
        @{ @"_kCGSDisplayStreamExcludedProcesses": @[ @(number) ] };
    size_t width = window ? 200 : screen.width, height = window ? 200 : screen.height;
    if (again) {
        look(properties, width, height, pixels);
        sleep(7);
    }
    write(1, &byte, 1);
    read(0, &byte, 1);
    look(properties, width, height, pixels);
    write(1, pixels, sizeof(pixels));
    return 0;
}

static pid_t start(char *role, char *first, char *second, int *input, int *output) {
    char path[PATH_MAX];
    uint32_t size = sizeof(path);
    int in[2], out[2];
    pid_t pid = 0;
    posix_spawn_file_actions_t actions;
    _NSGetExecutablePath(path, &size);
    pipe(in);
    pipe(out);
    fcntl(in[1], F_SETFD, FD_CLOEXEC);
    fcntl(out[0], F_SETFD, FD_CLOEXEC);
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, in[0], 0);
    posix_spawn_file_actions_adddup2(&actions, out[1], 1);
    char *arguments[] = { path, role, first, second, NULL };
    posix_spawn(&pid, path, &actions, NULL, arguments, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(in[0]);
    close(out[1]);
    *input = in[1];
    *output = out[0];
    return pid;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 4 && strcmp(argv[1], "red") == 0)
            return show(YES, strcmp(argv[2], "shared") == 0);
        if (argc == 4 && strcmp(argv[1], "blue") == 0)
            return show(NO, YES);
        if (argc == 4)
            return picture(argv[1], atoi(argv[2]), strcmp(argv[3], "again") == 0);
#ifdef __LP64__
        BOOL starts = YES;
#else
        BOOL starts = NO;
#endif
        setvbuf(stdout, NULL, _IONBF, 0);
        // The shared one first: after a window that is not shared, the capture can be more careful with all windows.
        for (int shared = 1; shared >= 0; shared--) {
            int input, output, blueNumber = 0, redNumber = 0;
            pid_t blue = start("blue", "", "", &input, &output);
            read(output, &blueNumber, sizeof(blueNumber));
            pid_t red = start("red", shared ? "shared" : "", "", &input, &output);
            read(output, &redNumber, sizeof(redNumber));

            // Two of a stopped process, one of them after a pause, and then those of the busy one
            for (int i = 0; i < 12; i++) {
                BOOL stopped = i < 2;
                for (int window = 0; window < 2; window++) {
                    char number[16], byte = 0;
                    int pixels[2] = { -2, -2 };
                    snprintf(number, sizeof(number), "%d", window ? blueNumber : red);
                    pid_t pid = start(window ? "window" : "screen", number, i == 1 ? "again" : "", &input, &output);
                    read(output, &byte, 1);
                    if (stopped)
                        kill(blue, SIGSTOP);
                    kill(red, SIGUSR1);
                    usleep(stopped ? 200000 : i * 4000);
                    write(input, &byte, 1);
                    read(output, pixels, sizeof(pixels));
                    close(input);
                    close(output);
                    waitpid(pid, NULL, 0);
                    int expected = !starts || (stopped && window) ? -1 : stopped ? 0 : 40000;
                    BOOL right = (pixels[0] == expected && pixels[1] == (expected < 0 ? -1 : 0)) ||
                        (starts && i == 1 && pixels[0] == 40000 && pixels[1] == 0);
                    failures += !right;
                    printf("%-4s %s, %s, %s%s: blue %d red %d\n", right ? "ok" : "FAIL", shared ? "shared" : "not shared",
                        stopped ? "stopped" : "busy", window ? "the window" : "the screen", i == 1 ? " after a pause" : "",
                        pixels[0], pixels[1]);
                    kill(blue, SIGCONT);
                    kill(red, SIGUSR2);
                    usleep(300000);
                }
                if (i == 1)
                    kill(blue, SIGUSR1);
            }
            kill(blue, SIGKILL);
            kill(red, SIGKILL);
            waitpid(blue, NULL, 0);
            waitpid(red, NULL, 0);
        }
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
