// Copyright (C) 2026 fr4nck
//
// NSTextView writingToolsBehavior (macOS 15), the property an application sets to say how Writing Tools may act on a
// text view. The documentation gives the cases none, default, complete and limited. There are no Writing Tools in
// Darling, so the value is only stored. The test checks the default (GUESS: the default case), set/get round trips of
// every case on a plain text view and on an application subclass whose setter wraps the superclass one (the failing
// receiver in a real application was a field editor created in a table cell edit), the value and the view's other
// state not overwriting one another, and two views not sharing the value. It does not check the raw values of the cases.
// Build: clang -fobjc-arc -framework AppKit appkit-textview-writing-tools-behavior.m
// Not covered: any effect on editing. On master the selectors do not exist: with ARC the test does not compile against
// master's header, without ARC the first call raises an unrecognized selector.
#import <AppKit/AppKit.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface MyTextView : NSTextView
- (void)setWritingToolsBehavior:(NSWritingToolsBehavior)behavior;
@end
@implementation MyTextView
- (void)setWritingToolsBehavior:(NSWritingToolsBehavior)behavior {
    (void)[self writingToolsBehavior];
    [super setWritingToolsBehavior:behavior];
}
@end

static void checkRoundTrip(NSTextView *view) {
    NSWritingToolsBehavior cases[] = {
        NSWritingToolsBehaviorLimited, NSWritingToolsBehaviorNone, NSWritingToolsBehaviorComplete,
        NSWritingToolsBehaviorDefault, NSWritingToolsBehaviorNone };
    for (int i = 0; i < 5; i++) {
        [view setWritingToolsBehavior:cases[i]];
        CHECK([view writingToolsBehavior] == cases[i]);
    }

    // the value and the view's other state do not overwrite one another
    [view setWritingToolsBehavior:NSWritingToolsBehaviorLimited];
    [view setEditable:NO];
    [view setString:@"text"];
    CHECK([view writingToolsBehavior] == NSWritingToolsBehaviorLimited);
    [view setWritingToolsBehavior:NSWritingToolsBehaviorComplete];
    CHECK(![view isEditable]);
    CHECK([[view string] isEqualToString:@"text"]);
}

int main(void) {
    @autoreleasepool {
        CHECK([NSTextView instancesRespondToSelector:@selector(writingToolsBehavior)]);
        CHECK([NSTextView instancesRespondToSelector:@selector(setWritingToolsBehavior:)]);

        NSTextView *plain = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        CHECK([plain writingToolsBehavior] == NSWritingToolsBehaviorDefault);   // GUESS
        checkRoundTrip(plain);

        MyTextView *mine = [[MyTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        CHECK([mine writingToolsBehavior] == NSWritingToolsBehaviorDefault);    // GUESS
        checkRoundTrip(mine);

        NSTextView *first = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        NSTextView *second = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        [first setWritingToolsBehavior:NSWritingToolsBehaviorNone];
        CHECK([second writingToolsBehavior] == NSWritingToolsBehaviorDefault);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
