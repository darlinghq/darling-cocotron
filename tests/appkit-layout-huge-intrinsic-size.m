// Copyright (C) 2026 Lubos Dolezel
// A view that wants all the room there is answers a huge intrinsic size. It gets the room the required constraints leave,
// and the lower priorities of the other views in the window still count.
#import <AppKit/AppKit.h>
#include <float.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface SizedView : NSView {
    NSSize _natural;
}
- (void)setNatural:(NSSize)size;
@end
@implementation SizedView
- (BOOL)isFlipped { return YES; }
- (NSSize)intrinsicContentSize { return _natural; }
- (void)setNatural:(NSSize)size { _natural = size; [self invalidateIntrinsicContentSize]; }
@end

static SizedView *child(NSView *parent, CGFloat width, CGFloat height)
{
    SizedView *view = [[SizedView alloc] initWithFrame:NSZeroRect];
    [view setNatural:NSMakeSize(width, height)];
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:view];
    return view;
}

static NSLayoutConstraint *tie(NSView *a, NSLayoutAttribute attribute, NSLayoutRelation relation, NSView *b, NSLayoutAttribute other,
                               CGFloat constant, float priority)
{
    NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem:a attribute:attribute relatedBy:relation
        toItem:b attribute:b ? other : NSLayoutAttributeNotAnAttribute multiplier:1 constant:constant];
    [constraint setPriority:priority];
    [constraint setActive:YES];
    return constraint;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        const CGFloat widths[] = {500, 1e7, 1e12, FLT_MAX, CGFLOAT_MAX, INFINITY};
        for (int i = 0; i < 6; i++) {
            SizedView *root = [[SizedView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
            SizedView *greedy = child(root, 30, 20), *button = child(root, 60, 20), *tip = child(root, 124, 28);
            tie(greedy, NSLayoutAttributeLeft, NSLayoutRelationEqual, root, NSLayoutAttributeLeft, 10, 1000);
            tie(greedy, NSLayoutAttributeTop, NSLayoutRelationEqual, root, NSLayoutAttributeTop, 0, 1000);
            tie(greedy, NSLayoutAttributeRight, NSLayoutRelationEqual, button, NSLayoutAttributeLeft, -8, 1000);
            tie(button, NSLayoutAttributeRight, NSLayoutRelationEqual, root, NSLayoutAttributeRight, -5, 1000);
            tie(button, NSLayoutAttributeTop, NSLayoutRelationEqual, root, NSLayoutAttributeTop, 0, 1000);
            [button setContentCompressionResistancePriority:751 forOrientation:NSLayoutConstraintOrientationHorizontal];
            // Placed by low priorities only.
            tie(tip, NSLayoutAttributeTop, NSLayoutRelationGreaterThanOrEqual, root, NSLayoutAttributeTop, 2, 1000);
            tie(tip, NSLayoutAttributeBottom, NSLayoutRelationEqual, root, NSLayoutAttributeTop, 232, 999);
            tie(tip, NSLayoutAttributeWidth, NSLayoutRelationLessThanOrEqual, nil, NSLayoutAttributeNotAnAttribute, 300, 1000);
            tie(tip, NSLayoutAttributeCenterX, NSLayoutRelationEqual, root, NSLayoutAttributeLeft, 198, 250);
            [root layoutSubtreeIfNeeded];
            // The size changes while the solver is kept, as when a page is opened.
            for (int pass = 0; pass < 3; pass++) {
                [greedy setNatural:NSMakeSize(pass == 1 ? 30 : widths[i], 20)];
                [root setNeedsLayout:YES];
                [root layoutSubtreeIfNeeded];
                CHECK(NSEqualRects([tip frame], NSMakeRect(136, 204, 124, 28)));
                CHECK(NSMinX([greedy frame]) == 10 && NSMaxX([greedy frame]) == NSMinX([button frame]) - 8);
                CHECK(NSMaxX([button frame]) == 395);
                if (pass != 1)
                    CHECK(NSEqualRects([button frame], NSMakeRect(335, 0, 60, 20)));
            }
        }

        // Nothing else decides the width; the values are those of macOS 26.7.3.
        const CGFloat natural[] = {2.7e6, 1e7, 1e9, CGFLOAT_MAX, INFINITY, NAN, -5}, used[] = {2.7e6, 1e7, 25e6, 25e6, 25e6, 0, 0};
        for (int i = 0; i < 7; i++) {
            SizedView *root = [[SizedView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
            SizedView *greedy = child(root, natural[i], 20), *below = child(root, 31, 16);
            tie(greedy, NSLayoutAttributeLeft, NSLayoutRelationEqual, root, NSLayoutAttributeLeft, 10, 1000);
            tie(greedy, NSLayoutAttributeTop, NSLayoutRelationEqual, root, NSLayoutAttributeTop, 0, 1000);
            tie(below, NSLayoutAttributeLeft, NSLayoutRelationEqual, root, NSLayoutAttributeLeft, 7, 1000);
            tie(below, NSLayoutAttributeTop, NSLayoutRelationEqual, greedy, NSLayoutAttributeBottom, 3, 1000);
            [root layoutSubtreeIfNeeded];
            CHECK(fabs([greedy frame].size.width - used[i]) < 3);
            CHECK(NSEqualRects([below frame], NSMakeRect(7, 23, 31, 16)));
        }
        puts(failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
