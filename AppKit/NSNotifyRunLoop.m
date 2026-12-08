/*
 Copyright (C) 2026 Lubos Dolezel

 This file is part of Darling.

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

#import "NSNotifyRunLoop.h"

#if !__BLOCKS__
#include <notify.h>
#include <pthread.h>
#include <stdlib.h>
#include <CoreFoundation/CoreFoundation.h>

typedef struct {
    int token;
    void (*callback)(void *context);
    void *context;
} NSNotifyObservation;

static pthread_mutex_t observationsLock = PTHREAD_MUTEX_INITIALIZER;
static NSNotifyObservation *observations;
static size_t observationCount;
static mach_port_t notifyPort = MACH_PORT_NULL;

static void notifyMessageReceived(CFMachPortRef port, void *message, CFIndex size, void *info) {
    // A notification's message has the registration's token as its ID
    int token = ((mach_msg_header_t *) message)->msgh_id;
    void (*callback)(void *) = NULL;
    void *context = NULL;

    pthread_mutex_lock(&observationsLock);
    for (size_t i = 0; i < observationCount; i++) {
        if (observations[i].token == token) {
            callback = observations[i].callback;
            context = observations[i].context;
            break;
        }
    }
    pthread_mutex_unlock(&observationsLock);

    if (callback != NULL) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        callback(context);
        [pool drain];
    }
}

BOOL _NSObserveNotifyNameOnMainRunLoop(const char *name, void (*callback)(void *context), void *context,
                                       int *outToken) {
    BOOL ok = NO;
    int token;

    pthread_mutex_lock(&observationsLock);
    BOOL first = notifyPort == MACH_PORT_NULL;
    // The first registration makes the port, the others share it
    if (notify_register_mach_port(name, &notifyPort, first ? 0 : NOTIFY_REUSE, &token) == NOTIFY_STATUS_OK) {
        NSNotifyObservation *grown = realloc(observations, sizeof(*observations) * (observationCount + 1));
        if (grown != NULL) {
            observations = grown;
            observations[observationCount].token = token;
            observations[observationCount].callback = callback;
            observations[observationCount].context = context;
            observationCount++;
            ok = YES;
        } else {
            notify_cancel(token);
        }
    }
    pthread_mutex_unlock(&observationsLock);

    if (ok && first) {
        CFMachPortRef machPort = CFMachPortCreateWithPort(NULL, notifyPort, notifyMessageReceived, NULL, NULL);
        CFRunLoopSourceRef source = machPort != NULL ? CFMachPortCreateRunLoopSource(NULL, machPort, 0) : NULL;
        if (source != NULL) {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
            CFRelease(source);
        }
        // The port is served for the life of the process: machPort is not released
    }
    if (ok && outToken != NULL)
        *outToken = token;
    return ok;
}

void _NSCancelNotifyObservation(int token) {
    pthread_mutex_lock(&observationsLock);
    for (size_t i = 0; i < observationCount; i++) {
        if (observations[i].token == token) {
            observations[i] = observations[--observationCount];
            break;
        }
    }
    pthread_mutex_unlock(&observationsLock);
    notify_cancel(token);
}
#endif
