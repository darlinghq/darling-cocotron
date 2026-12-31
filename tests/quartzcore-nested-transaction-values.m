// Copyright (C) 2026 Darling contributors
//
// Guest test: a transaction begun inside another one starts with the values of
// that one, and what it changes ends with it. Its outer completion block is
// readable too, but runs once, after the outer commit. Every expectation was
// observed on macOS 26.7.3 (arm64) with this test.
// Needs no window. Link with Foundation and QuartzCore.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

static void expect(const char *name, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

static BOOL has(id own, double duration, BOOL disabled)
{
    id value = [CATransaction valueForKey: @"NestedTransactionValuesTest"];

    return (value == own || [value isEqual: own]) &&
           [CATransaction animationDuration] == duration &&
           [CATransaction disableActions] == disabled;
}

static void setOwn(id value)
{
    [CATransaction setValue: value forKey: @"NestedTransactionValuesTest"];
}

int main(void)
{
    @autoreleasepool {
        setOwn(@"outer");
        [CATransaction setAnimationDuration: 3];
        [CATransaction setDisableActions: YES];
        [CATransaction begin];
        expect("values of an implicit transaction", has(@"outer", 3, YES));
        setOwn(@"inner");
        [CATransaction setAnimationDuration: 1];
        [CATransaction setDisableActions: NO];
        [CATransaction begin];
        expect("values of a nested one", has(@"inner", 1, NO));
        setOwn(nil);
        expect("nil hides the outer value", has(nil, 1, NO));
        [CATransaction commit];
        expect("after the innermost commit", has(@"inner", 1, NO));
        [CATransaction commit];
        expect("after the inner commit", has(@"outer", 3, YES));
        [CATransaction flush];
        expect("defaults after the last commit", has(nil, 0.25, NO));

        [CATransaction begin];
        expect("defaults in an outermost one", has(nil, 0.25, NO));
        CAMediaTimingFunction *linear = [CAMediaTimingFunction
                functionWithName: kCAMediaTimingFunctionLinear];
        [CATransaction setAnimationTimingFunction: linear];
        __block int runs = 0;
        [CATransaction setCompletionBlock: ^{
            runs++;
        }];
        id block = (id) [CATransaction completionBlock];

        [CATransaction begin];
        expect("timing function of the outer one",
               [CATransaction animationTimingFunction] == linear);
        expect("completion block of the outer one",
               block != nil && (id) [CATransaction completionBlock] == block);
        [CATransaction commit];
        [[NSRunLoop currentRunLoop]
                runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
        expect("the inner commit does not run it", runs == 0);
        [CATransaction commit];
        [[NSRunLoop currentRunLoop]
                runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
        expect("the outer commit runs it once", runs == 1);
    }
    printf("%s\n", failures ? "FAIL" : "ALL PASS");
    return failures != 0;
}
