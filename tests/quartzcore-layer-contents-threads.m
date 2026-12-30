// Copyright (C) 2026 Lubos Dolezel
//
// Core Animation promises not to corrupt its data when several threads use it at once (+[CATransaction lock]). Two
// threads set the contents of one layer here. Every object set has to be released once, and no surface may count as in
// use when the layer has given it up. The same goes for the masks of a layer. No window is needed.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdio.h>

enum { OBJECTS = 100000, MASKS = 50000, ROUNDS = 20000 };

// Counts its owners and stays in memory without any, so that a release too many is counted and does no harm.
@interface Contents : NSObject {
@public
    int owners;
}
@end

static int tooMany;

@implementation Contents
- (id) retain {
    __atomic_add_fetch(&owners, 1, __ATOMIC_ACQ_REL);
    return self;
}
- (oneway void) release {
    if (__atomic_sub_fetch(&owners, 1, __ATOMIC_ACQ_REL) == -1)
        __atomic_add_fetch(&tooMany, 1, __ATOMIC_ACQ_REL);
}
@end

static int masksGone;

@interface Mask : CALayer
@end

@implementation Mask
- (void) dealloc {
    __atomic_add_fetch(&masksGone, 1, __ATOMIC_ACQ_REL);
    [super dealloc];
}
@end

static CALayer *layer;
static Mask *masks[2][MASKS];
static CALayer *shared; // a mask that both threads set
static int looseMasks;
static Contents *objects[2][OBJECTS];
static IOSurfaceRef surfaces[2];
static int ready, arrived;

// Both threads leave this together.
static void meet(int round) {
    __atomic_add_fetch(&arrived, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&arrived, __ATOMIC_ACQUIRE) < 2 * (round + 1))
        ;
}

static void *setContents(void *argument) {
    int thread = (int) (long) argument;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    __atomic_add_fetch(&ready, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&ready, __ATOMIC_ACQUIRE) < 2)
        ;
    for (int i = 0; i < OBJECTS; i++)
        [layer setContents: objects[thread][i]];
    [CATransaction flush];
    for (int i = 0; i < OBJECTS; i++)
        [layer setContents: (id) surfaces[(i + thread) & 1]];
    for (int i = 0; i < MASKS; i++) {
        [layer setMask: masks[thread][i]];
        [masks[thread][i] release];
    }
    // Both set the same mask at once, the first of them sees after it whether the mask belongs to the layer, and takes it
    // out again.
    for (int i = 0; i < ROUNDS; i++) {
        meet(3 * i);
        [layer setMask: shared];
        meet(3 * i + 1);
        if (thread == 0) {
            looseMasks += [layer mask] != shared || [shared superlayer] != layer;
            [layer setMask: nil];
        }
        meet(3 * i + 2);
    }
    [CATransaction flush];
    [pool drain];
    return NULL;
}

static int expect(const char *what, long got, long wanted) {
    printf("%s %s: %ld, expected %ld\n", got == wanted ? "PASS" : "FAIL", what, got, wanted);
    return got != wanted;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSNumber *side = [NSNumber numberWithInt: 16];
    NSDictionary *properties = [NSDictionary dictionaryWithObjectsAndKeys: side, (id) kIOSurfaceWidth, side,
            (id) kIOSurfaceHeight, [NSNumber numberWithInt: 4], (id) kIOSurfaceBytesPerElement, nil];
    int failed = 0;

    for (int thread = 0; thread < 2; thread++) {
        surfaces[thread] = IOSurfaceCreate((CFDictionaryRef) properties);
        for (int i = 0; i < OBJECTS; i++)
            objects[thread][i] = [Contents alloc];
        for (int i = 0; i < MASKS; i++)
            masks[thread][i] = [Mask new];
    }
    layer = [CALayer new];
    shared = [CALayer new];

    pthread_t other;
    pthread_create(&other, NULL, setContents, (void *) 1L);
    setContents((void *) 0L);
    pthread_join(other, NULL);

    long kept = 0;
    for (int thread = 0; thread < 2; thread++)
        for (int i = 0; i < OBJECTS; i++)
            kept += objects[thread][i]->owners > 0;
    failed += expect("objects released too often", tooMany, 0);
    failed += expect("objects still held", kept, 0);

    id shown = [layer contents];
    failed += expect("the contents are one of the surfaces", shown == (id) surfaces[0] || shown == (id) surfaces[1], 1);
    [layer setContents: nil];
    [CATransaction flush];
    failed += expect("uses of the first surface", IOSurfaceGetUseCount(surfaces[0]), 0);
    failed += expect("uses of the second surface", IOSurfaceGetUseCount(surfaces[1]), 0);

    [layer setMask: nil];
    [CATransaction flush];
    [pool drain];
    pool = [NSAutoreleasePool new];
    // The main thread's own masks may wait for its run loop.
    for (int i = 0; i < 100 && masksGone < 2 * MASKS; i++)
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
    failed += expect("masks deallocated", masksGone, 2 * MASKS);
    failed += expect("rounds in which the mask set by both was not the layer's", looseMasks, 0);
    failed += expect("owners of that mask", [shared retainCount], 1);

    printf(failed ? "FAILED %d\n" : "ALL PASSED\n", failed);
    [pool drain];
    return failed != 0;
}
