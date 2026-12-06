// Copyright (C) 2026 Lubos Dolezel
//
// A layout pass that only applies values a view already has settles: the window's layout and display cycles stop
// instead of running again at every run loop wake. Covered here:
//  mode 0: a view placed by constraints whose -layout sets its own frame to the frame it has and invalidates its
//          intrinsic size, which stays the same;
//  mode 1: the same view, whose -updateConstraints asks for a layout (a hosting view that lays its content out from
//          its constraint update); the invalidation made by the pass is not a reason for another pass;
//  mode 2: a view that changes a value during -layout (its intrinsic width, once, and the frame of a subview it sizes
//          to its own bounds) still gets the change applied in the same cycle, and then settles;
//  mode 3: a view placed by its frame (translatesAutoresizingMaskIntoConstraints = YES) that does the same as mode 0;
//  mode 4: modes 1 and 2 together: the hosting view's content changes its size for real, once, and the cycles settle;
//  mode 5: a view that is the root of its own pass (in no window) and changes its intrinsic size in -layout still has
//          its constraints updated afterwards: the pass read no intrinsic size from its root, so nothing is dropped.
// In every mode the -layout, -updateConstraints and -drawRect: counts stop growing once the window has been shown: two
// further seconds of run loop add none, and the whole run stays under a small bound.
// The rule is ours, not measured on macOS: an update that only an intrinsic size invalidation asked for is dropped when
// the invalidation was made by the pass and the view answers what the pass read; an invalidation made outside a pass
// still asks for the update.
// Build: clang -framework AppKit appkit-layout-settles-on-equal-values.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); failures++; } } while (0)

static int gMode, layouts, updates, draws;

@interface HostView : NSView {
@public
    CGFloat width;
    NSView *content;
}
@end
@implementation HostView
- (NSSize) intrinsicContentSize { return NSMakeSize(width, 20); }
- (void) updateConstraints {
    [super updateConstraints];
    updates++;
    if (gMode == 1 || gMode == 4)
        [self setNeedsLayout: YES];
}
- (void) layout {
    [super layout];
    layouts++;
    [self setFrame: [self frame]];
    if (gMode == 2 || gMode == 4 || gMode == 5)
        width = 120;
    [self invalidateIntrinsicContentSize];
    if (content != nil)
        [content setFrame: [self bounds]];
}
- (void) drawRect: (NSRect) rect { draws++; }
@end

static void spin(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

static void runDetachedRoot(void) {
    gMode = 5;
    layouts = updates = draws = 0;
    HostView *host = [[[HostView alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)] autorelease];
    host->width = 80;
    [host setTranslatesAutoresizingMaskIntoConstraints: NO];
    [host setNeedsLayout: YES];
    [host layoutSubtreeIfNeeded];
    CHECK(layouts >= 1 && layouts <= 3, "mode 5 layouts %d", layouts);
    CHECK(updates >= 1 && updates <= 3, "mode 5 constraint updates after the size changed in -layout: %d", updates);
    fprintf(stderr, "mode 5: layouts %d, updates %d\n", layouts, updates);
}

static void runCase(int mode) {
    gMode = mode;
    layouts = updates = draws = 0;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(-30000, -30000, 400, 300)
                                                   styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    NSView *root = [window contentView];
    HostView *host = [[[HostView alloc] initWithFrame: NSMakeRect(10, 10, 80, 20)] autorelease];
    host->width = 80;
    NSView *content = nil;
    if (mode == 2 || mode == 4) {
        content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 5, 5)] autorelease];
        [host addSubview: content];
        host->content = content;
    }
    [root addSubview: host];
    if (mode != 3) {
        [host setTranslatesAutoresizingMaskIntoConstraints: NO];
        [NSLayoutConstraint activateConstraints: @[
            [[host leadingAnchor] constraintEqualToAnchor: [root leadingAnchor] constant: 10],
            [[host topAnchor] constraintEqualToAnchor: [root topAnchor] constant: 10]]];
    }

    [window orderFront: nil];
    spin(0.5);
    NSSize expected = NSMakeSize(mode == 2 || mode == 4 ? 120 : 80, 20);
    CHECK(NSEqualSizes([host frame].size, expected) && NSMinX([host frame]) == 10, "mode %d shown: %g,%g,%g,%g", mode,
          [host frame].origin.x, [host frame].origin.y, [host frame].size.width, [host frame].size.height);
    if (mode == 2 || mode == 4)
        CHECK(NSEqualRects([content frame], [host bounds]), "mode %d content: %g,%g,%g,%g", mode, [content frame].origin.x,
              [content frame].origin.y, [content frame].size.width, [content frame].size.height);

    int shownLayouts = layouts, shownUpdates = updates, shownDraws = draws;
    spin(2.0);
    CHECK(layouts == shownLayouts && updates == shownUpdates,
          "mode %d two idle seconds: layouts %d -> %d, constraint updates %d -> %d", mode, shownLayouts, layouts, shownUpdates,
          updates);
    CHECK(draws <= shownDraws + 1, "mode %d two idle seconds: draws %d -> %d", mode, shownDraws, draws);
    CHECK(shownLayouts <= 6 && shownUpdates <= 6, "mode %d took %d layouts and %d constraint updates to settle", mode,
          shownLayouts, shownUpdates);
    fprintf(stderr, "mode %d: layouts %d, updates %d, draws %d\n", mode, layouts, updates, draws);
    [window orderOut: nil];
    [window close];
    [window release];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    [NSApp finishLaunching];
    for (int mode = 0; mode < 5; mode++)
        runCase(mode);
    runDetachedRoot();
    if (failures == 0)
        printf("PASS appkit-layout-settles-on-equal-values\n");
    [pool release];
    return failures != 0;
}
