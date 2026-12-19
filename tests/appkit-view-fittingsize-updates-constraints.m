// Copyright (C) 2026 Lubos Dolezel
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

// -[NSView fittingSize] runs the update-constraints phase first, so a view that adds its constraints
// in -updateConstraints measures correctly before any layout pass. The update is skipped for a
// view in its own -updateConstraints, or inside one that is: a
// -updateConstraints that measures a view neither recurses nor hangs, and one that measures a content
// view it just created gets that view's real size. Measuring from -layout runs the update too (macOS
// 26.1, P12b: 77x33, one update for a new subview, two for an existing one flagged first).
// macOS recurses without limit for a view that re-flags itself and measures itself from its own
// -updateConstraints (P12c), so that case is not tested.

static int failures;

static void expectTrue(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static BOOL near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.01; }

@interface SizedOnUpdate : NSView {
@public
    int updates;
    BOOL added;
}
@end
@implementation SizedOnUpdate
- (void) updateConstraints {
    updates++;
    if (!added) {
        added = YES;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        [self.widthAnchor constraintEqualToConstant: 123].active = YES;
        [self.heightAnchor constraintEqualToConstant: 45].active = YES;
    }
    [super updateConstraints];
}
@end

@interface MeasuringParent : NSView {
@public
    int updates;
    BOOL added;
    NSView *child;
    NSSize measured;
}
@end
@implementation MeasuringParent
- (void) updateConstraints {
    updates++;
    if (!added) {
        added = YES;
        // Measuring a subview from the update phase: the child is already updated (subtree
        // updates run from descendants up), so this must not update it again or recurse.
        measured = [child fittingSize];
        [self.leadingAnchor constraintEqualToAnchor: child.leadingAnchor].active = YES;
        [self.trailingAnchor constraintEqualToAnchor: child.trailingAnchor constant: 10].active = YES;
        [self.topAnchor constraintEqualToAnchor: child.topAnchor].active = YES;
        [self.bottomAnchor constraintEqualToAnchor: child.bottomAnchor constant: 5].active = YES;
    }
    [super updateConstraints];
}
@end

// Adds a 40x30 size in its own update phase, like a content view a container creates and measures.
@interface ContentView : NSView
@end
@implementation ContentView
- (void) updateConstraints {
    if (self.constraints.count == 0) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        [self.widthAnchor constraintEqualToConstant: 40].active = YES;
        [self.heightAnchor constraintEqualToConstant: 30].active = YES;
    }
    [super updateConstraints];
}
@end

@interface ContainerMeasuring : NSView {
@public
    NSSize measured;
    int updates;
}
@end
@implementation ContainerMeasuring
- (void) updateConstraints {
    if (updates++ == 0) {
        ContentView *content = [[ContentView alloc] initWithFrame: NSZeroRect];
        [self addSubview: content];
        measured = [content fittingSize];
    }
    [super updateConstraints];
}
@end

// Adds a 77x33 size in its update phase.
@interface Sized77 : NSView {
@public
    int updates;
}
@end
@implementation Sized77
- (void) updateConstraints {
    updates++;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    [self.widthAnchor constraintEqualToConstant: 77].active = YES;
    [self.heightAnchor constraintEqualToConstant: 33].active = YES;
    [super updateConstraints];
}
@end

// In a window, calls -fittingSize on a subview from its own -layout, once.
@interface LayoutMeasuring : NSView {
@public
    Sized77 *sub;
    BOOL existing, did;
    NSSize measured;
    int updatesAtMeasure;
}
@end
@implementation LayoutMeasuring
- (BOOL) translatesAutoresizingMaskIntoConstraints { return NO; }
- (void) layout {
    [super layout];
    if (did)
        return;
    did = YES;
    if (existing) {
        [sub setNeedsUpdateConstraints: YES];
    } else {
        sub = [[Sized77 alloc] initWithFrame: NSZeroRect];
        [self addSubview: sub];
    }
    measured = [sub fittingSize];
    updatesAtMeasure = sub->updates;
}
@end

