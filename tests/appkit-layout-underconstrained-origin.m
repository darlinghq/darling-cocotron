// Copyright (C) 2026 Lubos Dolezel
//
// A view laid out with constraints that say nothing about one axis of its position keeps that axis of the
// position it has in its superview. The Auto Layout documentation calls such a layout ambiguous and says the
// system picks one of the valid solutions, so any position is allowed; the one chosen here moves nothing the
// constraints do not decide, where the position used to be the root's origin, which is a negative or far
// away position inside a superview that is not at the root's origin.
// The documented contract only requires one valid solution; the kept position is what macOS 26.7.3 and 10.14.4
// (x86_64 and i386) give, this test passes there unchanged.
// Build: clang -framework AppKit appkit-layout-underconstrained-origin.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL) isFlipped { return YES; }
@end

static NSView *sizedChild(NSView *parent, NSRect frame) {
    NSView *child = [[[NSView alloc] initWithFrame: frame] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints: NO];
    [parent addSubview: child];
    [NSLayoutConstraint activateConstraints: @[
        [[child widthAnchor] constraintEqualToConstant: 60],
        [[child heightAnchor] constraintEqualToConstant: 40]]];
    return child;
}

static void runCase(Class parentClass) {
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    NSView *parent = [[[parentClass alloc] initWithFrame: NSMakeRect(100, 50, 200, 200)] autorelease];
    [root addSubview: parent];

    // Constrained in size only: the position is the frame's own.
    NSView *child = sizedChild(parent, NSMakeRect(10, 20, 5, 5));
    [root layoutSubtreeIfNeeded];
    CHECK(NSEqualRects([child frame], NSMakeRect(10, 20, 60, 40)));

    // The position follows the view, not the layout: a moved view stays where it was put, and a moved
    // superview does not carry the view to the root's origin.
    [child setFrameOrigin: NSMakePoint(30, 70)];
    [parent setFrameOrigin: NSMakePoint(120, 80)];
    [root setNeedsLayout: YES];
    [root layoutSubtreeIfNeeded];
    CHECK(NSEqualRects([child frame], NSMakeRect(30, 70, 60, 40)));

    // An axis the constraints do decide stays decided by them; only the other axis is kept.
    NSView *pinned = sizedChild(parent, NSMakeRect(11, 22, 5, 5));
    [NSLayoutConstraint activateConstraints: @[
        [[pinned leadingAnchor] constraintEqualToAnchor: [parent leadingAnchor] constant: 7]]];
    [root setNeedsLayout: YES];
    [root layoutSubtreeIfNeeded];
    CHECK([pinned frame].origin.x == 7);
    CHECK([pinned frame].origin.y == 22);
    CHECK(NSEqualSizes([pinned frame].size, NSMakeSize(60, 40)));
}

// Parents that make the relative frame differ from the frame the solver sees: a bounds origin, and a clip view,
// whose bounds origin is a scroll position the layout does not add.
static void runBoundsCase(Class parentClass) {
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    NSView *parent = [[[parentClass alloc] initWithFrame: NSMakeRect(100, 50, 200, 200)] autorelease];
    [root addSubview: parent];
    [parent setBoundsOrigin: NSMakePoint(20, 30)];
    CHECK([parent bounds].origin.x == 20 && [parent bounds].origin.y == 30);
    NSView *child = sizedChild(parent, NSMakeRect(10, 20, 5, 5));
    [root layoutSubtreeIfNeeded];
    CHECK(NSEqualRects([child frame], NSMakeRect(10, 20, 60, 40)));
}

// A superview that is itself laid out by size constraints only keeps its own place, and so does its subview.
static void runNestedCase(Class parentClass) {
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    NSView *outer = [[[parentClass alloc] initWithFrame: NSMakeRect(40, 30, 300, 250)] autorelease];
    [root addSubview: outer];
    NSView *middle = sizedChild(outer, NSMakeRect(100, 50, 5, 5));
    NSView *child = sizedChild(middle, NSMakeRect(10, 20, 5, 5));
    [root layoutSubtreeIfNeeded];
    CHECK(NSEqualRects([middle frame], NSMakeRect(100, 50, 60, 40)));
    CHECK(NSEqualRects([child frame], NSMakeRect(10, 20, 60, 40)));
}

static void runHiddenCase(void) {
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(100, 50, 200, 200)] autorelease];
    [root addSubview: parent];
    NSView *child = sizedChild(parent, NSMakeRect(10, 20, 5, 5));
    [child setHidden: YES];
    [root layoutSubtreeIfNeeded];
    CHECK(NSEqualRects([child frame], NSMakeRect(10, 20, 60, 40)));
}

// A constraint that mentions the position only to cancel it (trailing = leading + 50) leaves the position open.
static void runCancellingCase(void) {
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(100, 50, 200, 200)] autorelease];
    [root addSubview: parent];
    NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 5, 5)] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints: NO];
    [parent addSubview: child];
    [NSLayoutConstraint activateConstraints: @[
        [[child trailingAnchor] constraintEqualToAnchor: [child leadingAnchor] constant: 50],
        [[child heightAnchor] constraintEqualToConstant: 40]]];
    [root layoutSubtreeIfNeeded];
    CHECK(NSEqualRects([child frame], NSMakeRect(10, 20, 50, 40)));
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    runCase([NSView class]);
    runCase([FlippedView class]);
    runBoundsCase([NSView class]);
    runBoundsCase([NSClipView class]);
    runNestedCase([NSView class]);
    runNestedCase([FlippedView class]);
    runHiddenCase();
    runCancellingCase();
    if (failures == 0)
        printf("PASS appkit-layout-underconstrained-origin\n");
    [pool release];
    return failures != 0;
}
