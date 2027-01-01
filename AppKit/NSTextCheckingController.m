/*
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

#import <AppKit/NSTextCheckingController.h>
#import "NSStubForwarding-Private.h"
#import <objc/runtime.h>

static char textCheckingControllerKey;

@implementation NSTextCheckingController

- (instancetype) initWithClient: (id) client {
    self = [super init];
    if (self != nil)
        _client = client;
    return self;
}

- (id) client {
    return _client;
}

// An application sends this in every launch run; there is no checking state to drop, so it does nothing.
- (void) invalidate {
}

// The documented methods (didChangeTextInRange:, checkTextInRange:types:options:, validAnnotations,
// menuAtIndex:clickedOnSelection:effectiveRange:, spellCheckerDocumentTag) are not implemented; they go to the stub forwarding
// below, which logs once per selector and answers nil or 0.
NS_STUB_FORWARDING

@end

@implementation NSTextView (NSTextCheckingController)

- (NSTextCheckingController *) textCheckingController {
    NSTextCheckingController *controller = objc_getAssociatedObject(self, &textCheckingControllerKey);
    if (controller == nil) {
        controller = [[[NSTextCheckingController alloc] initWithClient: self] autorelease];
        objc_setAssociatedObject(self, &textCheckingControllerKey, controller, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return controller;
}

@end
