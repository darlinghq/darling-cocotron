// Copyright (C) 2026 Lubos Dolezel
// Huge numbers in a layout: a frame's numbers count up to 2777777 and constants up to 1e10, and the other views of the window
// keep their exact places. The values are those of macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <float.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

static NSView *child(NSView *parent, BOOL translates)
{
    NSView *view = [[FlippedView alloc] initWithFrame:NSZeroRect];
    [view setTranslatesAutoresizingMaskIntoConstraints:translates];
    [parent addSubview:view];
    return view;
}

static NSLayoutConstraint *tie(NSView *a, NSLayoutAttribute attribute, NSView *b, NSLayoutAttribute other, CGFloat constant)
{
    NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem:a attribute:attribute relatedBy:NSLayoutRelationEqual
        toItem:b attribute:b ? other : NSLayoutAttributeNotAnAttribute multiplier:1 constant:constant];
    [constraint setActive:YES];
    return constraint;
}

static BOOL raises(CGFloat constant, NSLayoutConstraint *existing)
{
    @try {
        if (existing) [existing setConstant:constant];
        else [NSLayoutConstraint constraintWithItem:[[NSView alloc] initWithFrame:NSZeroRect] attribute:NSLayoutAttributeWidth
            relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:constant];
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString:NSInternalInconsistencyException];
    }
    return NO;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        const CGFloat given[] = {2.7e6, 2.777e6, 2.78e6, 1e12, FLT_MAX}, counted[] = {2.7e6, 2.777e6, 2777777, 2777777, 2777777};
        for (int mask = 0; mask < 2; mask++)
            for (int i = 0; i < 5; i++) {
                NSView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
                NSView *huge = child(root, YES), *tied = child(root, NO), *beside = child(root, NO);
                [huge setAutoresizingMask:mask ? NSViewWidthSizable | NSViewHeightSizable : NSViewNotSizable];
                [huge setFrame:NSMakeRect(5, 6, given[i], 20)];
                tie(tied, NSLayoutAttributeWidth, huge, NSLayoutAttributeWidth, 0);
                tie(tied, NSLayoutAttributeTop, huge, NSLayoutAttributeBottom, 3);
                tie(tied, NSLayoutAttributeLeft, root, NSLayoutAttributeLeft, 0);
                tie(tied, NSLayoutAttributeHeight, nil, 0, 14.25);
                tie(beside, NSLayoutAttributeTop, tied, NSLayoutAttributeBottom, 0.75);
                tie(beside, NSLayoutAttributeRight, root, NSLayoutAttributeRight, -7);
                tie(beside, NSLayoutAttributeWidth, nil, 0, 144);
                // the lowest priorities count too
                [tie(beside, NSLayoutAttributeBottom, root, NSLayoutAttributeBottom, -31) setPriority:49];
                [root layoutSubtreeIfNeeded];
                CHECK([huge frame].size.width == given[i]);
                CHECK(fabs([tied frame].size.width - counted[i]) < 0.5);
                CHECK(NSMinY([tied frame]) == 29 && NSHeight([tied frame]) == 14.25);
                CHECK(NSEqualRects([beside frame], NSMakeRect(249, 44, 144, 225)));
            }

        NSView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)], *wide = child(root, NO), *beside = child(root, NO);
        NSLayoutConstraint *width = tie(wide, NSLayoutAttributeWidth, nil, 0, FLT_MAX);
        CHECK([width constant] == (CGFloat)1e10);
        tie(wide, NSLayoutAttributeLeft, root, NSLayoutAttributeLeft, 10);
        tie(wide, NSLayoutAttributeTop, root, NSLayoutAttributeTop, 0);
        tie(wide, NSLayoutAttributeHeight, nil, 0, 20);
        tie(beside, NSLayoutAttributeTop, wide, NSLayoutAttributeBottom, 3);
        tie(beside, NSLayoutAttributeLeft, root, NSLayoutAttributeLeft, 7);
        tie(beside, NSLayoutAttributeWidth, nil, 0, 100);
        tie(beside, NSLayoutAttributeHeight, nil, 0, 20);
        [root layoutSubtreeIfNeeded];
        CHECK([wide frame].size.width == (CGFloat)1e10);
        CHECK(NSEqualRects([beside frame], NSMakeRect(7, 23, 100, 20)));

        [width setConstant:-1e12];
        CHECK([width constant] == (CGFloat)-1e10);
        [width setConstant:33];
        CHECK([width constant] == 33);
        CHECK(raises(INFINITY, nil) && raises(-INFINITY, nil) && raises(NAN, nil));
        CHECK(raises(INFINITY, width) && raises(NAN, width) && [width constant] == 33);
        [root layoutSubtreeIfNeeded];
        CHECK([wide frame].size.width == 33);

        puts(failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
