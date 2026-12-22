/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <AppKit/NSKeyBindingManager.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSArray.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#include <pthread.h>

@interface NSKeyBindingManager (Private)
- (void) interpretKeyEvents: (NSArray *) eventArray forClient: (id) client;
@end

static char keyBindingDictionaryKey;

// Private AppKit key-binding manager stub. State is kept in an associated
// object so the legacy Objective-C ABI instance size stays unchanged.
@implementation NSKeyBindingManager

+ (NSKeyBindingManager *) sharedKeyBindingManager {
    static NSKeyBindingManager *shared = nil;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

    // made once, by the class first asked
    pthread_mutex_lock(&lock);
    if (shared == nil)
        shared = [[self alloc] init];
    pthread_mutex_unlock(&lock);
    return shared;
}

+ (void) interpretKeyEvents: (NSArray *) eventArray sender: (id) sender {
    [[self sharedKeyBindingManager] interpretKeyEvents: eventArray forClient: sender];
}

- (NSDictionary *) dictionary {
    NSDictionary *dict = objc_getAssociatedObject(self, &keyBindingDictionaryKey);
    return dict ?: [NSDictionary dictionary];
}

- (void) setDictionary: (NSDictionary *) dictionary {
    NSDictionary *copied = [dictionary copy];
    objc_setAssociatedObject(self, &keyBindingDictionaryKey,
                             copied, OBJC_ASSOCIATION_RETAIN);
    [copied release];
}

- (void) interpretKeyEvents: (NSArray *) eventArray forClient: (id) client {
}

- (BOOL) interpretEventAsCommand: (id) event forClient: (id) client {
    return NO;
}

@end
