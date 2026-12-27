// Copyright (C) 2026 Lubos Dolezel
//
// Asking a split view for the possible positions of a divider it does not have, and setting the position of one.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void check_that(BOOL condition, NSString *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", [what UTF8String]);
    failures += !condition;
}

@interface Watcher : NSObject <NSSplitViewDelegate> {
  @public
    int asked, told;
}
@end

@implementation Watcher
- (CGFloat) splitView: (NSSplitView *) splitView constrainMinCoordinate: (CGFloat) position ofSubviewAt: (NSInteger) index {
    asked++;
    return position;
}
- (CGFloat) splitView: (NSSplitView *) splitView constrainMaxCoordinate: (CGFloat) position ofSubviewAt: (NSInteger) index {
    asked++;
    return position;
}
- (CGFloat) splitView: (NSSplitView *) splitView constrainSplitPosition: (CGFloat) position ofSubviewAt: (NSInteger) index {
    asked++;
    return position;
}
- (void) splitViewWillResizeSubviews: (NSNotification *) notification {
    told++;
}
- (void) splitViewDidResizeSubviews: (NSNotification *) notification {
    told++;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int panes = 0; panes <= 3; panes++) {
            NSSplitView *split = [[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
            [split setVertical: YES];
            [split setDividerStyle: NSSplitViewDividerStyleThin];
            for (int i = 0; i < panes; i++)
                [split addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 100)] autorelease]];
            [split adjustSubviews];
            Watcher *watcher = [[Watcher alloc] init];
            [split setDelegate: watcher];

            for (int index = -2; index <= panes; index++) {
                BOOL exists = index >= 0 && index < panes - 1;
                NSString *name = [NSString stringWithFormat: @"%d panes, divider %d", panes, index];
                NSArray *frames = [[split subviews] valueForKey: @"frame"];
                watcher->asked = watcher->told = 0;
                @try {
                    CGFloat min = [split minPossiblePositionOfDividerAtIndex: index];
                    CGFloat max = [split maxPossiblePositionOfDividerAtIndex: index];
                    check_that(exists ? min >= 0 && max > min : min == -1 && max == -1,
                               [name stringByAppendingFormat: @": possible positions %g to %g", min, max]);
                    [split setPosition: 40 + 60 * index ofDividerAtIndex: index];
                    BOOL same = [[[split subviews] valueForKey: @"frame"] isEqual: frames];
                    check_that(exists ? !same && watcher->asked > 0 && watcher->told > 0
                                      : same && watcher->asked == 0 && watcher->told == 0,
                               [name stringByAppendingString: exists ? @": setting it moves it" : @": setting it does nothing"]);
                } @catch (NSException *e) {
                    check_that(NO, [name stringByAppendingFormat: @": %@: %@", [e name], [e reason]]);
                }
            }
            [split setDelegate: nil];
        }
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
