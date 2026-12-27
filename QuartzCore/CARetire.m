// Copyright (C) 2026 Lubos Dolezel

#import "CARetire.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSThread.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const void *object;
    uint64_t newestFrame; // the newest frame begun when the object was given up
    BOOL isCF;
    BOOL fromMainThread;
} CARetired;

enum { kMaxOpenFrames = 128 };

// Held for a few instructions only: never while anything is released, drawn or called.
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static uint64_t newestFrame;
static uint64_t openFrames[kMaxOpenFrames]; // oldest first
static unsigned openCount, unnumbered;
static CARetired *retired; // in the order given up
static size_t retiredCount, retiredCapacity;

static void release(CARetired entry) {
    if (entry.isCF)
        CFRelease(entry.object);
    else
        [(id) entry.object release];
}

// What the main thread gave up is not deallocated on another thread just because a frame ran there. It waits in a list
// of its own until the main thread comes through here again, or its run loop wakes for it.
static CARetired *forMain;
static size_t forMainCount, forMainCapacity;
static BOOL wakePending;

typedef struct {
    CARetired *entries;
    size_t count;
} CARetiredList;

// Called with the lock held.
static CARetiredList takeForMain(void) {
    CARetiredList list = {forMain, forMainCount};
    forMain = NULL;
    forMainCount = forMainCapacity = 0;
    return list;
}

static void releaseList(CARetired *entries, size_t count) {
    for (size_t i = 0; i < count; i++)
        release(entries[i]);
    free(entries);
}

@interface CARetiredWaker : NSObject
+ (void) releaseWaiting;
@end

@implementation CARetiredWaker
+ (void) releaseWaiting {
    pthread_mutex_lock(&lock);
    wakePending = NO;
    CARetiredList list = takeForMain();
    pthread_mutex_unlock(&lock);
    releaseList(list.entries, list.count);
}
@end

// Releases what a frame on another thread leaves to the main thread's entries, and the rest at once.
static void releaseOffMainThread(CARetired *entries, size_t count) {
    BOOL wake = NO;
    size_t rest = 0;

    pthread_mutex_lock(&lock);
    for (size_t i = 0; i < count; i++) {
        if (!entries[i].fromMainThread) {
            entries[rest++] = entries[i];
            continue;
        }
        if (forMainCount == forMainCapacity) {
            size_t capacity = forMainCapacity != 0 ? forMainCapacity * 2 : 32;
            CARetired *grown = realloc(forMain, capacity * sizeof(CARetired));
            if (grown == NULL)
                continue; // leaked: it must not be released here
            forMain = grown;
            forMainCapacity = capacity;
        }
        forMain[forMainCount++] = entries[i];
    }
    if (forMainCount != 0 && !wakePending)
        wake = wakePending = YES;
    pthread_mutex_unlock(&lock);

    releaseList(entries, rest);
    if (wake) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [CARetiredWaker performSelectorOnMainThread: @selector(releaseWaiting)
                                         withObject: nil
                                      waitUntilDone: NO
                                              modes: [NSArray arrayWithObjects: NSDefaultRunLoopMode,
                                                                                NSRunLoopCommonModes,
                                                                                @"NSModalPanelRunLoopMode", nil]];
        [pool drain];
    }
}

// Called with the lock held; gives it up.
static void retireAndUnlock(const void *object, BOOL isCF) {
    CARetiredList waiting = {NULL, 0};
    if (forMainCount != 0 && [NSThread isMainThread])
        waiting = takeForMain();

    CARetired entry = {object, newestFrame, isCF, NO};
    if (object == NULL || (openCount == 0 && unnumbered == 0)) {
        pthread_mutex_unlock(&lock);
        if (object != NULL)
            release(entry);
        releaseList(waiting.entries, waiting.count);
        return;
    }

    if (retiredCount == retiredCapacity) {
        size_t capacity = retiredCapacity != 0 ? retiredCapacity * 2 : 32;
        CARetired *grown = realloc(retired, capacity * sizeof(CARetired));
        if (grown == NULL) {
            // Leak it rather than free what a frame may be reading.
            pthread_mutex_unlock(&lock);
            releaseList(waiting.entries, waiting.count);
            return;
        }
        retired = grown;
        retiredCapacity = capacity;
    }
    entry.fromMainThread = [NSThread isMainThread];
    retired[retiredCount++] = entry;
    pthread_mutex_unlock(&lock);
    releaseList(waiting.entries, waiting.count);
}

uint64_t CAFrameBegin(void) {
    uint64_t frame = 0;

    pthread_mutex_lock(&lock);
    if (openCount < kMaxOpenFrames) {
        frame = ++newestFrame;
        openFrames[openCount++] = frame;
    } else {
        unnumbered++; // nothing is released until these have ended
    }
    pthread_mutex_unlock(&lock);
    return frame;
}

void CAFrameEnd(uint64_t frame) {
    CARetired *list = NULL;
    size_t count = 0;

    pthread_mutex_lock(&lock);
    if (frame == 0) {
        unnumbered--;
    } else {
        for (unsigned i = openCount; i-- > 0;) {
            if (openFrames[i] == frame) {
                memmove(&openFrames[i], &openFrames[i + 1], (openCount - i - 1) * sizeof(openFrames[0]));
                openCount--;
                break;
            }
        }
    }

    // A frame can only hold what was given up after it began.
    if (unnumbered == 0) {
        while (count < retiredCount && (openCount == 0 || retired[count].newestFrame < openFrames[0]))
            count++;
    }
    if (count != 0) {
        list = malloc(count * sizeof(CARetired));
        if (list != NULL) {
            memcpy(list, retired, count * sizeof(CARetired));
            memmove(retired, retired + count, (retiredCount - count) * sizeof(CARetired));
            retiredCount -= count;
        }
    }
    const BOOL onMain = [NSThread isMainThread];
    CARetiredList waiting = {NULL, 0};
    if (onMain && forMainCount != 0)
        waiting = takeForMain();
    pthread_mutex_unlock(&lock);

    releaseList(waiting.entries, waiting.count);
    if (list != NULL) {
        if (onMain)
            releaseList(list, count);
        else
            releaseOffMainThread(list, count);
    }
}

// The exchange happens under the lock: a frame and another thread may set the same slot, and each old value is
// given up once.
void CAReplaceObject(id *slot, id value) {
    pthread_mutex_lock(&lock);
    id old = *slot;
    *slot = value;
    retireAndUnlock(old, NO);
}

void CAReplaceCFObject(const void **slot, const void *value) {
    pthread_mutex_lock(&lock);
    const void *old = *slot;
    *slot = value;
    retireAndUnlock(old, YES);
}

void CARetireObject(id object) {
    pthread_mutex_lock(&lock);
    retireAndUnlock(object, NO);
}
