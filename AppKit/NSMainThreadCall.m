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

#import "NSMainThreadCall.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSThread.h>

#ifndef DARLING_NO_LIBDISPATCH
#import <dispatch/dispatch.h>

void NSPerformFunctionOnMainThread(void (*function)(void *context), void *context, BOOL wait) {
    if (wait)
        dispatch_sync_f(dispatch_get_main_queue(), context, function);
    else
        dispatch_async_f(dispatch_get_main_queue(), context, function);
}
#else
// The function and its context, as the receiver of the perform.
@interface NSMainThreadCall : NSObject {
@public
    void (*function)(void *context);
    void *context;
}
- (void) run;
@end

@implementation NSMainThreadCall
- (void) run {
    function(context);
}
@end

void NSPerformFunctionOnMainThread(void (*function)(void *context), void *context, BOOL wait) {
    NSMainThreadCall *call = [[NSMainThreadCall alloc] init];
    call->function = function;
    call->context = context;
    [call performSelectorOnMainThread: @selector(run)
                           withObject: nil
                        waitUntilDone: wait
                                modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
    [call release];
}
#endif /* DARLING_NO_LIBDISPATCH */
