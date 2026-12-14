/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import "NSStubForwarding-Private.h"
#import <dispatch/dispatch.h>
#include <pthread.h>

static NSMutableSet *stubLoggedClasses;
static pthread_once_t NSStubLogUnimplementedOnceOnce = PTHREAD_ONCE_INIT;

static void NSStubLogUnimplementedOnceInit(void) {
    stubLoggedClasses = [[NSMutableSet alloc] init];
}

void NSStubLogUnimplementedOnce(Class cls, SEL selector) {
    pthread_once(&NSStubLogUnimplementedOnceOnce, NSStubLogUnimplementedOnceInit);
    @synchronized(stubLoggedClasses) {
        if ([stubLoggedClasses containsObject: cls])
            return;
        [stubLoggedClasses addObject: cls];
    }
    NSLog(@"Stub called: %@ in %@ (further calls to this class are not stubLoggedClasses)",
          NSStringFromSelector(selector), cls);
}

NSMethodSignature *NSStubSignatureForSelector(SEL selector) {
    const char *name = sel_getName(selector);
    NSUInteger colons = 0;
    for (const char *c = name; *c != '\0'; c++)
        if (*c == ':')
            colons++;
    // "@@:" is an object result, self and _cmd, then one object per argument.
    NSMutableString *types = [NSMutableString stringWithString: @"@@:"];
    for (NSUInteger i = 0; i < colons; i++)
        [types appendString: @"@"];
    return [NSMethodSignature signatureWithObjCTypes: [types UTF8String]];
}
