// Copyright (C) 2026 Lubos Dolezel
//
// A new view needs its constraints updated and needs layout from the start, so the first layout pass over it
// calls -updateConstraints once and -layout once, with no invalidation by the caller; later passes call
// neither. Apps add their constraints in -updateConstraints and rely on that first call: a view that is
// only updated after an invalidation never gets them, and a container that is sized by those constraints stays
// at its minimum size.
// QUIRK, not documented. Measured on macOS 26.1 (this whole test also passes on macOS 26.7.3 and Mac OS X
// 10.14.4, the decoded view included): a view made with -initWithFrame: reports needsUpdateConstraints
// and needsLayout YES right after creation, in a parent that is not in a window and in a window; the first
// [window layoutIfNeeded] calls each override once on parent and child and clears both flags; a second one,
// -layoutSubtreeIfNeeded and -updateConstraintsIfNeeded call nothing. This holds with the child's autoresizing
// mask translated or not and with or without a constraint on it, and whichever of the window and the subview is
// attached first.
// Build: clang -framework AppKit appkit-view-first-layout-pass.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface CountingView : NSView {
@public
    int updates;
    int layouts;
}
@end

@implementation CountingView
- (void) updateConstraints { updates++; [super updateConstraints]; }
- (void) layout { layouts++; [super layout]; }
@end

static void expectState(CountingView *view, BOOL pending, int updates, int layouts, int line) {
    if ([view needsUpdateConstraints] != pending || [view needsLayout] != pending || view->updates != updates ||
        view->layouts != layouts) {
        fprintf(stderr, "FAIL line %d: nuc=%d nl=%d updates=%d layouts=%d, expected pending=%d updates=%d layouts=%d\n",
                line, (int) [view needsUpdateConstraints], (int) [view needsLayout], view->updates, view->layouts,
                (int) pending, updates, layouts);
        failures++;
    }
}

static void runCase(BOOL tamic, BOOL withConstraint, BOOL attachFirst) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                              styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
    [w setReleasedWhenClosed: NO];
    CountingView *parent = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
    CountingView *child = [[CountingView alloc] initWithFrame: NSMakeRect(10, 10, 20, 20)];
    expectState(parent, YES, 0, 0, __LINE__);
    expectState(child, YES, 0, 0, __LINE__);

    [child setTranslatesAutoresizingMaskIntoConstraints: tamic];
    if (attachFirst)
        [w setContentView: parent];
    [parent addSubview: child];
    if (withConstraint)
        [NSLayoutConstraint activateConstraints: @[
            [[child widthAnchor] constraintEqualToConstant: 40], [[child heightAnchor] constraintEqualToConstant: 20]]];
    expectState(parent, YES, 0, 0, __LINE__);
    expectState(child, YES, 0, 0, __LINE__);
    if (!attachFirst)
        [w setContentView: parent];
    expectState(parent, YES, 0, 0, __LINE__);
    expectState(child, YES, 0, 0, __LINE__);

    [w layoutIfNeeded];
    expectState(parent, NO, 1, 1, __LINE__);
    expectState(child, NO, 1, 1, __LINE__);

    [w layoutIfNeeded];
    expectState(parent, NO, 1, 1, __LINE__);
    expectState(child, NO, 1, 1, __LINE__);
    [parent layoutSubtreeIfNeeded];
    expectState(parent, NO, 1, 1, __LINE__);
    expectState(child, NO, 1, 1, __LINE__);
    [w updateConstraintsIfNeeded];
    expectState(parent, NO, 1, 1, __LINE__);
    expectState(child, NO, 1, 1, __LINE__);

    [w close];
}

// A view that adds its size constraints in -updateConstraints, as apps do.
@interface SelfSizingView : NSView {
    BOOL added;
}
@end

@implementation SelfSizingView
- (void) updateConstraints {
    if (!added) {
        added = YES;
        [NSLayoutConstraint activateConstraints: @[
            [[self widthAnchor] constraintEqualToConstant: 150], [[self heightAnchor] constraintEqualToConstant: 60]]];
    }
    [super updateConstraints];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int tamic = 1; tamic >= 0; tamic--)
            for (int constraint = 0; constraint < 2; constraint++)
                for (int attachFirst = 0; attachFirst < 2; attachFirst++)
                    runCase(tamic, constraint, attachFirst);

        // A view decoded from an archive starts in the same state (macOS 26.7.3 and 10.14.4).
        CountingView *original = [[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        NSData *archive = [NSKeyedArchiver archivedDataWithRootObject: original];
        CountingView *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: archive];
        CHECK(decoded != nil);
        expectState(decoded, YES, 0, 0, __LINE__);
        NSWindow *dw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
        [dw setReleasedWhenClosed: NO];
        [dw setContentView: decoded];
        [dw layoutIfNeeded];
        expectState(decoded, NO, 1, 1, __LINE__);
        [dw close];

        // A view that adds its constraints in -updateConstraints gets them from the first pass alone. This is not
        // a measurement; it is what the first call is for.
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        [w setReleasedWhenClosed: NO];
        NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
        SelfSizingView *sized = [[SelfSizingView alloc] initWithFrame: NSMakeRect(5, 5, 10, 10)];
        [sized setTranslatesAutoresizingMaskIntoConstraints: NO];
        [host addSubview: sized];
        [w setContentView: host];
        [w layoutIfNeeded];
        CHECK(NSEqualSizes([sized frame].size, NSMakeSize(150, 60)));
        [w close];
    }
    if (failures == 0)
        printf("PASS appkit-view-first-layout-pass\n");
    return failures != 0;
}
