// Copyright (C) 2026 Lubos Dolezel
//
// A view laid out with constraints that say nothing about its width or height keeps the size it has, as it keeps the
// position of an axis no constraint mentions (appkit-layout-underconstrained-origin.m). The Auto Layout documentation
// calls such a layout ambiguous and says the system picks one of the valid solutions, so any size is allowed; the one
// chosen here moves nothing the constraints do not decide, where the size used to be 0, which blanks a view that an
// application sizes from its own layout code (a view that no constraint sizes in a window laid out by hand).
// Observed on macOS 26.1, tier 2. Probe P30 (xcode-mac-requests item 20, ui-dev/runs/p30-undetermined-size/p30-out.txt):
// a view no constraint mentions keeps its whole frame (structure=none), and a width a constraint mentions is the solver's
// (structure=width 250, structure=sibling 0). Probe P30b (item 25, ui-dev/runs/p30b-flipped-position/p30b-out.txt): with a
// leading constraint and one vertical constraint the width the view had is kept, and the height is kept when the vertical
// constraint names the edge of the frame origin (the bottom edge in an unflipped superview, the top edge in a flipped one) or
// nothing, and ends at 0 for the other edge and the centre, which are origin + height (the "placed" rows below cite the lines).
// A size an intrinsic size mentions is still the solver's.
// Not what macOS does, on purpose: moving only the origin of a view no constraint places makes macOS lay the superview out
// again (p30b-out.txt lines 50-53); this engine does not (appkit-layout-sized-view-frame-settles.m).
// Build: clang -framework AppKit appkit-layout-underconstrained-size.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECK_RECT(actual, expected) do { NSRect a_ = (actual), e_ = (expected); if (!NSEqualRects(a_, e_)) { \
    fprintf(stderr, "FAIL line %d: %g,%g,%g,%g expected %g,%g,%g,%g\n", __LINE__, a_.origin.x, a_.origin.y, a_.size.width, \
            a_.size.height, e_.origin.x, e_.origin.y, e_.size.width, e_.size.height); failures++; } } while (0)

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL) isFlipped { return YES; }
@end

// An intrinsic width and nothing on the height.
@interface WidthOnly : NSView
@end
@implementation WidthOnly
- (NSSize) intrinsicContentSize { return NSMakeSize(90, NSViewNoIntrinsicMetric); }
@end

static NSView *child(NSView *parent, NSView *view) {
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [parent addSubview: view];
    return view;
}

// The frame origin y (minY) of a view 200 high in the superview, placed by leading and a vertical constraint of the given kind
// (0 top + 9, 1 bottom - 9, 2 centerY, 3 none: the y the view had), at the given height.
static CGFloat expectedY(int kind, BOOL flipped, CGFloat height, CGFloat keptY) {
    switch (kind) {
    case 0: return flipped ? 9 : 200 - 9 - height;
    case 1: return flipped ? 200 - 9 - height : 9;
    case 2: return 100 - height / 2;
    default: return keptY;
    }
}

