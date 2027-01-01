// Copyright (C) 2026 Darling contributors
//
// Core Animation promises not to corrupt its data when several threads use it at once (+[CATransaction lock]). A second
// thread replaces the contents and the colour of a layer here while the main thread has the layer copied: by
// -presentationLayer, and by a transition, which keeps a copy of how the layer looked. No window is needed.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

enum { SECONDS = 4 };

static CALayer *layer;
static int stop;

static void *change(void *ignored) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    for (int i = 0; !__atomic_load_n(&stop, __ATOMIC_ACQUIRE); i++) {
        @autoreleasepool {
            CGContextRef context = CGBitmapContextCreate(NULL, 8, 8, 8, 0, space,
                                                         kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
            CGImageRef picture = CGBitmapContextCreateImage(context);
            CGColorRef color = CGColorCreateGenericRGB((i % 5) / 4.0, 0, 0, 1);
            [layer setContents: (id) picture];
            [layer setBackgroundColor: color];
            CGColorRelease(color);
            CGImageRelease(picture);
            CGContextRelease(context);
        }
    }
    CGColorSpaceRelease(space);
    return NULL;
}

static void run(const char *what, BOOL (^copy)(void)) {
    stop = 0;
    pthread_t thread;
    pthread_create(&thread, NULL, change, NULL);
    int rounds = 0, copies = 0;
    for (NSDate *end = [NSDate dateWithTimeIntervalSinceNow: SECONDS]; [end timeIntervalSinceNow] > 0; rounds++) {
        @autoreleasepool {
            copies += copy();
        }
    }
    __atomic_store_n(&stop, 1, __ATOMIC_RELEASE);
    pthread_join(thread, NULL);
    printf("ok: %s, got a copy in %d of %d rounds\n", what, copies, rounds);
    fflush(stdout);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        int only = argc > 1 ? atoi(argv[1]) : 0; // 1 or 2: that part only
        layer = [CALayer new];

        if (only == 0 || only == 1) {
            // Darling makes a presentation layer for a layer outside of a displayed tree while it has an animation. macOS
            // 26 gives none, so there this part checks nothing.
            CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: @"opacity"];
            [animation setFromValue: [NSNumber numberWithInt: 0]];
            [animation setToValue: [NSNumber numberWithInt: 1]];
            [animation setDuration: 1000];
            [layer addAnimation: animation forKey: @"opacity"];
            run("presentation layers", ^{ return (BOOL) ([layer presentationLayer] != nil); });
            [layer removeAllAnimations];
        }
        if (only == 0 || only == 2)
            run("transitions", ^{
                [layer addAnimation: [CATransition animation] forKey: kCATransition];
                return YES;
            });
        printf("ALL PASSED\n");
        return 0;
    }
}
