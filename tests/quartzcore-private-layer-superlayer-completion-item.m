// Copyright (C) 2026 Lubos Dolezel
//
// CALayerGetSuperlayer and CATransactionCompletionItem, private QuartzCore names that SwiftUI (built from OpenSwiftUI)
// imports. Neither is documented. The expectations are black-box observations on macOS 26.7.3: CALayerGetSuperlayer is the C
// form of -[CALayer superlayer], and the completion item holds the completion blocks that are set in the open explicit
// transactions when it is made until it is invalidated or released.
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

static void spin(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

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

    Class itemClass = NSClassFromString(@"CATransactionCompletionItem");
    CHECK(itemClass != Nil);
    CHECK(itemClass == [CATransactionCompletionItem class]);

    // Outside an explicit transaction there is no item: not without a transaction, not in an implicit one, and an
    // item cannot be made with -init.
    CHECK([CATransactionCompletionItem completionItem] == nil);
    [CALayer layer].opacity = 0.5; // starts an implicit transaction
    CHECK([CATransactionCompletionItem completionItem] == nil);
    spin(0.2);
    CHECK([[[CATransactionCompletionItem alloc] init] autorelease] == nil);

    __block int completions = 0;

    // The control: without an item the block runs after +commit has returned.
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions++; }];
    [CATransaction commit];
    spin(0.3);
    CHECK(completions == 1);

    // An item holds the block until it is invalidated, however often it is.
    completions = 0;
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions++; }];
    CATransactionCompletionItem *item = [CATransactionCompletionItem completionItem];
    CHECK(item != nil);
    CHECK([item isKindOfClass: itemClass]);
    [CATransaction commit];
    spin(0.3);
    CHECK(completions == 0);
    [item invalidate];
    spin(0.3);
    CHECK(completions == 1);
    [item invalidate];
    [item invalidate];
    spin(0.1);
    CHECK(completions == 1);

    // Two items: the block waits for both. Each call makes a new item.
    completions = 0;
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions++; }];
    CATransactionCompletionItem *first = [[CATransactionCompletionItem completionItem] retain];
    CATransactionCompletionItem *second = [[CATransactionCompletionItem completionItem] retain];
    CHECK(first != nil && second != nil && first != second);
    [CATransaction commit];
    [first invalidate];
    spin(0.3);
    CHECK(completions == 0);
    [second invalidate];
    spin(0.3);
    CHECK(completions == 1);
    [first release];
    [second release];

    // An item released without -invalidate lets the block run.
    completions = 0;
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions++; }];
    {
        NSAutoreleasePool *inner = [NSAutoreleasePool new];
        [CATransactionCompletionItem completionItem];
        [inner drain];
    }
    [CATransaction commit];
    spin(0.3);
    CHECK(completions == 1);

    // An item invalidated before the commit holds nothing, and a block set after the item is not held by it.
    completions = 0;
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions++; }];
    item = [CATransactionCompletionItem completionItem];
    [item invalidate];
    [CATransaction commit];
    spin(0.3);
    CHECK(completions == 1);
    completions = 0;
    [CATransaction begin];
    item = [[CATransactionCompletionItem completionItem] retain];
    [CATransaction setCompletionBlock: ^{ completions++; }];
    [CATransaction commit];
    spin(0.3);
    CHECK(completions == 1);
    [item invalidate];
    [item release];
    spin(0.1);
    CHECK(completions == 1);

    // An item made in a nested transaction holds the blocks of the nested and of the outer transaction.
    completions = 0;
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions += 1; }];
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions += 10; }];
    item = [[CATransactionCompletionItem completionItem] retain];
    [CATransaction commit];
    [CATransaction commit];
    spin(0.3);
    CHECK(completions == 0);
    [item invalidate];
    [item release];
    spin(0.3);
    CHECK(completions == 11);

    // An item in a transaction without a completion block does no harm, and the next transaction is not held by it.
    [CATransaction begin];
    item = [[CATransactionCompletionItem completionItem] retain];
    [CATransaction commit];
    completions = 0;
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completions++; }];
    [CATransaction commit];
    spin(0.3);
    CHECK(completions == 1);
    [item invalidate];
    [item release];

    [pool drain];
    if (failures == 0)
        printf("QuartzCore private superlayer and completion item passed\n");
    return failures ? 1 : 0;
}
