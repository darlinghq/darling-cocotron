// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Notes sends isRunningTest and isLaunchedForTesting to its NSApplication subclass at launch; before this commit both were
// unrecognized selectors (launch log of the Notes guest run, handover cl-notes-20261210.md nm-32). An app outside a test harness
// answers NO to both (GUESS: nothing public documents either name). The test checks that a bare NSApplication subclass
// responds to both and answers NO without raising.
// Build: clang -fobjc-arc -framework AppKit appkit-application-test-probes.m
// Not covered: a category that an application framework defines on NSApplication (it normally replaces these answers).
#import <AppKit/AppKit.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

@interface ProbedApplication : NSApplication
@end

@implementation ProbedApplication
@end

@interface NSApplication (TestProbesUnderTest)
- (BOOL)isRunningTest;
- (BOOL)isLaunchedForTesting;
@end

int main(void)
{
    @autoreleasepool
    {
        // alloc only: the probes touch no state, and an initialized NSApplication needs a window server
        NSApplication *application = [ProbedApplication alloc];
        expect([application respondsToSelector:@selector(isRunningTest)], @"an NSApplication subclass answers isRunningTest");
        expect([application respondsToSelector:@selector(isLaunchedForTesting)], @"an NSApplication subclass answers isLaunchedForTesting");
        BOOL running = YES, launched = YES;
        @try
        {
            running = [application isRunningTest];
            launched = [application isLaunchedForTesting];
        }
        @catch (NSException *exception)
        {
            expect(NO, [NSString stringWithFormat:@"a probe raised %@: %@", [exception name], [exception reason]]);
        }
        expect(!running, @"isRunningTest is NO outside a test harness");
        expect(!launched, @"isLaunchedForTesting is NO outside a test harness");
        NSLog(@"PASS: application test probes");
    }
    return 0;
}
