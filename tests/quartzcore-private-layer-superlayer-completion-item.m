// Copyright (C) 2026 Lubos Dolezel
//
// CALayerGetSuperlayer and CATransactionCompletionItem, private QuartzCore names that SwiftUI (built from OpenSwiftUI)
// imports. Neither is documented or observed, so the expectations are the ones the names and the callers' own
// declarations give: CALayerGetSuperlayer is the C form of -[CALayer superlayer], and the completion item is a class
// whose +completionItem hands out an object that -invalidate can be sent to any number of times.
// Build: clang -framework QuartzCore -framework Foundation quartzcore-private-layer-superlayer-completion-item.m (no ARC)
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

CALayer *CALayerGetSuperlayer(CALayer *layer);

@interface CATransactionCompletionItem : NSObject
+ (CATransactionCompletionItem *) completionItem;
- (void) invalidate;
@end

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    CALayer *parent = [CALayer layer];
    CALayer *child = [CALayer layer];
    CHECK(CALayerGetSuperlayer(parent) == nil);
    CHECK(CALayerGetSuperlayer(child) == nil);
    [parent addSublayer: child];
    CHECK(CALayerGetSuperlayer(child) == parent);
    CHECK(CALayerGetSuperlayer(child) == [child superlayer]);
    CHECK(CALayerGetSuperlayer(parent) == nil);
    CALayer *other = [CALayer layer];
    [other insertSublayer: child atIndex: 0];
    CHECK(CALayerGetSuperlayer(child) == other);
    [child removeFromSuperlayer];
    CHECK(CALayerGetSuperlayer(child) == nil);
    CHECK(CALayerGetSuperlayer(nil) == nil);

    Class itemClass = NSClassFromString(@"CATransactionCompletionItem");
    CHECK(itemClass != Nil);
    CHECK(itemClass == [CATransactionCompletionItem class]);
    CATransactionCompletionItem *item = [CATransactionCompletionItem completionItem];
    CHECK(item != nil);
    CHECK([item isKindOfClass: itemClass]);
    [item invalidate];
    [item invalidate];
    // The handle does not change when the transaction's completion block runs.
    __block int completions = 0;
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions++; }];
    CATransactionCompletionItem *inTransaction = [CATransactionCompletionItem completionItem];
    CHECK(inTransaction != nil);
    [CATransaction commit];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5];
    while (completions == 0 && [deadline timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    CHECK(completions == 1);
    [inTransaction invalidate];
    [inTransaction invalidate];

    [pool drain];
    if (failures == 0)
        printf("QuartzCore private superlayer and completion item passed\n");
    return failures ? 1 : 0;
}
