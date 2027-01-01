// Copyright (C) 2026 Darling contributors
//
// Display streams of chosen windows (the _kCGSDisplayStream* properties), with the windows of two other processes: a
// blue one, and a red one that covers its lower right part. A stream of the blue window shows all of it. A stream of
// the screen without the red window, or without its process, shows what is behind it, and an excepted window is the
// other way round. A window that its process does not draw is in none of them. A stream whose window does not draw itself
// holds no other stream up. Needs a window system that lets the windows be read: with the argument "refused" none of the
// streams may start. None may in a 32-bit process either, which cannot call the X libraries this takes.

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <IOSurface/IOSurfaceRef.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

extern char **environ;

// The constants of CGSWindow.h by their values, so that the program starts without them too.
static NSString *const kWindow = @"_kCGSDisplayStreamWindow";
static NSString *const kExcludedProcesses = @"_kCGSDisplayStreamExcludedProcesses";
static NSString *const kExceptedWindows = @"_kCGSDisplayStreamExceptedWindows";

static int child(BOOL red) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: red ? NSMakeRect(200, 0, 300, 200) : NSMakeRect(100, 100, 200, 200)
        styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
    window.backgroundColor = [NSColor colorWithDeviceRed: red green: 0 blue: !red alpha: 1];
    [window orderFrontRegardless];
    // The window gets a new size, and the process stops before it can draw it.
    signal(SIGUSR1, SIG_IGN);
    dispatch_source_t resize = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(resize, ^{
        [window setFrame: NSMakeRect(100, 80, 200, 220) display: NO];
        kill(getpid(), SIGSTOP);
    });
    dispatch_resume(resize);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        printf("%ld\n", (long) window.windowNumber);
        fflush(stdout);
    });
    [NSApp run];
    return 0;
}

static pid_t start(char *role, NSNumber **window) {
    char path[PATH_MAX], line[32] = "";
    uint32_t size = sizeof(path);
    int output[2];
    pid_t pid = 0;
    posix_spawn_file_actions_t actions;
    _NSGetExecutablePath(path, &size);
    pipe(output);
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, output[1], 1);
    char *arguments[] = { path, "--child", role, NULL };
    posix_spawn(&pid, path, &actions, NULL, arguments, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(output[1]);
    FILE *file = fdopen(output[0], "r");
    fgets(line, sizeof(line), file);
    fclose(file);
    *window = [NSNumber numberWithInt: atoi(line)];
    return pid;
}

// The first frame of a stream with the properties: how many of its pixels are blue and red. NO when it does not start.
static BOOL look(const char *name, size_t width, size_t height, NSDictionary *properties, int *blue, int *red) {
    __block int blues = 0, reds = 0;
    *blue = *red = 0;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
    CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), width, height, 'BGRA',
        (CFDictionaryRef) properties, queue,
        ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
            if (status != kCGDisplayStreamFrameStatusFrameComplete || blues + reds > 0)
                return;
            IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
            for (size_t y = 0; y < height; y++) {
                const uint32_t *row = (const uint32_t *) ((char *) IOSurfaceGetBaseAddress(surface) + y * IOSurfaceGetBytesPerRow(surface));
                for (size_t x = 0; x < width; x++) {
                    blues += row[x] == 0xff0000ff;
                    reds += row[x] == 0xffff0000;
                }
            }
            IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
            dispatch_semaphore_signal(done);
        });
    CGError error = CGDisplayStreamStart(stream);
    if (error == kCGErrorSuccess) {
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
        CGDisplayStreamStop(stream);
        dispatch_sync(queue, ^{});
    }
    *blue = blues;
    *red = reds;
    printf("%-32s error %d blue %d red %d\n", name, error, blues, reds);
    return error == kCGErrorSuccess;
}

// A stream of one window at full speed: how many frames it gave, and the longest time without any status.
typedef struct {
    CGDisplayStreamRef stream;
    dispatch_queue_t queue;
    int frames;
    CFAbsoluteTime last, gap;
} Watch;