static void runCase(Class parentClass) {
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    NSView *parent = [[[parentClass alloc] initWithFrame: NSMakeRect(100, 50, 200, 200)] autorelease];
    [root addSubview: parent];

    // No constraint mentions the view: its frame is what it was given, before and after the layout, and layout passes made
    // for another reason change nothing.
    NSView *loose = child(parent, [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 5, 5)] autorelease]);
    [loose setFrameSize: NSMakeSize(525, 40)];
    [root layoutSubtreeIfNeeded];
    CHECK_RECT([loose frame], NSMakeRect(10, 20, 525, 40));
    for (int i = 0; i < 2; i++) {
        [root setNeedsLayout: YES];
        [root layoutSubtreeIfNeeded];
        CHECK_RECT([loose frame], NSMakeRect(10, 20, 525, 40));
    }

    // A loose view holding a plain (autoresizing) subview also keeps its full frame across size and margin masks.
    NSUInteger subMasks[] = {
        NSViewWidthSizable | NSViewHeightSizable,
        NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin,
    };
    for (int m = 0; m < 2; m++) {
        NSView *looseWithSub = child(parent, [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 525, 40)] autorelease]);
        NSView *sub = [[[NSView alloc] initWithFrame: NSMakeRect(2, 3, 10, 10)] autorelease];
        [sub setAutoresizingMask: subMasks[m]];
        [looseWithSub addSubview: sub];
        [root layoutSubtreeIfNeeded];
        CHECK_RECT([looseWithSub frame], NSMakeRect(10, 20, 525, 40));
        [looseWithSub removeFromSuperview];
    }

    // The position: leading and one vertical constraint (tier 2, P30 and P30b). The width stays what the view had. The height
    // stays when the vertical constraint names the origin edge (unflipped: bottom, flipped: top) and is solved, ending at 0,
    // for the other edge and the centre. Rows: P30b lines 2/4 (unflipped top), 8/10 (unflipped bottom), 14/16 (unflipped
    // centerY), 26/28 (flipped top), 32/34 (flipped bottom), 38/40 (flipped centerY), 22/46 (none), P30 line 21 (unflipped top).
    BOOL flipped = [parent isFlipped];
    // Each kind bare and holding a plain (autoresizing) subview, whose own constraints are local to the parent and neither
    // decide the height nor count as constraining the parent's origin (tier 3: inferred, no probe has a subview in the view).
    for (int round = 0; round < 8; round++) {
        int kind = round % 4;
        BOOL withSubview = round >= 4;
        static const char *const kindNames[] = {"top", "bottom", "centerY", "none"};
        NSView *placed = child(parent, [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 5, 5)] autorelease]);
        if (withSubview)
            [placed addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(2, 3, 10, 10)] autorelease]];
        NSMutableArray *constraints = [NSMutableArray arrayWithObject:
            [[placed leadingAnchor] constraintEqualToAnchor: [parent leadingAnchor] constant: 7]];
        if (kind == 0) [constraints addObject: [[placed topAnchor] constraintEqualToAnchor: [parent topAnchor] constant: 9]];
        if (kind == 1) [constraints addObject: [[placed bottomAnchor] constraintEqualToAnchor: [parent bottomAnchor] constant: -9]];
        if (kind == 2) [constraints addObject: [[placed centerYAnchor] constraintEqualToAnchor: [parent centerYAnchor]]];
        [NSLayoutConstraint activateConstraints: constraints];
        [placed setFrameSize: NSMakeSize(525, 40)];
        [root layoutSubtreeIfNeeded];
        BOOL originEdge = kind == 3 || (kind == 0 && flipped) || (kind == 1 && !flipped);
        CGFloat height = originEdge ? 40 : 0, y = expectedY(kind, flipped, height, 0);
        if ([placed frame].origin.x != 7 || [placed frame].size.width != 525 || [placed frame].size.height != height ||
            [placed frame].origin.y != y) {
            fprintf(stderr, "FAIL line %d: %s superview, %s%s: %g,%g,%g,%g expected 7,%g,525,%g\n", __LINE__,
                    flipped ? "flipped" : "unflipped", kindNames[kind], withSubview ? " with a subview" : "", [placed frame].origin.x, [placed frame].origin.y,
                    [placed frame].size.width, [placed frame].size.height, y, height);
            failures++;
        }
        NSRect settled = [placed frame];
        for (int i = 0; i < 2; i++) {
            [root setNeedsLayout: YES];
            [root layoutSubtreeIfNeeded];
            CHECK_RECT([placed frame], settled);
        }
        // A frame the application sets again (P30b "set" then "idle" rows, e.g. lines 3-4, 9-10, 21-22): the width it gave
        // stays, the origin is solved again for a placed edge or kept for none, and the height follows the rule above.
        [placed setFrame: NSMakeRect(40, 25, 300, 150)];
        [root layoutSubtreeIfNeeded];
        CHECK([placed frame].origin.x == 7);
        CHECK([placed frame].size.width == 300);
        CHECK([placed frame].size.height == (originEdge ? 150 : 0));
        CHECK([placed frame].origin.y == expectedY(kind, flipped, originEdge ? 150 : 0, 25));
        [placed removeFromSuperview];
    }

    // A width that only another view's constraint mentions is the solver's, and goes to 0 (P30 structure=sibling,
    // doc=(30,1104,0,0) sib=(400,1084,0,20)).
    NSView *shared = child(parent, [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)] autorelease]);
    NSView *twin = child(parent, [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 70, 20)] autorelease]);
    [NSLayoutConstraint activateConstraints: @[
        [[shared leadingAnchor] constraintEqualToAnchor: [parent leadingAnchor] constant: 1],
        [[shared topAnchor] constraintEqualToAnchor: [parent topAnchor] constant: 2],
        [[twin leadingAnchor] constraintEqualToAnchor: [parent leadingAnchor] constant: 100],
        [[twin topAnchor] constraintEqualToAnchor: [parent topAnchor] constant: 2],
        [[twin widthAnchor] constraintEqualToAnchor: [shared widthAnchor]]]];
    [root layoutSubtreeIfNeeded];
    CHECK([shared frame].size.width == 0);
    CHECK([twin frame].size.width == 0);

    // The width is decided by a constraint, the height by nothing.
    NSView *narrow = child(parent, [[[NSView alloc] initWithFrame: NSMakeRect(3, 4, 5, 33)] autorelease]);
    [NSLayoutConstraint activateConstraints: @[[[narrow widthAnchor] constraintEqualToConstant: 60]]];
    [root layoutSubtreeIfNeeded];
    CHECK([narrow frame].size.width == 60);
    CHECK([narrow frame].size.height == 33);

    // An intrinsic width decides the width; nothing decides the height.
    NSView *label = child(parent, [[[WidthOnly alloc] initWithFrame: NSMakeRect(3, 4, 5, 18)] autorelease]);
    [root layoutSubtreeIfNeeded];
    CHECK([label frame].size.width == 90);
    CHECK([label frame].size.height == 18);

    // A size a constraint mentions is the solver's, whatever frame the view was given.
    NSView *decided = child(parent, [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 5, 5)] autorelease]);
    [NSLayoutConstraint activateConstraints: @[
        [[decided widthAnchor] constraintEqualToConstant: 60],
        [[decided heightAnchor] constraintEqualToConstant: 40]]];
    [decided setFrameSize: NSMakeSize(300, 300)];
    [root setNeedsLayout: YES];
    [root layoutSubtreeIfNeeded];
    CHECK([decided frame].size.width == 60);
    CHECK([decided frame].size.height == 40);

    // A view that is laid out by an autoresizing mask is not touched.
    NSView *masked = [[[NSView alloc] initWithFrame: NSMakeRect(1, 2, 30, 40)] autorelease];
    [parent addSubview: masked];
    [root setNeedsLayout: YES];
    [root layoutSubtreeIfNeeded];
    CHECK_RECT([masked frame], NSMakeRect(1, 2, 30, 40));
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    runCase([NSView class]);
    runCase([FlippedView class]);
    [pool drain];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
