// CFLAGS: -framework Foundation -framework AppKit
// When required constraints conflict, Auto Layout gives up one of those in conflict and keeps the rest, so a view
// pinned 60 from each side of a 100 wide superview still has no negative width. macOS 26.7.3 passes too. Which
// edge is given up is not asserted; the frames are printed. In the last case, a root view in
// conflict with itself, macOS gives 50 and Darling 100.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static NSView *addView(NSView *superview)
{
    NSView *v = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [superview addSubview: v];
    return v;
}

static NSView *pin(NSView *superview, CGFloat inset)
{
    NSView *v = addView(superview);
    [NSLayoutConstraint activateConstraints: @[[v.topAnchor constraintEqualToAnchor: superview.topAnchor],
        [v.bottomAnchor constraintEqualToAnchor: superview.bottomAnchor],
        [v.leftAnchor constraintEqualToAnchor: superview.leftAnchor constant: inset],
        [v.rightAnchor constraintEqualToAnchor: superview.rightAnchor constant: -inset]]];
    return v;
}

static void checkPinned(NSView *v, CGFloat inset, const char *name)
{
    NSRect f = v.frame;
    printf("%s: %s\n", name, [NSStringFromRect(f) UTF8String]);
    expect(f.size.width >= 0, "the width is not negative");
    expect(f.origin.x == inset || NSMaxX(f) == 100 - inset, "one of the two edges keeps its constant");
    expect(f.origin.y == 0 && f.size.height == 50, "the constraints of the other axis hold");
}

// A view with the same edges as another one.
static void follow(NSView *leader, const char *name)
{
    NSView *v = addView(leader.superview);
    [NSLayoutConstraint activateConstraints: @[[v.topAnchor constraintEqualToAnchor: leader.topAnchor],
        [v.bottomAnchor constraintEqualToAnchor: leader.bottomAnchor],
        [v.leftAnchor constraintEqualToAnchor: leader.leftAnchor],
        [v.rightAnchor constraintEqualToAnchor: leader.rightAnchor]]];
    [leader.superview layoutSubtreeIfNeeded];
    printf("%s: %s\n", name, [NSStringFromRect(v.frame) UTF8String]);
    expect(NSEqualRects(v.frame, leader.frame), "a view that depends on it has its frame");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSView *one = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
        NSView *a = pin(one, 60);
        [one layoutSubtreeIfNeeded];
        checkPinned(a, 60, "one conflict");

        // Two conflicts in one solve, and views that depend on the views in conflict.
        NSView *two = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
        NSView *b = pin(two, 60), *c = pin(two, 70);
        [two layoutSubtreeIfNeeded];
        checkPinned(b, 60, "first of two");
        checkPinned(c, 70, "second of two");
        follow(b, "follower of the first");
        follow(c, "follower of the second");

        // A root 100 wide told to be 50 and at least 80: one is given up and the other holds, so a subview that
        // fills it is 50 wide, or keeps the root's 100.
        NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
        NSView *fill = pin(root, 0);
        [NSLayoutConstraint activateConstraints: @[[root.widthAnchor constraintGreaterThanOrEqualToConstant: 80],
            [root.widthAnchor constraintEqualToConstant: 50]]];
        [root layoutSubtreeIfNeeded];
        printf("root in conflict: %s\n", [NSStringFromRect(fill.frame) UTF8String]);
        expect(fill.frame.size.width == 100 || fill.frame.size.width == 50, "the root's kept constraint and size hold");
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
