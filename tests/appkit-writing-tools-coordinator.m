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

// https://developer.apple.com/documentation/appkit/nswritingtoolscoordinator
// https://developer.apple.com/documentation/appkit/nsview/writingtoolscoordinator
// Writing Tools are unavailable; the view owns its coordinator and the coordinator refers back weakly to
// the view that was assigned it last, as on macOS 26.7.3. Built without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static int g_delegatesFreed, g_coordinatorsFreed;
@interface Delegate : NSObject
@end
@implementation Delegate
- (void) dealloc { g_delegatesFreed++; [super dealloc]; }
@end

// Hands its coordinator to another view while it is being deallocated.
@interface HandOffView : NSView {
  @public
    NSView *_heir;
}
@end
@implementation HandOffView
- (void) dealloc {
    [_heir setWritingToolsCoordinator: [self writingToolsCoordinator]];
    [super dealloc];
}
@end

@interface Coordinator : NSWritingToolsCoordinator
@end
@implementation Coordinator
- (void) dealloc { g_coordinatorsFreed++; [super dealloc]; }
@end

static NSView *newView(void) {
    return [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
}

int main(void) {
    @autoreleasepool {
        EXPECT(![NSWritingToolsCoordinator isWritingToolsAvailable]);

        Delegate *delegate = [[Delegate alloc] init];
        Coordinator *coordinator;
        @autoreleasepool {
            coordinator = [[Coordinator alloc] initWithDelegate: (id) delegate];
            EXPECT((id) [coordinator delegate] == delegate);
        }
        [delegate release];
        EXPECT(g_delegatesFreed == 1);
        EXPECT([coordinator delegate] == nil);

        EXPECT([coordinator view] == nil);
        EXPECT([coordinator effectContainerView] == nil);
        EXPECT([coordinator decorationContainerView] == nil);
        EXPECT([coordinator preferredBehavior] == NSWritingToolsBehaviorDefault);
        EXPECT([coordinator behavior] == NSWritingToolsBehaviorComplete);
        [coordinator setPreferredBehavior: NSWritingToolsBehaviorNone];
        EXPECT([coordinator behavior] == NSWritingToolsBehaviorNone);
        [coordinator setPreferredBehavior: NSWritingToolsBehaviorLimited];
        EXPECT([coordinator preferredBehavior] == NSWritingToolsBehaviorLimited);
        EXPECT([coordinator behavior] == NSWritingToolsBehaviorLimited);
        [coordinator stopWritingTools];

        EXPECT([coordinator state] == 0);
        EXPECT([coordinator preferredResultOptions] == 0);
        EXPECT([coordinator resultOptions] == 15);
        EXPECT(![coordinator includesTextListMarkers]);
        [coordinator setPreferredResultOptions: 6];
        EXPECT([coordinator preferredResultOptions] == 6);
        EXPECT([coordinator resultOptions] == 6);
        [coordinator setIncludesTextListMarkers: YES];
        EXPECT([coordinator includesTextListMarkers]);

        NSUUID *contextID = [NSUUID UUID];
        NSAttributedString *text = [[[NSAttributedString alloc] initWithString: @"typed"] autorelease];
        [coordinator updateRange: NSMakeRange(0, 3)
                        withText: text
                          reason: (NSWritingToolsCoordinatorTextUpdateReason) 0
        forContextWithIdentifier: contextID];
        [coordinator updateForReflowedTextInContextWithIdentifier: contextID];
        EXPECT([coordinator state] == 0);

        @autoreleasepool {
            NSView *effect = newView(), *decoration = newView();
            [coordinator setEffectContainerView: effect];
            [coordinator setDecorationContainerView: decoration];
            EXPECT([coordinator effectContainerView] == effect);
            EXPECT([coordinator decorationContainerView] == decoration);
            [effect release];
            [decoration release];
        }
        EXPECT([coordinator effectContainerView] == nil);
        EXPECT([coordinator decorationContainerView] == nil);

        // The view keeps the coordinator alive and drops it when it goes away.
        NSView *view = newView();
        EXPECT([view writingToolsCoordinator] == nil);
        @autoreleasepool {
            [view setWritingToolsCoordinator: coordinator];
            [view setWritingToolsCoordinator: coordinator];
            EXPECT([view writingToolsCoordinator] == coordinator);
            EXPECT([coordinator view] == view);
        }
        [coordinator release];
        EXPECT(g_coordinatorsFreed == 0);
        [coordinator retain];
        @autoreleasepool {
            [view release];
        }
        EXPECT([coordinator view] == nil);
        EXPECT(g_coordinatorsFreed == 0);
        [coordinator release];
        EXPECT(g_coordinatorsFreed == 1);

        // Moving, replacing and clearing.
        @autoreleasepool {
            NSView *first = newView(), *second = newView();
            Coordinator *one = [[Coordinator alloc] initWithDelegate: nil], *two = [[Coordinator alloc] initWithDelegate: nil];
            [first setWritingToolsCoordinator: one];
            [second setWritingToolsCoordinator: one];
            EXPECT([first writingToolsCoordinator] == one);
            EXPECT([second writingToolsCoordinator] == one);
            EXPECT([one view] == second);

            [second setWritingToolsCoordinator: two];
            EXPECT([one view] == second);
            EXPECT([two view] == second);

            [second setWritingToolsCoordinator: nil];
            EXPECT([second writingToolsCoordinator] == nil);
            EXPECT([two view] == second);

            [one release];
            [two release];
            EXPECT(g_coordinatorsFreed == 2);

            Coordinator *last = [[Coordinator alloc] initWithDelegate: nil];
            [first setWritingToolsCoordinator: last];
            [last release];
            [first release];
            [second release];
        }
        EXPECT(g_coordinatorsFreed == 4);

        @autoreleasepool {
            NSView *heir = newView();
            HandOffView *dying = [[HandOffView alloc] initWithFrame: NSZeroRect];
            Coordinator *handed = [[Coordinator alloc] initWithDelegate: nil];
            dying->_heir = heir;
            @autoreleasepool {
                [dying setWritingToolsCoordinator: handed];
                [handed release];
            }
            @autoreleasepool {
                [dying release];
            }
            EXPECT([heir writingToolsCoordinator] == handed);
            EXPECT([handed view] == heir);
            EXPECT(g_coordinatorsFreed == 4);
            [heir release];
        }
        EXPECT(g_coordinatorsFreed == 5);
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
