// Copyright (C) 2026 Lubos Dolezel
//
// Screen capture shows what is on the screen: a red window of this process is found in the images of
// CGDisplayCreateImage, CGDisplayCreateImageForRect and CGWindowListCreateImage, and in the frames of a
// CGDisplayStream, which reports the idle status while nothing changes and a frame after the window's
// colour did. Needs a window system that lets the screen be read.

#import <Cocoa/Cocoa.h>
#import <IOSurface/IOSurface.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// 'r', 'g', 'b' or '?' for the colour of the pixel at (x, y), rows counted from the top.
static char colourAt(CGImageRef image, size_t x, size_t y) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
    NSColor *colour = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    CGFloat r = colour.redComponent, g = colour.greenComponent, b = colour.blueComponent;
    if (r > 0.7 && g < 0.3 && b < 0.3) return 'r';
    if (b > 0.7 && r < 0.3 && g < 0.3) return 'b';
    return '?';
}

static void run(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while (end.timeIntervalSinceNow > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event) [NSApp sendEvent: event];
    }
}

static char surfaceColour(IOSurfaceRef surface, size_t x, size_t y) {
    IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
    const uint8_t *p = (const uint8_t *) IOSurfaceGetBaseAddress(surface) + y * IOSurfaceGetBytesPerRow(surface) + 4 * x;
    char colour = p[2] > 180 && p[0] < 80 && p[1] < 80 ? 'r' : p[0] > 180 && p[1] < 80 && p[2] < 80 ? 'b' : '?';
    IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
    return colour;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        CGDirectDisplayID display = CGMainDisplayID();
        CGRect bounds = CGDisplayBounds(display);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
            styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
        window.backgroundColor = [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1];
        window.level = NSScreenSaverWindowLevel;
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        run(2);

        // The window's middle in the display's coordinates, which start at the top left.
        CGPoint middle = CGPointMake(NSMidX(window.frame), CGRectGetHeight(bounds) - NSMidY(window.frame));

        CGImageRef whole = CGDisplayCreateImage(display);
        CHECK(whole != NULL);
        if (!whole) { printf("FAILED\n"); return 1; }
        CGFloat scale = CGImageGetWidth(whole) / bounds.size.width;
        CHECK(CGImageGetHeight(whole) == (size_t) (bounds.size.height * scale));
        CHECK(colourAt(whole, middle.x * scale, middle.y * scale) == 'r');
        CGImageRelease(whole);

        CGImageRef part = CGDisplayCreateImageForRect(display, CGRectMake(middle.x - 20, middle.y - 10, 40, 20));
        CHECK(part != NULL && CGImageGetWidth(part) == (size_t) (40 * scale) && CGImageGetHeight(part) == (size_t) (20 * scale));
        CHECK(part != NULL && colourAt(part, 1, 1) == 'r');
        CGImageRelease(part);

        CGImageRef list = CGWindowListCreateImage(CGRectInfinite, kCGWindowListOptionOnScreenOnly, kCGNullWindowID,
                                                  kCGWindowImageDefault);
        CHECK(list != NULL && colourAt(list, middle.x * scale, middle.y * scale) == 'r');
        CGImageRelease(list);
        list = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow, (CGWindowID) window.windowNumber,
                                       kCGWindowImageDefault);
        CHECK(list != NULL && colourAt(list, CGImageGetWidth(list) / 2, CGImageGetHeight(list) / 2) == 'r');
        CGImageRelease(list);

        // A stream of the window's middle part, scaled down by two.
        __block int frames = 0, idles = 0, stopped = 0;
        __block char last = '?';
        const void *keys[] = { kCGDisplayStreamSourceRect, kCGDisplayStreamShowCursor };
        CFDictionaryRef source = CGRectCreateDictionaryRepresentation(CGRectMake(middle.x - 100, middle.y - 50, 200, 100));
        const void *values[] = { source, kCFBooleanFalse };
        CFDictionaryRef properties = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks,
                                                        &kCFTypeDictionaryValueCallBacks);
        dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
        CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(display, 100, 50, 'BGRA', properties, queue,
            ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
                if (status == kCGDisplayStreamFrameStatusFrameComplete) {
                    frames++;
                    last = surfaceColour(surface, 50, 25);
                } else if (status == kCGDisplayStreamFrameStatusFrameIdle) {
                    idles++;
                } else if (status == kCGDisplayStreamFrameStatusStopped) {
                    stopped++;
                }
            });
        CHECK(stream != NULL);
        CHECK(CGDisplayStreamStart(stream) == kCGErrorSuccess);
        run(1.5);
        dispatch_sync(queue, ^{});
        CHECK(frames >= 1);
        CHECK(idles > 0);
        CHECK(last == 'r');
        int before = frames;
        window.backgroundColor = [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1];
        [window display];
        run(1.5);
        dispatch_sync(queue, ^{});
        CHECK(frames > before);
        CHECK(last == 'b');
        CHECK(CGDisplayStreamStop(stream) == kCGErrorSuccess);
        run(0.5);
        dispatch_sync(queue, ^{});
        CHECK(stopped == 1);
        printf("frames %d idle %d\n", frames, idles);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
