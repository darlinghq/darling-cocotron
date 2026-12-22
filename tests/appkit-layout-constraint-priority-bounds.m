/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSLayoutConstraint -setPriority: accepts values in (0, 1000] (including
// transitions between 1000 and < 1000) on both active and inactive
// constraints, and raises NSInternalInconsistencyException for 0, negative
// values, values > 1000, and NAN while leaving the prior priority unchanged.
// Prints PASS, or FAIL lines and exit status 1.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL: %s (line %d)\n", #cond, __LINE__); \
        failures++; \
    } \
} while (0)

static void expectInvalidPriority(NSLayoutConstraint *constraint, float badPriority,
                                  NSLayoutPriority expectedPriority, const char *label)
{
    BOOL raisedInconsistency = NO;
    NSString *caughtName = nil;

    @try {
        [constraint setPriority: badPriority];
    } @catch (NSException *e) {
        caughtName = [e name];
        raisedInconsistency = [caughtName isEqualToString: NSInternalInconsistencyException];
    }

    if (!raisedInconsistency) {
        fprintf(stderr, "FAIL: %s (%g) raised %s\n", label, (double) badPriority,
                caughtName ? [caughtName UTF8String] : "(none)");
        failures++;
    }
    if ([constraint priority] != expectedPriority) {
        fprintf(stderr, "FAIL: %s (%g) changed priority to %g (expected %g)\n",
                label, (double) badPriority, (double) [constraint priority],
                (double) expectedPriority);
        failures++;
    }
}

static void expectValidPriority(NSLayoutConstraint *constraint, NSLayoutPriority targetPriority,
                                const char *label)
{
    NSString *caughtName = nil;

    @try {
        [constraint setPriority: targetPriority];
    } @catch (NSException *e) {
        caughtName = [e name];
    }

    if (caughtName != nil) {
        fprintf(stderr, "FAIL: %s (%g) unexpectedly raised %s\n",
                label, (double) targetPriority, [caughtName UTF8String]);
        failures++;
    }
    if ([constraint priority] != targetPriority) {
        fprintf(stderr, "FAIL: %s expected priority %g, got %g\n",
                label, (double) targetPriority, (double) [constraint priority]);
        failures++;
    }
}

static void runPrioritySuite(NSLayoutConstraint *constraint, BOOL active)
{
    const char *mode = active ? "active" : "inactive";
    const float invalidValues[] = { 0.0f, -1.0f, 1001.0f, NAN };
    size_t count = sizeof(invalidValues) / sizeof(invalidValues[0]);
    size_t i;

    [constraint setActive: active];
    CHECK([constraint isActive] == active);
    CHECK([constraint priority] == NSLayoutPriorityRequired);

    for (i = 0; i < count; i++) {
        expectInvalidPriority(constraint, invalidValues[i], NSLayoutPriorityRequired, mode);
    }

    expectValidPriority(constraint, NSLayoutPriorityDefaultHigh, mode);
    expectValidPriority(constraint, NSLayoutPriorityRequired, mode);
    expectValidPriority(constraint, NSLayoutPriorityDefaultLow, mode);

    for (i = 0; i < count; i++) {
        expectInvalidPriority(constraint, invalidValues[i], NSLayoutPriorityDefaultLow, mode);
    }

    CHECK([constraint isActive] == active);
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    [root addSubview: child];

    NSLayoutConstraint *inactiveConstraint =
        [[child widthAnchor] constraintEqualToConstant: 40.0];
    runPrioritySuite(inactiveConstraint, NO);

    NSLayoutConstraint *activeConstraint =
        [[child heightAnchor] constraintEqualToConstant: 30.0];
    runPrioritySuite(activeConstraint, YES);

    [activeConstraint setActive: NO];
    [pool release];

    if (failures != 0)
        return 1;
    printf("PASS\n");
    return 0;
}
