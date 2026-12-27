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

// In the last frame of a stream of the whole screen, or of one that leaves some other process out; -1 when there is none. The
// windows can be asked to draw themselves meanwhile, which takes the run loop.
static int inStream(BOOL whole) {
    CGSize screen = CGDisplayBounds(CGMainDisplayID()).size;
    __block int result = -1;
    dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
    CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), screen.width, screen.height, 'BGRA',
        whole ? NULL : (CFDictionaryRef) @{ @"_kCGSDisplayStreamExcludedProcesses": @[ @1 ] }, queue,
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

// In a picture of the whole screen, -1 when there is none.
static int inImage(void) {
    CGImageRef image = CGDisplayCreateImage(CGMainDisplayID());
    if (image == NULL)
        return -1;
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
    int result = magenta(CFDataGetBytePtr(data), CGImageGetBytesPerRow(image), CGImageGetWidth(image), CGImageGetHeight(image));
    CFRelease(data);
    CGImageRelease(image);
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
        expect("shared, stream", inStream(NO), !leavesOut ? -1 : tabs ? 0 : 60000);
        // A 32-bit process gets these only as long as no window of the X display was taken out of sharing, by an earlier run too.
        if (leavesOut) {
            expect("shared, stream of the whole screen", inStream(YES), tabs ? 0 : 60000);
            expect("shared, image", inImage(), tabs ? 0 : 60000);
        }
        window.sharingType = NSWindowSharingNone;
        run(2); // the other tab comes to the front
        printf("NOT SHARED\n");
        expect("not shared, stream", inStream(NO), leavesOut ? 0 : -1);
        expect("not shared, stream of the whole screen", inStream(YES), leavesOut ? 0 : -1);
        for (int i = 0; i < 10; i++) {
            expect("not shared, image", inImage(), leavesOut ? 0 : -1);
            run(0.1);
        }
        run(2);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
