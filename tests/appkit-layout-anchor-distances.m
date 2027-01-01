// Copyright (C) 2026 Lubos Dolezel
//
// A distance between two anchors (-anchorWithOffsetToAnchor:) related to another dimension.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define EXPECT(condition, what)                                                                     \
    do {                                                                                            \
        BOOL ok = NO;                                                                               \
        @try {                                                                                      \
            ok = (condition);                                                                       \
        } @catch (NSException *e) {                                                                 \
            printf("  %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);                   \
        }                                                                                           \
        printf("%s: %s\n", ok ? "PASS" : "FAIL", what);                                             \
        failures += !ok;                                                                            \
    } while (0)

#define RAISES(expression, exception, what)                                                         \
    do {                                                                                            \
        NSString *name = nil;                                                                       \
        @try {                                                                                      \
            expression;                                                                             \
        } @catch (NSException *e) {                                                                 \
            name = [e name];                                                                        \
        }                                                                                           \
        EXPECT([name isEqual: exception], what);                                                    \
    } while (0)

static NSView *superview, *a, *b, *c;

static NSView *makeView(NSRect frame) {
    NSView *view = [[NSView alloc] initWithFrame: frame];
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    return view;
}

static void prefer(NSLayoutConstraint *constraint, NSLayoutPriority priority) {
    [constraint setPriority: priority];
    [constraint setActive: YES];
}

// a is 40 x 30 at (10, 20) from the top left corner. b is 50 x 20 and prefers (200, 100), c prefers a size of 25 x 15.
static void setUp(void) {
    superview = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
    a = makeView(NSZeroRect), b = makeView(NSZeroRect), c = makeView(NSZeroRect);
    [superview addSubview: a], [superview addSubview: b], [superview addSubview: c];
    prefer([[a leadingAnchor] constraintEqualToAnchor: [superview leadingAnchor] constant: 10], 200);
    prefer([[a topAnchor] constraintEqualToAnchor: [superview topAnchor] constant: 20], 1000);
    prefer([[a widthAnchor] constraintEqualToConstant: 40], 1000);
    prefer([[a heightAnchor] constraintEqualToConstant: 30], 1000);
    prefer([[b leadingAnchor] constraintEqualToAnchor: [superview leadingAnchor] constant: 200], 300);
    prefer([[b topAnchor] constraintEqualToAnchor: [superview topAnchor] constant: 100], 300);
    prefer([[b widthAnchor] constraintEqualToConstant: 50], 1000);
    prefer([[b heightAnchor] constraintEqualToConstant: 20], 1000);
    prefer([[c leadingAnchor] constraintEqualToAnchor: [superview leadingAnchor]], 1000);
    prefer([[c topAnchor] constraintEqualToAnchor: [superview topAnchor]], 1000);
    prefer([[c widthAnchor] constraintEqualToConstant: 25], 600);
    prefer([[c heightAnchor] constraintEqualToConstant: 15], 600);
}

static BOOL at(NSView *view, CGFloat x, CGFloat top) {
    [superview layoutSubtreeIfNeeded];
    NSRect frame = [view frame];
    if (fabs(NSMinX(frame) - x) < 0.01 && fabs(300 - NSMaxY(frame) - top) < 0.01)
        return YES;
    printf("  frame %s\n", [NSStringFromRect(frame) UTF8String]);
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        setUp();
        NSLayoutDimension *distance = [[a trailingAnchor] anchorWithOffsetToAnchor: [b leadingAnchor]];
        NSLayoutConstraint *constraint = nil;
        // b is at 10 + 40 + 2 * 25 + 3 = 103
        EXPECT((constraint = [distance constraintEqualToAnchor: [c widthAnchor] multiplier: 2 constant: 3]) != nil,
               "a distance can be related to a dimension");
        for (NSLayoutConstraint *position in [superview constraints])
            if ([position firstItem] == a && [position firstAttribute] == NSLayoutAttributeLeading)
                [position setPriority: 1000];
        EXPECT([constraint firstItem] == nil && [constraint firstAttribute] == NSLayoutAttributeNotAnAttribute,
               "the side of the distance has no item");
        EXPECT([constraint secondItem] == c && [constraint secondAttribute] == NSLayoutAttributeWidth, "the other side has one");
        EXPECT([constraint multiplier] == 2 && [constraint constant] == 3, "multiplier and constant");
        EXPECT([[constraint firstAnchor] isKindOfClass: [NSLayoutDimension class]] &&
                       [[constraint secondAnchor] isKindOfClass: [NSLayoutDimension class]],
               "both anchors are dimensions");
        [constraint setActive: YES];
        EXPECT([constraint isActive] && [[superview constraints] containsObject: constraint],
               "it is installed on the common ancestor");
        EXPECT(at(b, 103, 100), "the distance follows the width");
        EXPECT(([constraint setConstant: 13], at(b, 113, 100)), "and a new constant");
        EXPECT(([constraint setActive: NO], at(b, 200, 100)), "not when it is not active");
        EXPECT(([constraint setActive: YES], at(b, 113, 100)), "and again when it is active again");
        [b removeFromSuperview];
        EXPECT(constraint != nil && ![constraint isActive], "removing a view of the distance deactivates it");

        setUp();
        prefer([[a leadingAnchor] constraintEqualToAnchor: [superview leadingAnchor] constant: 10], 1000);
        EXPECT((constraint = [[c heightAnchor] constraintEqualToAnchor: [[a leadingAnchor] anchorWithOffsetToAnchor: [b leadingAnchor]]
                                                             multiplier: 0.5
                                                               constant: 1], [constraint setActive: YES], at(b, 38, 100)),
               "a dimension related to a distance");
        EXPECT([constraint firstItem] == c && [constraint secondItem] == nil &&
                       [constraint secondAttribute] == NSLayoutAttributeNotAnAttribute,
               "the second side has no item");

        setUp();
        EXPECT((constraint = [[[superview leadingAnchor] anchorWithOffsetToAnchor: [a leadingAnchor]]
                        constraintEqualToAnchor: [[b trailingAnchor] anchorWithOffsetToAnchor: [superview trailingAnchor]]],
                [constraint setActive: YES], at(a, 150, 20) && at(b, 200, 100)),
               "two distances");

        setUp();
        EXPECT((constraint = [[[a topAnchor] anchorWithOffsetToAnchor: [b topAnchor]] constraintEqualToAnchor: [c heightAnchor]],
                [constraint setActive: YES], at(b, 200, 35)),
               "a vertical distance is positive downwards");

        setUp();
        EXPECT((constraint = [[[a topAnchor] anchorWithOffsetToAnchor: [b topAnchor]]
                        constraintGreaterThanOrEqualToAnchor: [c heightAnchor]],
                [constraint setActive: YES], at(b, 200, 100)),
               "at least as long");
        EXPECT((constraint = [[[a topAnchor] anchorWithOffsetToAnchor: [b topAnchor]]
                        constraintLessThanOrEqualToAnchor: [c heightAnchor]],
                [constraint setActive: YES], at(b, 200, 35)),
               "at most as long");

        setUp();
        EXPECT(([[[[a topAnchor] anchorWithOffsetToAnchor: [b topAnchor]] constraintEqualToConstant: 70] setActive: YES],
                at(b, 200, 90)),
               "a distance of a constant");

        // The three items of a constraint can be at different depths.
        NSView *inner = makeView(NSZeroRect);
        [a addSubview: inner];
        constraint = nil;
        EXPECT((constraint = [[[inner leadingAnchor] anchorWithOffsetToAnchor: [a trailingAnchor]] constraintEqualToAnchor: [c widthAnchor]],
                [constraint setActive: YES], [[superview constraints] containsObject: constraint]),
               "the common ancestor of all three items");

        NSView *lone = makeView(NSZeroRect);
        RAISES([[[[a leadingAnchor] anchorWithOffsetToAnchor: [b leadingAnchor]] constraintEqualToAnchor: [lone widthAnchor]] setActive: YES],
               NSGenericException, "a dimension of another hierarchy raises");
        RAISES([[[[a leadingAnchor] anchorWithOffsetToAnchor: [lone leadingAnchor]] constraintEqualToAnchor: [b widthAnchor]] setActive: YES],
               NSGenericException, "a distance to another hierarchy raises");
        RAISES([[a leadingAnchor] anchorWithOffsetToAnchor: nil], NSInternalInconsistencyException, "a distance to nothing raises");
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
