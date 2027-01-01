/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// -needsUpdateConstraints is still YES inside a view's -updateConstraints, until the view calls super. Subviews are
// updated before their superview, each view once in a pass.
// A view that does not call super, or that asks for another update after super, must not start an endless pass. macOS
// raises NSInternalInconsistencyException for both; Darling ends the pass.
// Views without a window. Expected values observed on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int passed, failed;
static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    ok ? passed++ : failed++;
}

typedef enum { Plain, NoSuper, AskBefore, AskAfter, AddBefore, AddAfter, AskSubview, LayoutInside, LayoutOuterInside } Kind;

@interface Probe : NSView {
@public
    Kind kind;
    int calls, passes;
    BOOL atStart, afterSuper, outerAtStart, innerAtStart;
}
@end
@implementation Probe
- (void)updateConstraintsForSubtreeIfNeeded {
    passes++;
    [super updateConstraintsForSubtreeIfNeeded];
}
- (void)updateConstraints {
    if (++calls > 100) {
        printf("FAIL: more than 100 calls\n");
        exit(1);
    }
    NSView *outer = [self superview], *inner = [[self subviews] count] ? [[self subviews] objectAtIndex:0] : nil;
    if (calls == 1) {
        atStart = [self needsUpdateConstraints];
        outerAtStart = [outer needsUpdateConstraints];
        innerAtStart = [inner needsUpdateConstraints];
    }
    if (kind == NoSuper)
        return;
    if (kind == AskBefore)
        [self setNeedsUpdateConstraints:YES];
    if (kind == AddBefore)
        [self addConstraint:[[self widthAnchor] constraintEqualToConstant:20]];
    if (kind == LayoutInside)
        [self layoutSubtreeIfNeeded];
    if (kind == LayoutOuterInside)
        [outer layoutSubtreeIfNeeded];
    [super updateConstraints];
    if (calls == 1)
        afterSuper = [self needsUpdateConstraints];
    if (kind == AskAfter)
        [self setNeedsUpdateConstraints:YES];
    if (kind == AddAfter)
        [self addConstraint:[[self widthAnchor] constraintEqualToConstant:20]];
    if (kind == AskSubview && calls == 1)
        [inner setNeedsUpdateConstraints:YES];
}
@end

static Probe *outer, *inner;

// Runs a pass over a view of kind `o` with a subview of kind `i`. Returns whether it ended without an exception.
static BOOL pass(Kind o, Kind i, BOOL layout) {
    outer = [[Probe alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    inner = [[Probe alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
    outer->kind = o;
    inner->kind = i;
    [outer setTranslatesAutoresizingMaskIntoConstraints:NO];
    [inner setTranslatesAutoresizingMaskIntoConstraints:NO];
    [outer addSubview:inner];
    [outer setNeedsUpdateConstraints:YES];
    [inner setNeedsUpdateConstraints:YES];
    @try {
        layout ? [outer layoutSubtreeIfNeeded] : [outer updateConstraintsForSubtreeIfNeeded];
    } @catch (NSException *exception) {
        expect([[exception name] isEqualToString:NSInternalInconsistencyException], "the exception is the one of macOS");
        return NO;
    }
    return YES;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        BOOL darling = access("/Volumes/SystemRoot", F_OK) == 0;
        for (int layout = 0; layout < 2; layout++) {
            printf("-- %s\n", layout ? "layoutSubtreeIfNeeded" : "updateConstraintsForSubtreeIfNeeded");
            expect(pass(Plain, Plain, layout), "a pass ends");
            expect(inner->atStart && outer->atStart, "the flag is set when -updateConstraints begins");
            expect(!inner->afterSuper && !outer->afterSuper, "super clears the flag");
            expect(inner->outerAtStart, "the superview's flag is still set while its subview is updated");
            expect(!outer->innerAtStart, "the subview's flag is clear when its superview is updated");
            expect(inner->calls == 1 && outer->calls == 1, "each view is updated once");
            expect(![inner needsUpdateConstraints] && ![outer needsUpdateConstraints], "no flag is left");

            expect(pass(Plain, AskBefore, layout) && inner->calls == 1 && ![inner needsUpdateConstraints],
                   "a request before super is answered by the same update");
            expect(pass(Plain, AddBefore, layout) && inner->calls == 1 && ![inner needsUpdateConstraints],
                   "a constraint added before super needs no other update");
            // macOS goes back to the subview in -updateConstraintsForSubtreeIfNeeded too, Darling only in a layout.
            if (layout)
                expect(pass(AskSubview, Plain, layout) && inner->calls == 2 && ![inner needsUpdateConstraints],
                       "a subview that its superview asks for is updated again");

            // macOS enters -updateConstraints of the first case again without limit, and updates the subview of the second twice.
            if (darling) {
                BOOL ended = pass(LayoutInside, Plain, layout);
                printf("layout inside: %d calls, %d passes\n", outer->calls, outer->passes);
                expect(ended && outer->calls == 1 && outer->passes <= 3, "a layout inside -updateConstraints is not repeated");
                ended = pass(Plain, LayoutOuterInside, layout);
                printf("layout of the superview inside: %d and %d calls, %d passes\n", inner->calls, outer->calls, outer->passes);
                expect(ended && inner->calls == 1 && outer->passes <= 3,
                       "a layout of the superview inside -updateConstraints is not repeated");
            }

            pass(Plain, NoSuper, layout);
            expect(inner->calls == 1, "a view that does not call super is asked once");
            pass(Plain, AskAfter, layout);
            printf("asked after super: %d calls\n", inner->calls);
            expect(inner->calls <= 10, "a view that always asks again after super does not keep the pass going");
            pass(Plain, AddAfter, layout);
            printf("constraint added after super: %d calls\n", inner->calls);
            expect(inner->calls <= 10, "a view that adds a constraint after super does not keep the pass going");
        }
        printf("%s: %d checks, %d failed\n", failed ? "FAIL" : "PASS", passed + failed, failed);
    }
    return failed != 0;
}
