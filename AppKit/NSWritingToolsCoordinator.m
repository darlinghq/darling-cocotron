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
        // NSWritingToolsResultDefault, the value macOS 26.7.3 reports for a new coordinator.
        _preferredResultOptions = 0;
        // GUESS: the page of includesTextListMarkers states no default.
        _includesTextListMarkers = NO;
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

// QUIRK: although Writing Tools are unavailable, the behavior and the result options are the preferred
// ones, with the defaults resolved to NSWritingToolsBehaviorComplete and to all four result types. Not
// documented. Evidence: black-box observation on macOS 26.7.3 on a machine without Writing Tools (tier 2).
// Test: tests/appkit-writing-tools-coordinator.m
- (NSWritingToolsBehavior) behavior {
    return _preferredBehavior == NSWritingToolsBehaviorDefault ? NSWritingToolsBehaviorComplete : _preferredBehavior;
}

// Without a session the coordinator stays in the state it starts in, inactive, which macOS numbers 0.
- (NSWritingToolsCoordinatorState) state {
    return 0;
}

- (NSWritingToolsResultOptions) preferredResultOptions {
    return _preferredResultOptions;
}

- (void) setPreferredResultOptions: (NSWritingToolsResultOptions) options {
    _preferredResultOptions = options;
}

// The four result types: plain text, rich text, lists and tables. See the QUIRK comment at -behavior.
- (NSWritingToolsResultOptions) resultOptions {
    return _preferredResultOptions ? _preferredResultOptions : 0xf;
}

- (BOOL) includesTextListMarkers {
    return _includesTextListMarkers;
}

- (void) setIncludesTextListMarkers: (BOOL) flag {
    _includesTextListMarkers = flag;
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

@implementation NSWritingToolsCoordinatorAnimationParameters

// There is no Writing Tools service and therefore no pending animation.
- (CGFloat) duration {
    return 0;
}

- (CGFloat) delay {
    return 0;
}

#if __BLOCKS__
- (void (^)(float)) progressHandler {
    return NS_EXTRA(NSWritingToolsCoordinatorAnimationParameters, self)->_progressHandler;
}

- (void) setProgressHandler: (void (^)(float)) handler {
    id copy = [handler copy];
    [NS_EXTRA(NSWritingToolsCoordinatorAnimationParameters, self)->_progressHandler release];
    NS_EXTRA(NSWritingToolsCoordinatorAnimationParameters, self)->_progressHandler = copy;
}

- (void (^)(void)) completionHandler {
    return NS_EXTRA(NSWritingToolsCoordinatorAnimationParameters, self)->_completionHandler;
}

- (void) setCompletionHandler: (void (^)(void)) handler {
    id copy = [handler copy];
    [NS_EXTRA(NSWritingToolsCoordinatorAnimationParameters, self)->_completionHandler release];
    NS_EXTRA(NSWritingToolsCoordinatorAnimationParameters, self)->_completionHandler = copy;
}
#endif

- (void) dealloc {
#if __BLOCKS__
    if (NS_EXTRA_ALLOCATED(NSWritingToolsCoordinatorAnimationParameters, self)) {
        [NS_EXTRA(NSWritingToolsCoordinatorAnimationParameters, self)->_progressHandler release];
        [NS_EXTRA(NSWritingToolsCoordinatorAnimationParameters, self)->_completionHandler release];
    }
#endif
    NS_EXTRA_FREE(NSWritingToolsCoordinatorAnimationParameters, self);
    [super dealloc];
}

@end