static LayoutMeasuring *layOutMeasuring(BOOL existing) {
    LayoutMeasuring *host = [[LayoutMeasuring alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
    host->existing = existing;
    if (existing) {
        host->sub = [[Sized77 alloc] initWithFrame: NSZeroRect];
        [host addSubview: host->sub];
    }
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES];
    [window setContentView: host];
    [host setNeedsLayout: YES];
    [host layoutSubtreeIfNeeded];
    return host;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        SizedOnUpdate *view = [[SizedOnUpdate alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        NSSize size = [view fittingSize];
        expectTrue(near(size.width, 123) && near(size.height, 45), "fittingSize without a layout call returns 123x45");
        expectTrue(view->updates == 1, "-updateConstraints ran once");
        size = [view fittingSize];
        expectTrue(near(size.width, 123) && near(size.height, 45) && view->updates == 1,
                   "a second fittingSize gives the same size without another update");

        NSView *plain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)];
        size = [plain fittingSize];
        expectTrue(near(size.width, 0) && near(size.height, 0), "a view with nothing to update still fits 0x0");

        // Re-entrancy. The child is 60x20. Its measuring from the parent's update phase gives 60x20.
        // The parent is pinned to the child with trailing +10 and bottom +5 slack, so its own fitting
        // size is 70x25.
        MeasuringParent *parent = [[MeasuringParent alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
        parent.translatesAutoresizingMaskIntoConstraints = NO;
        SizedOnUpdate *inner = [[SizedOnUpdate alloc] initWithFrame: NSZeroRect];
        inner->added = YES;
        inner.translatesAutoresizingMaskIntoConstraints = NO;
        [inner.widthAnchor constraintEqualToConstant: 60].active = YES;
        [inner.heightAnchor constraintEqualToConstant: 20].active = YES;
        parent->child = inner;
        [parent addSubview: inner];
        size = [parent fittingSize];
        expectTrue(parent->updates == 1, "the parent updated once: fittingSize from its update phase did not recurse");
        expectTrue(near(parent->measured.width, 60) && near(parent->measured.height, 20),
                   "the child measured from the parent's update phase is 60x20");
        expectTrue(near(size.width, 70) && near(size.height, 25), "the parent fits the child plus 10 and 5: 70x25");
        [parent layoutSubtreeIfNeeded];
        expectTrue(parent->updates == 1, "layout did not update the parent again");

        // A container that creates a content view in its update phase and measures it gets the real size:
        // only the view being updated and its ancestors skip the update, not other views.
        ContainerMeasuring *container = [[ContainerMeasuring alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        [container updateConstraintsForSubtreeIfNeeded];
        expectTrue(near(container->measured.width, 40) && near(container->measured.height, 30),
                   "a view created and measured in the parent's update phase fits 40x30");

        // Measured from -layout (a new subview added there, then an existing one flagged there), the update runs.
        LayoutMeasuring *fresh = layOutMeasuring(NO);
        expectTrue(near(fresh->measured.width, 77) && near(fresh->measured.height, 33) && fresh->updatesAtMeasure == 1,
                   "fittingSize from -layout of a subview added there is 77x33 after one update (counted right after the call)");
        LayoutMeasuring *flagged = layOutMeasuring(YES);
        expectTrue(near(flagged->measured.width, 77) && near(flagged->measured.height, 33) && flagged->updatesAtMeasure == 2,
                   "fittingSize from -layout of an existing flagged subview is 77x33 after two updates");

        // macOS 26.1 (X45): after the pass the added subview is still 0x0 at the origin (no second solve), the
        // existing one is 77x33, neither is flagged for an update, and a second layout call changes nothing.
        NSRect flaggedFrame = flagged->sub.frame;
        expectTrue(NSEqualRects(fresh->sub.frame, NSMakeRect(0, 0, 0, 0)) && !fresh->sub.needsUpdateConstraints,
                   "the subview added in -layout ends 0x0 at the origin with no update pending");
        expectTrue(NSEqualRects(flaggedFrame, NSMakeRect(0, 0, 77, 33)) && !flagged->sub.needsUpdateConstraints,
                   "the existing subview flagged in -layout ends 77x33 at the origin with no update pending");
        // macOS also keeps the added subview at 0x0 through a second pass; Darling's next pass sizes it (known issue).
        [flagged layoutSubtreeIfNeeded];
        expectTrue(NSEqualRects(flagged->sub.frame, flaggedFrame),
                   "a second layoutSubtreeIfNeeded leaves the flagged subview's frame unchanged");

        // Measuring a stack view twice gives the same size: fittingSize adds no growth through the stack's own updates.
        NSStackView *stack = [[NSStackView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        stack.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        for (int i = 0; i < 2; i++) {
            NSView *item = [[NSView alloc] initWithFrame: NSZeroRect];
            item.translatesAutoresizingMaskIntoConstraints = NO;
            [item.widthAnchor constraintEqualToConstant: 30].active = YES;
            [item.heightAnchor constraintEqualToConstant: 20].active = YES;
            [stack addArrangedSubview: item];
        }
        BOOL threw = NO;
        NSSize first = NSZeroSize, second = NSZeroSize;
        BOOL laidOut = NO, flagAfterSecond = YES;
        @try {
            first = [stack fittingSize];
            [stack layoutSubtreeIfNeeded];
            laidOut = !stack.needsLayout;
            second = [stack fittingSize];
            flagAfterSecond = stack.needsLayout;
        } @catch (id e) {
            threw = YES;
        }
        expectTrue(!threw, "measuring a stack view twice does not throw");
        expectTrue(near(first.width, second.width) && near(first.height, second.height) && first.width > 0,
                   "a constraint-arranged stack view measures the same twice in a row");
        expectTrue(laidOut, "the stack view is laid out");
        expectTrue(!flagAfterSecond, "a second fittingSize does not mark the stack view for layout");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
