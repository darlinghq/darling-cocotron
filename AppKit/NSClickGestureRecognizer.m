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

#import "NSGestureRecognizer-Private.h"
#import <AppKit/NSClickGestureRecognizer.h>

@implementation NSClickGestureRecognizer

+ (unsigned int) _defaultDelayedEvents {
    return _NSGestureRecognizerDelaysPrimaryMouseButtonEvents;
}

- (NSInteger) numberOfClicksRequired {
    if (!NS_EXTRA(NSClickGestureRecognizer, self)->_numberOfClicksRequiredSet)
        return 1; // GUESS: the default is not documented
    return NS_EXTRA(NSClickGestureRecognizer, self)->_numberOfClicksRequired;
}

- (void) setNumberOfClicksRequired: (NSInteger) count {
    NS_EXTRA(NSClickGestureRecognizer, self)->_numberOfClicksRequired = count;
    NS_EXTRA(NSClickGestureRecognizer, self)->_numberOfClicksRequiredSet = YES;
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end
