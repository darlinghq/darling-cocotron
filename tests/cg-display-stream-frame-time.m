// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// kCGDisplayStreamMinimumFrameTime is the least time between two frames. A screen that changes at about that rate loses no
// frames to it, a frame shows the newest picture and not one from a queue, the last picture before the screen is still
// arrives, and a stop does not wait for a frame that is held back. The argument is the number of pictures that the screen
// shows to each stream, 30 in a second and numbered by their colour. Run it with
//     tests/coregraphics-portal-displays/run.py GUEST-BINARY rate
// Exits 0 when all is as expected.
//
// Build with darling-skills guest-cc.sh:
//     guest-cc.sh -a x86_64 -o cg-display-stream-frame-time cg-display-stream-frame-time.m -framework Foundation
//         -framework CoreGraphics -framework IOSurface
#import <CoreGraphics/CGDisplayStream.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

#define PICTURE_TIME 0.0332 // of the source

static int failures;
static unsigned frames, last;
static double first, latest, behind, stopTime;

static void expect(BOOL ok, const char *what, double value) {
    printf("%s: %s: %.1f\n", ok ? "PASS" : "FAIL", what, value);
    failures += !ok;
}

static double seconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec + now.tv_nsec / 1e9;
}

// Runs a stream for some seconds and notes how many pictures its frames were behind the screen at most.
static void run(double frameTime, double duration) {
    NSDictionary *properties = [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: frameTime]
                                                           forKey: (NSString *) kCGDisplayStreamMinimumFrameTime];
    dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
    frames = last = 0;
    first = latest = behind = 0;
    CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), 16, 10, 'BGRA',
        (CFDictionaryRef) properties, queue,
        ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
            if (status != kCGDisplayStreamFrameStatusFrameComplete)
                return;
            latest = seconds();
            last = *(uint32_t *) IOSurfaceGetBaseAddress(surface) & 0xffffff;
            if (frames++ == 0)
                first = latest - last * PICTURE_TIME;
            behind = MAX(behind, (latest - first) / PICTURE_TIME - last);
        });
    if (CGDisplayStreamStart(stream) != kCGErrorSuccess)
        expect(NO, "the stream does not start, frame time", frameTime);
    usleep(duration * 1000000);
    stopTime = seconds();
    CGDisplayStreamStop(stream);
    stopTime = seconds() - stopTime;
    dispatch_sync(queue, ^{});
    CFRelease(stream);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        unsigned pictures = argc > 1 ? atoi(argv[1]) : 0;
        double shown = pictures * PICTURE_TIME;

        run(1.0 / 30, shown + 1);
        expect(frames >= pictures * 9 / 10, "frames at the rate of the screen", frames);
        // One frame may be handled a little late, which moves the ends of the time measured.
        expect(frames <= (latest - first) * 30 + 2, "seconds that they took", latest - first);
        expect(last == pictures, "the last picture", last);

        // Pictures from a queue would be further behind with every frame. The last one may wait while the screen is still.
        run(0.2, shown - 0.3);
        expect(frames >= 10, "frames at 5 in a second", frames);
        expect(behind < 3, "pictures behind the screen", behind);

        // The last picture comes at `shown` and is held until 4 s; nothing follows that could end the wait.
        run(1, shown + 0.2);
        expect(frames > 0 && last < pictures, "the picture before the one that waits", last);
        expect(stopTime < 0.2, "milliseconds that the stop took", stopTime * 1000);
    }
    return failures != 0;
}