static Watch *watch(NSNumber *window, size_t width, size_t height) {
    Watch *watch = calloc(1, sizeof(*watch));
    watch->queue = dispatch_queue_create("watch", NULL);
    watch->stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), width, height, 'BGRA',
        (CFDictionaryRef) @{ kWindow: window }, watch->queue,
        ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            if (watch->last != 0 && now - watch->last > watch->gap)
                watch->gap = now - watch->last;
            watch->last = now;
            watch->frames += status == kCGDisplayStreamFrameStatusFrameComplete;
        });
    CHECK(CGDisplayStreamStart(watch->stream) == kCGErrorSuccess);
    return watch;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && strcmp(argv[1], "--child") == 0)
            return child(strcmp(argv[2], "red") == 0);
        [NSApplication sharedApplication];
        setvbuf(stdout, NULL, _IONBF, 0);
#ifdef __LP64__
        BOOL starts = argc < 2;
#else
        BOOL starts = NO;
#endif
        int blue, red;
        NSNumber *blueWindow, *redWindow;
        pid_t bluePid = start("blue", &blueWindow), redPid = start("red", &redWindow);
        CGSize screen = CGDisplayBounds(CGMainDisplayID()).size;
        NSDictionary *single = @{ kWindow: blueWindow };

        // The blue window's process cannot draw it while it is stopped, so the window is in no picture.
        kill(bluePid, SIGSTOP);
        CHECK(!look("window of a stopped process", 200, 200, single, &blue, &red));
        CHECK(look("without the red, one stopped", screen.width, screen.height,
            @{ kExceptedWindows: @[ redWindow ] }, &blue, &red) == starts);
        CHECK(blue == 0 && red == 0);
        kill(bluePid, SIGCONT);

        CHECK(look("the blue window", 200, 200, single, &blue, &red) == starts);
        CHECK(!starts || (blue == 40000 && red == 0));
        CGRect corner = CGRectMake(150, 150, 50, 50);
        NSDictionary *rectangle = [(NSDictionary *) CGRectCreateDictionaryRepresentation(corner) autorelease];
        CHECK(look("a corner of the blue window", 50, 50, @{ kWindow: blueWindow,
            (id) kCGDisplayStreamSourceRect: rectangle }, &blue, &red) == starts);
        CHECK(!starts || (blue == 2500 && red == 0));
        CHECK(look("without the red window", screen.width, screen.height,
            @{ kExceptedWindows: @[ redWindow ] }, &blue, &red) == starts);
        CHECK(!starts || (blue == 40000 && red == 0));
        CHECK(look("without the red process", screen.width, screen.height,
            @{ kExcludedProcesses: @[ @(redPid) ] }, &blue, &red) == starts);
        CHECK(!starts || (blue == 40000 && red == 0));
        CHECK(look("without both but for the red", screen.width, screen.height,
            @{ kExcludedProcesses: @[ @(redPid), @(bluePid) ],
               kExceptedWindows: @[ redWindow ] }, &blue, &red) == starts);
        CHECK(!starts || (blue == 0 && red == 60000));
        CHECK(!look("a window that does not exist", 200, 200, @{ kWindow: @123456 }, &blue, &red));

        if (starts) {
            Watch *hung = watch(blueWindow, 200, 220), *other = watch(redWindow, 300, 200);
            usleep(500000);
            kill(bluePid, SIGUSR1);
            usleep(1500000);
            int frames = hung->frames;
            CHECK(!look("while another stream runs", 200, 220, single, &blue, &red));
            kill(bluePid, SIGCONT);
            usleep(1000000);
            printf("frames %d, then %d; the other stream's longest gap: %.0f ms\n", frames, hung->frames, other->gap * 1000);
            CHECK(hung->frames > frames);
            CHECK(other->gap < 0.4);
            CGDisplayStreamStop(hung->stream);
            CGDisplayStreamStop(other->stream);
        }

        kill(bluePid, SIGKILL);
        kill(redPid, SIGKILL);
        waitpid(bluePid, NULL, 0);
        waitpid(redPid, NULL, 0);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
