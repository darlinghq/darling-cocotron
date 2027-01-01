// Copyright (C) 2026 Lubos Dolezel
//
// Optional constraints with very small and very large multipliers make rounding errors grow until the constraint solver
// gives up. The required constraints must hold all the same after each resize of the host: a view pinned to its edges
// gets its size, and a bar at its bottom stays there.
// Build: clang -framework AppKit appkit-layout-solver-rounding.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
static unsigned state;
static unsigned below(unsigned n) { state = state * 1103515245u + 12345u; return (state >> 16) % n; }

static void add(NSMutableArray *all, NSLayoutConstraint *constraint, float priority) {
    [constraint setPriority:priority];
    [all addObject:constraint];
}

static NSView *subview(NSView *parent) {
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:view];
    return view;
}

static BOOL isRect(NSView *view, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    NSRect r = [view frame];
    return fabs(r.origin.x - x) < 0.01 && fabs(r.origin.y - y) < 0.01 && fabs(r.size.width - width) < 0.01 &&
           fabs(r.size.height - height) < 0.01;
}

static void testLayout(unsigned seed) {
    static const float priorities[] = {49, 250, 251, 490, 510, 749, 750, 999};
    static const CGFloat multipliers[] = {1, 0.001, 1000, 0.01, 1.0 / 3, 37.3, 16.0 / 9};
    state = seed;
    NSView *host = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 1280, 825)] autorelease];
    NSMutableArray *all = [NSMutableArray array], *changing = [NSMutableArray array];
    NSView *pane = subview(host), *bar = subview(pane);
    add(all, [[pane leadingAnchor] constraintEqualToAnchor:[host leadingAnchor]], 1000);
    add(all, [[pane trailingAnchor] constraintEqualToAnchor:[host trailingAnchor]], 1000);
    add(all, [[pane topAnchor] constraintEqualToAnchor:[host topAnchor]], 1000);
    add(all, [[pane bottomAnchor] constraintEqualToAnchor:[host bottomAnchor]], 1000);
    add(all, [[bar widthAnchor] constraintEqualToAnchor:[pane widthAnchor]], 1000);
    add(all, [[bar centerXAnchor] constraintEqualToAnchor:[pane centerXAnchor]], 1000);
    add(all, [[bar bottomAnchor] constraintEqualToAnchor:[pane bottomAnchor]], 1000);
    add(all, [[bar heightAnchor] constraintEqualToConstant:50], 1000);

    NSMutableArray *views = [NSMutableArray arrayWithObject:bar];
    for (int i = 0; i < 40; i++) {
        NSView *view = subview(pane), *other = [views objectAtIndex:[views count] - 1 - below([views count] < 6 ? [views count] : 6)];
        for (int k = 0; k < 4; k++) {
            CGFloat multiplier = multipliers[below(7)], constant = below(400);
            NSLayoutDimension *size = k & 1 ? [view heightAnchor] : [view widthAnchor];
            NSLayoutDimension *from = below(2) ? [other widthAnchor] : [other heightAnchor];
            NSLayoutConstraint *c = below(2) ? [size constraintEqualToAnchor:from multiplier:multiplier constant:constant]
                                             : [size constraintLessThanOrEqualToAnchor:from multiplier:multiplier constant:constant];
            add(all, c, priorities[below(8)]);
            [changing addObject:c];
        }
        add(all, [[view leadingAnchor] constraintEqualToAnchor:[other trailingAnchor] constant:below(20)], priorities[below(8)]);
        add(all, [[view topAnchor] constraintEqualToAnchor:[other bottomAnchor] constant:below(20)], priorities[below(8)]);
        [views addObject:view];
    }
    [NSLayoutConstraint activateConstraints:all];

    for (int pass = 0; pass < 12; pass++) {
        CGFloat width = 684 + 50 * pass, height = 779 - 20 * pass;
        [host setFrameSize:NSMakeSize(width, height)];
        NSLayoutConstraint *c = [changing objectAtIndex:below([changing count])];
        [c setConstant:[c constant] + below(20)];
        [host layoutSubtreeIfNeeded];
        if (!isRect(pane, 0, 0, width, height) || !isRect(bar, 0, 0, width, 50)) {
            printf("FAIL layout %u, pass %d: pane %s, bar %s in a host of %g x %g\n", seed, pass,
                   [NSStringFromRect([pane frame]) UTF8String], [NSStringFromRect([bar frame]) UTF8String], width, height);
            failures++;
            return;
        }
    }
}

int main(void) {
    for (unsigned seed = 1; seed <= 60; seed++) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        testLayout(seed);
        [pool release];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
