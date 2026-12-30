// Copyright (C) 2026 Darling contributors
//
// A portal picture and a running stream continue while a window that is not shared (NSWindowSharingNone) is on the screen:
// the portal cannot leave it out, and pictures are not refused for it. tests/coregraphics-portal-displays/run.py runs this
// with its stand-in portal (case `main` or `both`); the first argument is the colour of the main display's picture there.

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <IOSurface/IOSurfaceRef.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void run(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0)
        @autoreleasepool {
            NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
            if (event)
                [NSApp sendEvent: event];
        }
}

// The last pixel of a picture: the upper left quarter of the stand-in's picture is black.
static uint32_t colour(CGImageRef image) {
    if (image == NULL)
        return 0xffffffff;
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
    uint32_t result = ((const uint32_t *) CFDataGetBytePtr(data))[CFDataGetLength(data) / 4 - 1] & 0xffffff;
    CFRelease(data);
    CGImageRelease(image);
    return result;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        if (argc < 2) {
            printf("usage: %s RRGGBB\n", argv[0]);
            return 2;
        }
        uint32_t expected = strtoul(argv[1], NULL, 16);
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
            styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
        [window orderFrontRegardless];
        run(1);

        __block int frames = 0, stopped = 0;
        dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
        CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), 16, 10, 'BGRA', NULL, queue,
            ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
                if (status == kCGDisplayStreamFrameStatusFrameComplete)
                    frames++;
                if (status == kCGDisplayStreamFrameStatusStopped)
                    stopped++;
            });
        CHECK(CGDisplayStreamStart(stream) == kCGErrorSuccess);
        run(1);
        window.sharingType = NSWindowSharingNone;
        run(0.5);
        __block int before = 0, after = 0;
        dispatch_sync(queue, ^{ before = frames; });
        run(2);
        dispatch_sync(queue, ^{ after = frames; });
        printf("the running stream: %d frames with the window not shared, %d times stopped\n", after - before, stopped);
        CHECK(after > before && stopped == 0);
        CGDisplayStreamStop(stream);
        dispatch_sync(queue, ^{});

        uint32_t image = colour(CGDisplayCreateImage(CGMainDisplayID()));
        CGImageRef list = CGWindowListCreateImage(CGRectInfinite, kCGWindowListOptionOnScreenOnly, kCGNullWindowID,
                                                  kCGWindowImageDefault);
        printf("the display's picture %06x, the window list's %s\n", image, list ? "given" : "none");
        CHECK(image == expected);
        CHECK(list != NULL);
        CGImageRelease(list);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
