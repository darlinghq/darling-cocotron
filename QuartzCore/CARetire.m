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

// What the main thread gave up is not deallocated on another thread just because a frame ran there.
@interface CARetiredList : NSObject {
  @public
    CARetired *entries;
    size_t count;
}
- (void) releaseEntries;
@end

@implementation CARetiredList
- (void) releaseEntries {
    for (size_t i = 0; i < count; i++)
        release(entries[i]);
    free(entries);
    entries = NULL;
    count = 0;
}
@end

static void releaseList(CARetired *list, size_t count) {
    if ([NSThread isMainThread]) {
        for (size_t i = 0; i < count; i++)
            release(list[i]);
        free(list);
        return;
    }

    size_t forMain = 0;
    for (size_t i = 0; i < count; i++) {
        if (list[i].fromMainThread)
            list[forMain++] = list[i];
        else
            release(list[i]);
    }
    if (forMain == 0) {
        free(list);
        return;
    }
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CARetiredList *later = [[CARetiredList new] autorelease];
    later->entries = list;
    later->count = forMain;
    [later performSelectorOnMainThread: @selector(releaseEntries)
                            withObject: nil
                         waitUntilDone: NO
                                 modes: [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSRunLoopCommonModes,
                                                                   @"NSModalPanelRunLoopMode", nil]];
    [pool drain];
}

// Called with the lock held; gives it up.
static void retireAndUnlock(const void *object, BOOL isCF) {
    if (object == NULL) {
        pthread_mutex_unlock(&lock);
        return;
    }

    CARetired entry = {object, newestFrame, isCF, NO};
    if (openCount == 0 && unnumbered == 0) {
        pthread_mutex_unlock(&lock);
        release(entry);
        return;
    }

    if (retiredCount == retiredCapacity) {
        size_t capacity = retiredCapacity != 0 ? retiredCapacity * 2 : 32;
        CARetired *grown = realloc(retired, capacity * sizeof(CARetired));
        if (grown == NULL) {
            // Leak it rather than free what a frame may be reading.
            pthread_mutex_unlock(&lock);
            return;
        }
        retired = grown;
        retiredCapacity = capacity;
    }
    entry.fromMainThread = [NSThread isMainThread];
    retired[retiredCount++] = entry;
    pthread_mutex_unlock(&lock);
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
    pthread_mutex_unlock(&lock);

    if (list != NULL)
        releaseList(list, count);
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
