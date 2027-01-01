// CFLAGS: -framework Foundation -framework AppKit
// Removing one of two required constraints that say the same thing leaves the view where the other one holds it,
// whether they are identical or follow from each other (left, width, right).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(NSView *v, const char *what)
{
    NSRect f = v.frame;
    BOOL ok = NSEqualRects(f, NSMakeRect(10, 0, 50, 20));
    printf("%s %s: %s\n", ok ? "PASS" : "FAIL", what, [NSStringFromRect(f) UTF8String]);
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

// A flipped view keeps the expected frame at y 0.
@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

// Constraints of other views, so that removing one is a small change and the solver is updated, not made again.
static NSView *host(void)
{
    NSView *h = [[[FlippedView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    for (int i = 0; i < 4; i++) {
        NSView *v = addView(h);
        [NSLayoutConstraint activateConstraints: @[[v.leftAnchor constraintEqualToAnchor: h.leftAnchor],
            [v.topAnchor constraintEqualToAnchor: h.topAnchor constant: 30 + 10 * i],
            [v.widthAnchor constraintEqualToConstant: 10], [v.heightAnchor constraintEqualToConstant: 10]]];
    }
    return h;
}

// Lays out with all of the constraints, then without the first.
static void removeFirst(NSView *v, NSArray<NSLayoutConstraint *> *constraints, const char *what)
{
    [NSLayoutConstraint activateConstraints: constraints];
    [NSLayoutConstraint activateConstraints: @[[v.topAnchor constraintEqualToAnchor: v.superview.topAnchor],
        [v.heightAnchor constraintEqualToConstant: 20]]];
    [v.superview layoutSubtreeIfNeeded];
    expect(v, what);
    constraints.firstObject.active = NO;
    [v.superview layoutSubtreeIfNeeded];
    expect(v, what);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSView *h = host(), *v = addView(h);
        removeFirst(v, @[[v.widthAnchor constraintEqualToConstant: 50], [v.widthAnchor constraintEqualToConstant: 50],
            [v.leftAnchor constraintEqualToAnchor: h.leftAnchor constant: 10]], "identical widths");

        h = host(), v = addView(h);
        removeFirst(v, @[[v.rightAnchor constraintEqualToAnchor: h.rightAnchor constant: -40],
            [v.widthAnchor constraintEqualToConstant: 50],
            [v.leftAnchor constraintEqualToAnchor: h.leftAnchor constant: 10]], "left, width and right");
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
