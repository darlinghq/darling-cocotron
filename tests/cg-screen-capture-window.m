// Copyright (C) 2026 Lubos Dolezel
//
// Screen capture shows what is on the screen: a red window of this process is found in the images of
// CGDisplayCreateImage, CGDisplayCreateImageForRect and CGWindowListCreateImage, and in the frames of a
// CGDisplayStream, which reports the idle status while nothing changes and a frame after the window's
// colour did. Then areas that reach past the screen, and every display. Needs a window system that lets
// the screen be read. With arguments "x y", a point (global space) that another program's red window
// covers, that window is looked for too.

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

int main(int argc, char **argv) {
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

        // An area that reaches past the screen's top left corner: the window list image has the size asked
        // for, the display image the size of the part on the display.
        window.backgroundColor = [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1];
        [window setFrame: NSMakeRect(0, bounds.size.height - 300, 400, 300) display: YES];
        run(1);
        CGRect straddling = CGRectMake(bounds.origin.x - 50, bounds.origin.y - 50, 100, 100);
        CGImageRef outside = CGWindowListCreateImage(straddling, kCGWindowListOptionOnScreenOnly, kCGNullWindowID,
                                                     kCGWindowImageDefault);
        CHECK(outside != NULL && CGImageGetWidth(outside) == (size_t) (100 * scale));
        if (outside) {
            CHECK(colourAt(outside, 75 * scale, 75 * scale) == 'r');
            CHECK(colourAt(outside, 25 * scale, 75 * scale) != 'r');
        }
        CGImageRelease(outside);
        outside = CGDisplayCreateImageForRect(display, straddling);
        CHECK(outside != NULL && CGImageGetWidth(outside) == (size_t) (50 * scale) &&
              CGImageGetHeight(outside) == (size_t) (50 * scale));
        CHECK(outside != NULL && colourAt(outside, 10, 10) == 'r');
        CGImageRelease(outside);
        CHECK(CGDisplayCreateImageForRect(display, CGRectMake(-500, -500, 100, 100)) == NULL);

        // Each display shows its own part of the screen.
        CGDirectDisplayID displays[8];
        uint32_t count = 0;
        CGGetActiveDisplayList(8, displays, &count);
        printf("displays %u\n", count);
        for (uint32_t i = 0; i < count; i++) {
            CGRect area = CGDisplayBounds(displays[i]);
            // Cocoa's coordinates start at the bottom left of the main display.
            [window setFrame: NSMakeRect(area.origin.x + 40, bounds.size.height - area.origin.y - 340, 200, 300)
                     display: YES];
            run(1);
            CGImageRef image = CGDisplayCreateImage(displays[i]);
            CHECK(image != NULL && CGImageGetWidth(image) == (size_t) (area.size.width * scale));
            CHECK(image != NULL && colourAt(image, 100 * scale, 100 * scale) == 'r');
            CHECK(image != NULL && colourAt(image, 300 * scale, 100 * scale) != 'r');
            CGImageRelease(image);
        }

        if (argc == 3) {
            [window orderOut: nil];
            run(1);
            // The whole screen, all displays.
            CGImageRef image = CGWindowListCreateImage(CGRectInfinite, kCGWindowListOptionOnScreenOnly, kCGNullWindowID,
                                                       kCGWindowImageDefault);
            CHECK(image != NULL && colourAt(image, atof(argv[1]) * scale, atof(argv[2]) * scale) == 'r');
            CGImageRelease(image);
        }
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
