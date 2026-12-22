// Copyright (C) 2026 Lubos Dolezel
//
// The height of a view that no constraint sizes (translatesAutoresizingMaskIntoConstraints = NO, leading and top
// pinned to its superview) when a subview of it is constrained to one of its edges. The application gave the view
// the height 200; the layout pass keeps it unless a constraint names an edge of the view that is not the origin edge
// of the space the constraint lives in. A constraint between the view and a subview lives in the view's own space (the
// origin edge is the bottom of an unflipped view and the top of a flipped one); any other constraint lives in the
// superview's space.
// Observed on macOS 26.7.3 (x86_64) with this program: the expected values below are what it prints there. A
// subview that translates its autoresizing mask does not size the view (last two rows).
// Build: clang -fobjc-arc -framework AppKit appkit-layout-underconstrained-subview-edge.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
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

enum { ChildTopToTop, ChildBottomToBottom, ChildCenterToCenter, ChildTopToBottom, ChildAutoresizing, ChildNone };
static const char *const names[] = {"child.top = view.top", "child.bottom = view.bottom", "child.centerY = view.centerY",
                                    "child.top = view.bottom", "child translating its mask", "no subview"};

static CGFloat heightAfterSet(BOOL boxFlipped, BOOL viewFlipped, int edge) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(-30000, -30000, 800, 800)
                                                   styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    NSView *box = boxFlipped ? [[FlippedView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)]
                             : [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)];
    [[window contentView] addSubview: box];
    NSView *view = viewFlipped ? [[FlippedView alloc] initWithFrame: NSMakeRect(300, 20, 100, 150)]
                               : [[NSView alloc] initWithFrame: NSMakeRect(300, 20, 100, 150)];
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [box addSubview: view];
    [NSLayoutConstraint activateConstraints: @[
        [[view leadingAnchor] constraintEqualToAnchor: [box leadingAnchor] constant: 300],
        [[view topAnchor] constraintEqualToAnchor: [box topAnchor] constant: 20]]];
    if (edge != ChildNone) {
        NSView *child = [[NSView alloc] initWithFrame: NSMakeRect(10, 120, 20, 20)];
        [view addSubview: child];
        if (edge != ChildAutoresizing) {
            [child setTranslatesAutoresizingMaskIntoConstraints: NO];
            NSMutableArray *constraints = [NSMutableArray arrayWithObjects:
                [[child leadingAnchor] constraintEqualToAnchor: [view leadingAnchor] constant: 10],
                [[child widthAnchor] constraintEqualToConstant: 20],
                [[child heightAnchor] constraintEqualToConstant: 20], nil];
            switch (edge) {
            case ChildTopToTop:
                [constraints addObject: [[child topAnchor] constraintEqualToAnchor: [view topAnchor] constant: 10]]; break;
            case ChildBottomToBottom:
                [constraints addObject: [[child bottomAnchor] constraintEqualToAnchor: [view bottomAnchor] constant: -10]]; break;
            case ChildCenterToCenter:
                [constraints addObject: [[child centerYAnchor] constraintEqualToAnchor: [view centerYAnchor]]]; break;
            default:
                [constraints addObject: [[child topAnchor] constraintEqualToAnchor: [view bottomAnchor] constant: 10]]; break;
            }
            [NSLayoutConstraint activateConstraints: constraints];
        }
    }
    [window orderFront: nil];
    spin(0.5);
    [view setFrame: NSMakeRect(300, 20, 100, 200)];
    spin(0.5);
    CGFloat height = [view frame].size.height;
    [window orderOut: nil];
    [window close];
    return height;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        // Expected height by [box flipped][view flipped][edge]; 200 is the application's, 0 is the solved one.
        static const int expected[2][2][6] = {
            {{0, 0, 0, 0, 0, 0}, {0, 0, 0, 0, 0, 0}},
            {{0, 200, 0, 200, 200, 200}, {200, 0, 0, 0, 200, 200}},
        };
        for (int boxFlipped = 0; boxFlipped < 2; boxFlipped++)
            for (int viewFlipped = 0; viewFlipped < 2; viewFlipped++)
                for (int edge = 0; edge < 6; edge++) {
                    CGFloat height = heightAfterSet(boxFlipped, viewFlipped, edge);
                    if (height != expected[boxFlipped][viewFlipped][edge]) {
                        fprintf(stderr, "FAIL box flipped %d, view flipped %d, %s: height %g, expected %d\n", boxFlipped,
                                viewFlipped, names[edge], height, expected[boxFlipped][viewFlipped][edge]);
                        failures++;
                    }
                }
    }
    if (failures == 0)
        printf("PASS appkit-layout-underconstrained-subview-edge\n");
    return failures != 0;
}
