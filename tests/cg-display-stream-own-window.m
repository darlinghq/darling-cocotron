// Copyright (C) 2026 Darling contributors
//
// Display streams of a window of the process itself (_kCGSDisplayStreamWindow), taken while the main thread waits for the
// picture and so cannot draw: the window is whole, also after a pause, where another window of the process covers it, and in
// a stream of the screen without other processes. It is in no picture when what it was last drawn from is not all that it
// shows: after a resize, with a border of the X server, or with another window, a layer tree or OpenGL in it. A window that is not shared is
// in none either. Then the main thread resizes, closes, hides and shows windows and gives them layers for 20 seconds, while two
// other threads take pictures of them. In a 32-bit process no such stream starts. Needs a window system that lets the
// windows be read.

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <IOSurface/IOSurfaceRef.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

#ifdef __LP64__
static const BOOL starts = YES;
#else
static const BOOL starts = NO;
#endif

@protocol PlatformDisplay
- (void *) display;
@end

@protocol PlatformWindow
- (unsigned long) windowHandle;
@end

static void run(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        @autoreleasepool {
            NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: until inMode: NSDefaultRunLoopMode dequeue: YES];
            if (event != nil)
                [NSApp sendEvent: event];
        }
    }
}

static NSWindow *show(NSRect frame, NSColor *colour) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame styleMask: NSWindowStyleMaskBorderless
        backing: NSBackingStoreBuffered defer: NO];
    window.releasedWhenClosed = NO;
    window.backgroundColor = colour;
    [window orderFrontRegardless];
    return window;
}

typedef struct {
    int blue, red, empty, others; // -1 when there is no picture
} Pixels;

// The first frame of a stream. Nothing else runs on this thread meanwhile.
static Pixels look(NSDictionary *properties, size_t width, size_t height) {
    __block Pixels pixels = { -1, -1, -1, -1 };
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
    CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), width, height, 'BGRA',
        (CFDictionaryRef) properties, queue,
        ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
            if (status != kCGDisplayStreamFrameStatusFrameComplete || pixels.blue >= 0)
                return;
            pixels = (Pixels) { 0 };
            IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
            for (size_t y = 0; y < height; y++) {
                const uint32_t *row = (const uint32_t *) ((char *) IOSurfaceGetBaseAddress(surface) + y * IOSurfaceGetBytesPerRow(surface));
                for (size_t x = 0; x < width; x++) {
                    uint32_t colour = row[x] & 0xffffff;
                    pixels.blue += colour == 0x0000ff;
                    pixels.red += colour == 0xff0000;
                    pixels.empty += colour == 0;
                    pixels.others += colour != 0x0000ff && colour != 0xff0000 && colour != 0;
                }
            }
            IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
            dispatch_semaphore_signal(done);
        });
    if (stream != NULL && CGDisplayStreamStart(stream) == kCGErrorSuccess) {
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
        CGDisplayStreamStop(stream);
        dispatch_sync(queue, ^{});
    }
    if (stream != NULL)
        CFRelease(stream);
    dispatch_release(queue);
    dispatch_release(done);
    return pixels;
}

static Pixels single(const char *name, NSWindow *window) {
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    Pixels pixels = look(@{ @"_kCGSDisplayStreamWindow": @(window.windowNumber) }, 200, 200);
    printf("%-28s blue %d red %d empty %d others %d, %.1f ms\n", name, pixels.blue, pixels.red, pixels.empty, pixels.others,
        (CFAbsoluteTimeGetCurrent() - start) * 1000);
    return pixels;
}

// Gives the window a border of the X server, and puts a window into it that has a background and nothing else.
static void change(NSWindow *window, unsigned border, BOOL child) {
    static unsigned long added;
    void *xlib = dlopen("/usr/lib/native/libX11.dylib", RTLD_NOW);
    int (*setBorder)(void *, unsigned long, unsigned) = dlsym(xlib, "XSetWindowBorderWidth");
    unsigned long (*create)(void *, unsigned long, int, int, unsigned, unsigned, unsigned, unsigned long, unsigned long) =
        dlsym(xlib, "XCreateSimpleWindow");
    int (*map)(void *, unsigned long) = dlsym(xlib, "XMapWindow"), (*destroy)(void *, unsigned long) = dlsym(xlib, "XDestroyWindow");
    int (*sync)(void *, int) = dlsym(xlib, "XSync");
    unsigned long parent = [(id<PlatformWindow>) [window performSelector: @selector(platformWindow)] windowHandle];
    void *display = [(id<PlatformDisplay>) [NSClassFromString(@"NSDisplay") performSelector: @selector(currentDisplay)] display];
    setBorder(display, parent, border);
    if (added != 0)
        destroy(display, added);
    added = child ? create(display, parent, 50, 50, 50, 50, 0, 0, 0x00ff00) : 0;
    if (child)
        map(display, added);
    sync(display, 0);
}

