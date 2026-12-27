// Copyright (C) 2026 Darling contributors
//
// What a display stream of chosen windows leaves behind in the window system: see cg-display-stream-release-x11.sh, which
// runs this with a helper that reads the output and looks at the windows after each line.

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <IOSurface/IOSurfaceRef.h>
#include <stdio.h>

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

// The magenta pixels of the last frame of a stream of the screen without a window that does not exist. This process draws its
// own window only after the stream has started, so that the first frame does not have it.
static int look(void) {
    size_t width = CGDisplayBounds(CGMainDisplayID()).size.width, height = CGDisplayBounds(CGMainDisplayID()).size.height;
    dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
    __block int result = 0;
    CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), width, height, 'BGRA',
        (CFDictionaryRef) @{ @"_kCGSDisplayStreamExceptedWindows": @[ @123456 ] }, queue,
        ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
            if (status != kCGDisplayStreamFrameStatusFrameComplete)
                return;
            result = 0;
            IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
            for (size_t y = 0; y < height; y++)
                for (size_t x = 0; x < width; x++)
                    result += ((uint32_t *) ((char *) IOSurfaceGetBaseAddress(surface) + y * IOSurfaceGetBytesPerRow(surface)))[x] == 0xffff00ff;
            IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
        });
    if (CGDisplayStreamStart(stream) != kCGErrorSuccess)
        return -1;
    run(1);
    CGDisplayStreamStop(stream);
    dispatch_sync(queue, ^{});
    return result;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100) styleMask: NSWindowStyleMaskBorderless
            backing: NSBackingStoreBuffered defer: NO];
        window.backgroundColor = [NSColor colorWithDeviceRed: 1 green: 0 blue: 1 alpha: 1];
        [window orderFrontRegardless];
        run(1);
        printf("before\n");
        run(1);
        int first = look();
        printf("kept\n");
        run(8);
        printf("released\n");
        run(1);
        int second = look();
        printf("kept\n"); // and again when the process ends
        run(1);
        printf("pixels %d %d\n%s\n", first, second, first == 22500 && second == 22500 ? "PASSED" : "FAILED");
        return first != 22500 || second != 22500; // the helper's window has 2500 of them
    }
}
