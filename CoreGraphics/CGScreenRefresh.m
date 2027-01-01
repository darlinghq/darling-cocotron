/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <CoreGraphics/CGRemoteOperation.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSValue.h>
#include <pthread.h>
#include <stdlib.h>

// The registered refresh and move callbacks, as (callback, userInfo) pairs. No backend
// reports screen refreshes or screen moves, so they are never called.
static NSMutableArray *g_refreshCallbacks;

static void createRefreshCallbacks(void) {
    g_refreshCallbacks = [[NSMutableArray alloc] init];
}

static NSMutableArray *refreshCallbacks(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, createRefreshCallbacks);
    return g_refreshCallbacks;
}

static NSArray *refreshEntry(CGScreenRefreshCallback callback, void *userInfo) {
    return [NSArray arrayWithObjects: [NSValue valueWithPointer: (void *) callback],
              [NSValue valueWithPointer: userInfo], nil];
}

CGError CGRegisterScreenRefreshCallback(CGScreenRefreshCallback callback, void *userInfo) {
    if (callback == NULL)
        return kCGErrorSuccess;
    NSMutableArray *callbacks = refreshCallbacks();
    @synchronized(callbacks) {
        NSArray *entry = refreshEntry(callback, userInfo);
        if (![callbacks containsObject: entry])
            [callbacks addObject: entry];
    }
    return kCGErrorSuccess;
}

void CGUnregisterScreenRefreshCallback(CGScreenRefreshCallback callback, void *userInfo) {
    NSMutableArray *callbacks = refreshCallbacks();
    @synchronized(callbacks) {
        [callbacks removeObject: refreshEntry(callback, userInfo)];
    }
}

static NSMutableArray *g_moveCallbacks;

static void createMoveCallbacks(void) {
    g_moveCallbacks = [[NSMutableArray alloc] init];
}

static NSMutableArray *moveCallbacks(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, createMoveCallbacks);
    return g_moveCallbacks;
}

static NSArray *moveEntry(CGScreenUpdateMoveCallback callback, void *userInfo) {
    return [NSArray arrayWithObjects: [NSValue valueWithPointer: (void *) callback],
              [NSValue valueWithPointer: userInfo], nil];
}

CGError CGScreenRegisterMoveCallback(CGScreenUpdateMoveCallback callback, void *userInfo) {
    if (callback == NULL)
        return kCGErrorSuccess;
    NSMutableArray *callbacks = moveCallbacks();
    @synchronized(callbacks) {
        NSArray *entry = moveEntry(callback, userInfo);
        if (![callbacks containsObject: entry])
            [callbacks addObject: entry];
    }
    return kCGErrorSuccess;
}

void CGScreenUnregisterMoveCallback(CGScreenUpdateMoveCallback callback, void *userInfo) {
    NSMutableArray *callbacks = moveCallbacks();
    @synchronized(callbacks) {
        [callbacks removeObject: moveEntry(callback, userInfo)];
    }
}

// The window system reports no screen updates, so a wait for them can never be satisfied. Instead of
// blocking for ever, the waits answer kCGErrorCannotComplete and hand back no rectangles.
// GUESS: the error code is not observed on macOS (a wait there blocks until the window server reports an
// update, which a test cannot provoke); it is the documented code for an operation that could not be done.
CGError CGWaitForScreenRefreshRects(CGRect **rects, uint32_t *count) {
    if (rects != NULL)
        *rects = NULL;
    if (count != NULL)
        *count = 0;
    return kCGErrorCannotComplete;
}

CGError CGWaitForScreenUpdateRects(CGScreenUpdateOperation requestedOperations,
                                   CGScreenUpdateOperation *currentOperation, CGRect **rects, size_t *rectCount,
                                   CGScreenUpdateMoveDelta *delta)
{
    (void) requestedOperations;
    if (currentOperation != NULL)
        *currentOperation = kCGScreenUpdateOperationRefresh;
    if (rects != NULL)
        *rects = NULL;
    if (rectCount != NULL)
        *rectCount = 0;
    if (delta != NULL)
        delta->dX = delta->dY = 0;
    return kCGErrorCannotComplete;
}

// Rectangle arrays come from the waits above, which never return one; a NULL array is accepted.
void CGReleaseScreenRefreshRects(CGRect *rects) {
    free(rects);
}