@interface Clear : NSOpenGLView
@end

@implementation Clear
- (void) drawRect: (NSRect) rect {
    void (*clearColor)(float, float, float, float) = dlsym(RTLD_DEFAULT, "glClearColor");
    void (*clear)(unsigned) = dlsym(RTLD_DEFAULT, "glClear");
    clearColor(0, 0, 1, 1);
    clear(0x4000);
    [[self openGLContext] flushBuffer];
}
@end

static _Atomic int current, taken, wrong;
static atomic_bool ended;

static void *takePictures(void *whole) {
    CGSize screen = CGDisplayBounds(CGMainDisplayID()).size;
    while (!ended) {
        @autoreleasepool {
            Pixels pixels = whole != NULL ? look(@{ @"_kCGSDisplayStreamExcludedProcesses": @[ @999999 ] }, screen.width, screen.height) :
                look(@{ @"_kCGSDisplayStreamWindow": @(current) }, 200, 200);
            taken += pixels.blue > 0;
            wrong += pixels.red > 0 || pixels.others > 0;
        }
    }
    return NULL;
}

static void stress(void) {
    pthread_t threads[2];
    NSWindow *window = show(NSMakeRect(100, 100, 200, 200), [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1]);
    current = (int) window.windowNumber;
    for (int i = 0; i < 2; i++)
        pthread_create(&threads[i], NULL, takePictures, i == 0 ? NULL : "whole");
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 20];
    int rounds = 0;
    for (; [until timeIntervalSinceNow] > 0; rounds++) {
        @autoreleasepool {
            int side = 400 + 100 * (rounds % 5);
            [window setFrame: NSMakeRect(100, 0, side, side) display: rounds % 2];
            if (rounds % 7 == 2)
                window.contentView.wantsLayer = YES;
            if (rounds % 7 == 4)
                [window orderOut: nil];
            if (rounds % 7 == 5)
                [window orderFrontRegardless];
            if (rounds % 7 == 6) {
                [window close];
                [window release];
                window = show(NSMakeRect(100, 100, 200, 200), [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1]);
                current = (int) window.windowNumber;
            }
            run(rounds % 3 * 0.005);
        }
    }
    ended = YES;
    for (int i = 0; i < 2; i++)
        pthread_join(threads[i], NULL);
    printf("%d changes, %d pictures with the window, %d with other pixels\n", rounds, taken, wrong);
    CHECK((taken > 0) == starts && wrong == 0);
    [window close];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSColor *blue = [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1];
        NSColor *red = [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1];
        CGFloat scale = [NSScreen mainScreen].backingScaleFactor;
        const int all = starts ? 40000 : -1;
        NSWindow *window = show(NSMakeRect(100, 100, 200 / scale, 200 / scale), blue);
        NSWindow *secret = show(NSMakeRect(100 + 100 / scale, 100, 200 / scale, 200 / scale), red); // covers half of it
        secret.sharingType = NSWindowSharingNone;
        run(1.5);

        CHECK(single("covered", window).blue == all);
        CHECK(single("again", window).blue == all);
        CHECK(single("not shared", secret).blue == -1);
        CGSize screen = CGDisplayBounds(CGMainDisplayID()).size;
        Pixels pixels = look(@{ @"_kCGSDisplayStreamExcludedProcesses": @[ @999999 ] }, screen.width, screen.height);
        printf("%-28s blue %d red %d\n", "screen", pixels.blue, pixels.red);
        CHECK(starts ? pixels.blue == 40000 / (scale * scale) && pixels.red == 0 : pixels.blue == -1);
        sleep(7); // the capture lets the windows go
        CHECK(single("after a pause", window).blue == all);
        CHECK(single("not shared", secret).blue == -1);

        change(window, 3, NO);
        CHECK(single("with a border", window).blue == -1);
        change(window, 0, YES);
        CHECK(single("with a window in it", window).blue == -1);
        change(window, 0, NO);
        run(1);
        CHECK(single("without them again", window).blue == all);

        [window setFrame: NSMakeRect(50, 100, 220 / scale, 200 / scale) display: NO];
        CHECK(single("resized, not drawn", window).blue == -1);
        run(1);
        CHECK(single("resized, drawn", window).blue == all);

        window.contentView.wantsLayer = YES;
        window.contentView.layer.backgroundColor = [blue CGColor];
        [window orderOut: nil];
        run(0.5);
        [window orderFrontRegardless]; // with new pixels in the X server
        run(1);
        CHECK(single("with layers", window).blue == -1);
        [window close];

        window = show(NSMakeRect(100, 100, 200 / scale, 200 / scale), red);
        window.contentView = [[[Clear alloc] initWithFrame: NSMakeRect(0, 0, 200 / scale, 200 / scale)] autorelease];
        run(1);
        CHECK(single("with OpenGL", window).blue == -1);
        [window close];

        stress();
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
