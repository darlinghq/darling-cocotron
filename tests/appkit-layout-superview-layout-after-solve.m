// Copyright (C) 2026 Lubos Dolezel
//
// What a document view that no constraint sizes (translatesAutoresizingMaskIntoConstraints = NO, pinned content,
// held up by a >= 200 x 200 minimum) is left with after layout passes, depending on how its host view sizes it.
// Measured on macOS 26.1 (black-box program: a window that is never shown, a plain host view of 1188 x 1124
// inside it, one document view with the minimum constraints directly or through a child pinned to its edges):
//   - a frame the application sets from outside layout, or in the host's -setFrameSize:, is solved back to 200 x 200
//     by the next layout pass, even one nothing marked dirty, and stays there through every later pass;
//   - a host whose -layout calls [super layout] and then sets the document view's frame to its bounds always has
//     the last word: the document view is at the host's size after the first pass and after every later one, also
//     after the host's size changes (1188 x 1124 to 1188 x 1124.5, window content size growing by 100 points).
// When the solver sizes the document view, no constraint places it, so its position is ambiguous (the Auto Layout
// documentation allows any valid solution): only its size is compared then. macOS 26.7.3 gives the host 1125 points
// for the 1124.5 high frame, so that step compares with the host's bounds.
// Build: clang -framework AppKit appkit-layout-superview-layout-after-solve.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static BOOL gSizeOnly;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECK_FRAME(step, actual, expected) do { NSRect a_ = (actual), e_ = (expected); \
    if (gSizeOnly ? !NSEqualSizes(a_.size, e_.size) : !NSEqualRects(a_, e_)) { \
    fprintf(stderr, "FAIL line %d: structure %s mode %d step %s: %g,%g,%g,%g expected %g,%g,%g,%g\n", __LINE__, \
            gInner ? "inner" : "direct", gMode, step, a_.origin.x, a_.origin.y, a_.size.width, a_.size.height, \
            e_.origin.x, e_.origin.y, e_.size.width, e_.size.height); failures++; } } while (0)

enum { SetOnce, SetInLayout, SetInSetFrameSize };
static int gMode;
static BOOL gInner;

@interface Host : NSView {
@public
    int mode;
    NSView *doc;
    int layoutCalls;
}
@end
@implementation Host
- (void) layout {
    [super layout];
    layoutCalls++;
    if (mode == SetInLayout && doc != nil)
        [doc setFrame: [self bounds]];
}
- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    if (mode == SetInSetFrameSize && doc != nil)
        [doc setFrame: NSMakeRect(0, 0, size.width, size.height)];
}
@end

static void runCase(int mode, BOOL innerStructure) {
    gMode = mode;
    gInner = innerStructure;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1300, 1200) styleMask: NSTitledWindowMask
                                                      backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    Host *host = [[[Host alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [host setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    host->mode = mode;
    [[window contentView] addSubview: host];

    NSView *doc = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    [doc setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSView *sized = doc;
    if (innerStructure) {
        NSView *inner = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [inner setTranslatesAutoresizingMaskIntoConstraints: NO];
        [doc addSubview: inner];
        [NSLayoutConstraint activateConstraints: @[
            [[inner leadingAnchor] constraintEqualToAnchor: [doc leadingAnchor]],
            [[inner trailingAnchor] constraintEqualToAnchor: [doc trailingAnchor]],
            [[inner topAnchor] constraintEqualToAnchor: [doc topAnchor]],
            [[inner bottomAnchor] constraintEqualToAnchor: [doc bottomAnchor]]]];
        sized = inner;
    }
    [NSLayoutConstraint activateConstraints: @[
        [[sized widthAnchor] constraintGreaterThanOrEqualToConstant: 200],
        [[sized heightAnchor] constraintGreaterThanOrEqualToConstant: 200]]];
    // A subview that follows the document view's size through its autoresizing mask (not part of the macOS program):
    // its frame changes when the host sizes the document view are no input for the next pass either.
    NSView *leaf = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 20, 20)] autorelease];
    [leaf setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [doc addSubview: leaf];
    [host addSubview: doc];
    host->doc = doc;

    NSRect minimum = NSMakeRect(0, 0, 200, 200);
    NSRect hostSize = NSMakeRect(0, 0, 1188, 1124);
    BOOL hostWins = mode == SetInLayout;
    gSizeOnly = !hostWins;

    [window layoutIfNeeded];
    CHECK_FRAME("first", [doc frame], hostWins ? hostSize : minimum);

    // The layout settles: later passes with nothing changed neither run the host's -layout nor move the view
    // (a pass that gave the host's frame back to the solver, or one that dirtied the host again, would not).
    int settled = host->layoutCalls;
    for (int i = 0; i < 5; i++) {
        [window layoutIfNeeded];
    }
    CHECK(host->layoutCalls == settled);
    CHECK_FRAME("settled", [doc frame], hostWins ? hostSize : minimum);

    [doc setFrame: hostSize];
    gSizeOnly = NO;
    CHECK_FRAME("set", [doc frame], hostSize);
    gSizeOnly = !hostWins;
    [window layoutIfNeeded];
    CHECK_FRAME("idle", [doc frame], hostWins ? hostSize : minimum);

    [host setNeedsLayout: YES];
    [window layoutIfNeeded];
    CHECK_FRAME("hostNL", [doc frame], hostWins ? hostSize : minimum);

    [host setNeedsUpdateConstraints: YES];
    [window layoutIfNeeded];
    CHECK_FRAME("hostNUC", [doc frame], hostWins ? hostSize : minimum);

    [doc setNeedsLayout: YES];
    [window layoutIfNeeded];
    CHECK_FRAME("docNL", [doc frame], hostWins ? hostSize : minimum);

    NSRect frame = [host frame];
    frame.size.height += 0.5;
    [host setFrame: frame];
    [window layoutIfNeeded];
    CHECK_FRAME("hostH", [doc frame], hostWins ? [host bounds] : minimum);
    CHECK([host frame].size.height >= 1124.5 && [host frame].size.height <= 1125);

    [window setContentSize: NSMakeSize(1400, 1300)];
    [window layoutIfNeeded];
    CHECK_FRAME("grow", [doc frame], hostWins ? [host bounds] : minimum);
    CHECK([host frame].size.width == 1288);

    NSView *sibling = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [sibling setTranslatesAutoresizingMaskIntoConstraints: NO];
    [host addSubview: sibling];
    [NSLayoutConstraint activateConstraints: @[
        [[sibling widthAnchor] constraintEqualToConstant: 80],
        [[sibling heightAnchor] constraintEqualToConstant: 20]]];
    [window layoutIfNeeded];
    CHECK_FRAME("sibling", [doc frame], hostWins ? [host bounds] : minimum);

    [window close];
    [window release];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    for (int inner = 1; inner >= 0; inner--)
        for (int mode = SetOnce; mode <= SetInSetFrameSize; mode++)
            runCase(mode, inner);
    if (failures == 0)
        printf("PASS appkit-layout-superview-layout-after-solve\n");
    [pool release];
    return failures != 0;
}
