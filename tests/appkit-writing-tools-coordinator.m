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
// Writing Tools are unavailable; the view owns its coordinator, the coordinator refers back weakly and
// serves one view at a time. Built without ARC.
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
        EXPECT([coordinator behavior] == NSWritingToolsBehaviorNone);
        [coordinator setPreferredBehavior: NSWritingToolsBehaviorComplete];
        EXPECT([coordinator preferredBehavior] == NSWritingToolsBehaviorComplete);
        EXPECT([coordinator behavior] == NSWritingToolsBehaviorNone);
        [coordinator stopWritingTools];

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
            EXPECT([first writingToolsCoordinator] == nil);
            EXPECT([second writingToolsCoordinator] == one);
            EXPECT([one view] == second);

            [second setWritingToolsCoordinator: two];
            EXPECT([one view] == nil);
            EXPECT([two view] == second);

            [second setWritingToolsCoordinator: nil];
            EXPECT([second writingToolsCoordinator] == nil);
            EXPECT([two view] == nil);

            [one release];
            [two release];
            EXPECT(g_coordinatorsFreed == 3);

            Coordinator *last = [[Coordinator alloc] initWithDelegate: nil];
            [first setWritingToolsCoordinator: last];
            [last release];
            [first release];
            [second release];
        }
        EXPECT(g_coordinatorsFreed == 4);
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
