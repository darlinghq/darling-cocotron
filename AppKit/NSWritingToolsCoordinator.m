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

#import <AppKit/NSWritingToolsCoordinator.h>
#import <objc/runtime.h>

@implementation NSWritingToolsCoordinator

+ (BOOL) isWritingToolsAvailable {
    return NO;
}

- (instancetype) initWithDelegate: (id<NSWritingToolsCoordinatorDelegate>) delegate {
    if ((self = [super init])) {
        objc_storeWeak((id *) &_delegate, delegate);
        _preferredBehavior = NSWritingToolsBehaviorDefault;
    }
    return self;
}

- (void) dealloc {
    objc_storeWeak((id *) &_delegate, nil);
    objc_storeWeak((id *) &_view, nil);
    objc_storeWeak((id *) &_effectContainerView, nil);
    objc_storeWeak((id *) &_decorationContainerView, nil);
    [super dealloc];
}

- (id<NSWritingToolsCoordinatorDelegate>) delegate {
    return objc_loadWeak((id *) &_delegate);
}

- (NSView *) view {
    return objc_loadWeak((id *) &_view);
}

- (void) _setView: (NSView *) view {
    objc_storeWeak((id *) &_view, view);
}

- (NSView *) effectContainerView {
    return objc_loadWeak((id *) &_effectContainerView);
}

- (void) setEffectContainerView: (NSView *) view {
    objc_storeWeak((id *) &_effectContainerView, view);
}

- (NSView *) decorationContainerView {
    return objc_loadWeak((id *) &_decorationContainerView);
}

- (void) setDecorationContainerView: (NSView *) view {
    objc_storeWeak((id *) &_decorationContainerView, view);
}

- (NSWritingToolsBehavior) preferredBehavior {
    return _preferredBehavior;
}

- (void) setPreferredBehavior: (NSWritingToolsBehavior) behavior {
    _preferredBehavior = behavior;
}

- (NSWritingToolsBehavior) behavior {
    return NSWritingToolsBehaviorNone;
}

// No Writing Tools session can exist, so there is nothing to stop or to keep up to date.
- (void) stopWritingTools {
}

- (void) updateRange: (NSRange) range
                    withText: (NSAttributedString *) replacementText
                      reason: (NSWritingToolsCoordinatorTextUpdateReason) reason
    forContextWithIdentifier: (NSUUID *) contextID
{
}

- (void) updateForReflowedTextInContextWithIdentifier: (NSUUID *) contextID {
}

@end
