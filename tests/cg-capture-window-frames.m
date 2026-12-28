// Copyright (C) 2026 Darling contributors
//
// A window that is not shared (NSWindowSharingNone) is in no picture of the screen, whatever the X11 window manager's frame
// around it looks like. tests/cg-capture-window-frames-x11.sh runs it with frames of its own; "tabs" says that both windows
// are in one frame, the green one in front.

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <IOSurface/IOSurfaceRef.h>
#include <stdio.h>
#include <string.h>

#ifdef __LP64__
static const BOOL leavesOut = YES;
#else
static const BOOL leavesOut = NO; // a 32-bit process cannot call the X libraries this takes, and gets no picture
#endif

static int failures;

static NSWindow *show(NSRect frame, NSColor *color) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame styleMask: NSWindowStyleMaskBorderless
        backing: NSBackingStoreBuffered defer: NO];
    window.backgroundColor = color;
    [window orderFront: nil];
    return window;
}

static void run(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static int magenta(const uint8_t *base, size_t rowBytes, size_t width, size_t height) {
    int result = 0;
    for (size_t y = 0; y < height; y++)
        for (size_t x = 0; x < width; x++) {
            const uint8_t *p = base + y * rowBytes + 4 * x;
            result += p[0] == 255 && p[1] == 0 && p[2] == 255;
        }
    return result;
}

static void expect(const char *what, int pixels, int expected) {
    printf("%s: %d pixels of the window\n", what, pixels);
    if (pixels != expected) {
        printf("FAIL: %s, expected %d\n", what, expected);
        failures++;
    }
}

// In the last frame of a stream that leaves some other process out; -1 when it does not start. The windows can be asked to
// draw themselves meanwhile, which takes the run loop.
static int inStream(void) {
    CGSize screen = CGDisplayBounds(CGMainDisplayID()).size;
    __block int result = -1;
    dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
    CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), screen.width, screen.height, 'BGRA',
        (CFDictionaryRef) @{ @"_kCGSDisplayStreamExcludedProcesses": @[ @1 ] }, queue,
        ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
            if (status != kCGDisplayStreamFrameStatusFrameComplete)
                return;
            IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
            result = magenta(IOSurfaceGetBaseAddress(surface), IOSurfaceGetBytesPerRow(surface), screen.width, screen.height);
            IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
        });
    if (CGDisplayStreamStart(stream) == kCGErrorSuccess) {
        run(1.5);
        CGDisplayStreamStop(stream);
        dispatch_sync(queue, ^{});
    }
    CFRelease(stream);
    return result;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL tabs = argc > 1 && strcmp(argv[1], "tabs") == 0;
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        show(NSMakeRect(20, 20, 320, 220), [NSColor colorWithDeviceRed: 0 green: 1 blue: 0 alpha: 1]);
        NSWindow *window = show(NSMakeRect(500, 500, 300, 200), [NSColor colorWithDeviceRed: 1 green: 0 blue: 1 alpha: 1]);
        run(3); // for the frames
        expect("shared, stream", inStream(), !leavesOut ? -1 : tabs ? 0 : 60000);
        window.sharingType = NSWindowSharingNone;
        run(2); // the other tab comes to the front
        printf("NOT SHARED\n");
        expect("not shared, stream", inStream(), leavesOut ? 0 : -1);
        run(2);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
