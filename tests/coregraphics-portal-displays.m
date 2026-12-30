// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Each display has its own picture, in CGDisplayCreateImage() and in a CGDisplayStream, or none. The arguments are the
// expected colours (RRGGBB), "none", or "refused" when the user said no, one for each display, the main one first. tests/coregraphics-portal-displays/run.py
// runs it. Exits 0 when all is as expected.
//
// Build with darling-skills guest-cc.sh:
//     guest-cc.sh -a x86_64 -o coregraphics-portal-displays coregraphics-portal-displays.m -framework Foundation
//         -framework CoreGraphics -framework IOSurface
#import <CoreGraphics/CGDisplayStream.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#include <mach/mach_time.h>
#include <stdio.h>

static int failures;

static void compare(CGDirectDisplayID display, const char *what, const char *got, const char *expected) {
    printf("%s: display %u, %s: %s, expected %s\n", strcmp(got, expected) ? "FAIL" : "PASS", display, what, got, expected);
    failures += strcmp(got, expected) != 0;
}

// The last pixel of a picture: the upper left quarter of each monitor is black.
static void colour(char *text, const void *pixels, size_t size) {
    snprintf(text, 8, "%06x", ((const uint32_t *) pixels)[size / 4 - 1] & 0xffffff);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        CGDirectDisplayID displays[8];
        uint32_t count = 0;
        CGGetActiveDisplayList(8, displays, &count);
        if ((int) count != argc - 1 || displays[0] != CGMainDisplayID()) {
            printf("FAIL: %u displays\n", count);
            return 1;
        }
        for (uint32_t i = 0; i < count; i++) {
            char image[8] = "none", stream[8] = "none";
            char *frame = stream;
            __block uint64_t shown = 0, delivered = 0;
            CGImageRef picture = CGDisplayCreateImage(displays[i]);
            if (picture != NULL) {
                CFDataRef pixels = CGDataProviderCopyData(CGImageGetDataProvider(picture));
                colour(image, CFDataGetBytePtr(pixels), CFDataGetLength(pixels));
                CFRelease(pixels);
                CGImageRelease(picture);
            }
            compare(displays[i], "image", image, strcmp(argv[i + 1], "refused") ? argv[i + 1] : "none");

            dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
            dispatch_semaphore_t arrived = dispatch_semaphore_create(0);
            CGDisplayStreamRef source = CGDisplayStreamCreateWithDispatchQueue(displays[i], 16, 10, 'BGRA', NULL, queue,
                ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
                    if (status != kCGDisplayStreamFrameStatusFrameComplete)
                        return;
                    if (shown == 0) {
                        shown = time;
                        delivered = mach_absolute_time();
                    }
                    colour(frame, IOSurfaceGetBaseAddress(surface), IOSurfaceGetBytesPerRow(surface) * 9 + 16 * 4);
                    dispatch_semaphore_signal(arrived);
                });
            CGError error = CGDisplayStreamStart(source);
            if (error == kCGErrorCannotComplete)
                strcpy(stream, "refused");
            if (error == kCGErrorSuccess) {
                dispatch_semaphore_wait(arrived, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
                CGDisplayStreamStop(source);
                dispatch_sync(queue, ^{});
            }
            compare(displays[i], "stream", stream, argv[i + 1]);
            // The display time is a mach time, and no frame is delivered before it is shown.
            if (delivered != 0) {
                mach_timebase_info_data_t base;
                mach_timebase_info(&base);
                double late = (double) (int64_t) (delivered - shown) * base.numer / base.denom;
                bool right = shown <= delivered && late < NSEC_PER_SEC;
                printf("%s: display %u, frame delivered %.1f ms after its display time\n", right ? "PASS" : "FAIL", displays[i],
                    late / 1e6);
                failures += !right;
            }
        }
    }
    return failures != 0;
}
