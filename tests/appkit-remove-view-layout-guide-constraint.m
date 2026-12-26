// CFLAGS: -framework Foundation -framework AppKit
// -removeFromSuperview "removes any constraints that refer to the view you are removing, or that refer to any view
// in the subtree of the view you are removing" (developer.apple.com). A constraint to a layout guide of such a view
// refers to it (observed on macOS 26.7.3).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// The guide belongs to the removed view itself, or to a view below it.
static void run(BOOL nested)
{
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSView *leaving = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSView *owner = nested ? [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease] : leaving;
    NSView *sibling = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    sibling.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview: leaving];
    [root addSubview: sibling];
    if (nested)
        [leaving addSubview: owner];
    NSLayoutGuide *guide = [[[NSLayoutGuide alloc] init] autorelease];
    [owner addLayoutGuide: guide];
    NSLayoutConstraint *constraint = [sibling.topAnchor constraintEqualToAnchor: guide.topAnchor];
    constraint.active = YES;
    expect(constraint.active && root.constraints.count == 1, "the common ancestor holds the constraint");

    [leaving removeFromSuperview];
    expect(!constraint.active && root.constraints.count == 0, "removing the view deactivates the constraint");
    BOOL raised = NO;
    @try {
        [root layoutSubtreeIfNeeded];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "the layout after the removal does not raise");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        run(NO);
        run(YES);
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
