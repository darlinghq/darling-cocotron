/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import "NSKillRing-Private.h"
#import <Foundation/NSString.h>
#import <Foundation/NSLock.h>
#include <pthread.h>

// QUIRK: the ring behaves as follows, none of it documented. Before
// _NSInitializeKillRing() every function is a no-op and the yank returns nil.
// Afterwards appends accumulate in the current entry until a new sequence
// starts or a yank (or the "yanked" state) happens; a new sequence makes the
// current entry empty; a yank returns the current entry (empty when nothing
// was killed) every time, it does not step to older entries.
// Evidence: black-box observation on macOS 26.7.3 (tier 2), probes calling the
// functions through dlsym. Test: appkit-kill-ring.m (test_quirk_* checks).

static NSLock *killRingLock;
static NSMutableString *currentEntry; // nil until initialised
static BOOL nextAppendStartsNewEntry;

static pthread_once_t lockKillRingOnce = PTHREAD_ONCE_INIT;

static void lockKillRingInit(void) {
    killRingLock = [[NSLock alloc] init];
}

static void lockKillRing(void) {
    pthread_once(&lockKillRingOnce, lockKillRingInit);
    [killRingLock lock];
}

void _NSInitializeKillRing(void) {
    lockKillRing();
    if (currentEntry == nil)
        currentEntry = [[NSMutableString alloc] init];
    [killRingLock unlock];
}

void _NSAppendToKillRing(NSString *text) {
    lockKillRing();
    if (currentEntry != nil) {
        if (nextAppendStartsNewEntry) {
            [currentEntry setString: @""];
            nextAppendStartsNewEntry = NO;
        }
        [currentEntry appendString: text];
    }
    [killRingLock unlock];
}

void _NSPrependToKillRing(NSString *text) {
    lockKillRing();
    if (currentEntry != nil) {
        if (nextAppendStartsNewEntry) {
            [currentEntry setString: @""];
            nextAppendStartsNewEntry = NO;
        }
        [currentEntry insertString: text atIndex: 0];
    }
    [killRingLock unlock];
}

void _NSNewKillRingSequence(void) {
    lockKillRing();
    if (currentEntry != nil) {
        [currentEntry setString: @""];
        nextAppendStartsNewEntry = NO;
    }
    [killRingLock unlock];
}

void _NSSetKillRingToYankedState(void) {
    lockKillRing();
    nextAppendStartsNewEntry = YES;
    [killRingLock unlock];
}

// Makes the next kill add to the current entry: it undoes a yank's and
// _NSSetKillRingToYankedState()'s start of a new entry. Observed on macOS
// 26.7.3 (black-box): after a yank, _NSSetKillRingToYankedState() and this, an
// append adds to the yanked entry; without this, it starts a new entry.
// Test: tests/appkit-webkit-private-functions.m
void _NSResetKillRingOperationFlag(void) {
    lockKillRing();
    nextAppendStartsNewEntry = NO;
    [killRingLock unlock];
}

NSString *_NSYankFromKillRing(void) {
    NSString *result = nil;

    lockKillRing();
    if (currentEntry != nil) {
        result = [[currentEntry copy] autorelease];
        nextAppendStartsNewEntry = YES;
    }
    [killRingLock unlock];
    return result;
}
