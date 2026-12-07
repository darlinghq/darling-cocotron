// Copyright (C) 2026 Lubos Dolezel
//
// A view laid out with constraints that say nothing about its width or height keeps the size it has, as it keeps the
// position of an axis no constraint mentions (appkit-layout-underconstrained-origin.m). The Auto Layout documentation
// calls such a layout ambiguous and says the system picks one of the valid solutions, so any size is allowed; the one
// chosen here moves nothing the constraints do not decide, where the size used to be 0, which blanks a view that an
// application sizes from its own layout code (a view that no constraint sizes in a window laid out by hand).
// Inferred from the origin case, not observed on macOS (probe P30, xcode-mac-requests item 20): the kept size is not
// something the documentation promises. A size a constraint or an intrinsic size mentions is still the solver's.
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

    // Only the position: leading and top. The size stays what the view had.
    NSView *placed = child(parent, [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 5, 5)] autorelease]);
    [NSLayoutConstraint activateConstraints: @[
        [[placed leadingAnchor] constraintEqualToAnchor: [parent leadingAnchor] constant: 7],
        [[placed topAnchor] constraintEqualToAnchor: [parent topAnchor] constant: 9]]];
    [placed setFrameSize: NSMakeSize(525, 40)];
    [root layoutSubtreeIfNeeded];
    CHECK([placed frame].origin.x == 7);
    CHECK([placed frame].size.width == 525);
    CHECK([placed frame].size.height == 40);
    // the top edge is where the constraint puts it, whichever way the superview runs
    CHECK([placed frame].origin.y == ([parent isFlipped] ? 9 : 200 - 9 - 40));
    NSRect settled = [placed frame];
    for (int i = 0; i < 2; i++) {
        [root setNeedsLayout: YES];
        [root layoutSubtreeIfNeeded];
        CHECK_RECT([placed frame], settled);
    }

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
