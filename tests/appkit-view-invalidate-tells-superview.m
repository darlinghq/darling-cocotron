/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// QUIRK: -invalidateIntrinsicContentSize sends _intrinsicContentSizeInvalidatedForChildView: to the direct superview,
// once and before it returns. The method is not documented; SwiftUI's host of an NSView relies on it.
// Views without a window. Expected values observed on macOS 26.7.3 with this test.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int passed, failed;
static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    ok ? passed++ : failed++;
}

@interface Parent : NSView {
@public
    int told, invalidated;
    NSView *child;
}
@end
@implementation Parent
- (void)_intrinsicContentSizeInvalidatedForChildView:(NSView *)view {
    told++;
    child = view;
}
- (void)invalidateIntrinsicContentSize {
    invalidated++;
    [super invalidateIntrinsicContentSize];
}
@end

static Parent *outer, *inner;
static NSView *leaf;
static void reset(void) {
    outer->told = inner->told = outer->invalidated = inner->invalidated = 0;
    outer->child = inner->child = nil;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        expect([NSView instancesRespondToSelector:@selector(_intrinsicContentSizeInvalidatedForChildView:)],
               "every view answers the message");
        outer = [[Parent alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        inner = [[Parent alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
        leaf = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        [outer addSubview:inner];
        [inner addSubview:leaf];

        reset();
        [leaf invalidateIntrinsicContentSize];
        expect(inner->told == 1 && inner->child == leaf, "the superview is told once, at once, with the view");
        expect(outer->told == 0, "the superview of the superview is not told");
        expect(inner->invalidated == 0 && outer->invalidated == 0, "no view above is invalidated itself");

        [leaf setTranslatesAutoresizingMaskIntoConstraints:NO];
        reset();
        [leaf invalidateIntrinsicContentSize];
        expect(inner->told == 1, "a view that is laid out with constraints tells its superview as well");

        [leaf removeFromSuperview];
        reset();
        [leaf invalidateIntrinsicContentSize];
        expect(inner->told == 0, "a view that was removed tells nobody");
    }
    printf("%d passed, %d failed\n", passed, failed);
    return failed != 0;
}
