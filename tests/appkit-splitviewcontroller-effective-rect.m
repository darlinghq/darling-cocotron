// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// NSSplitViewController answers splitView:effectiveRect:forDrawnRect:ofDividerAtIndex: (declared in the macOS SDK) with the
// proposed rectangle, also to a subclass that calls super, as an application does. Before, the call reached the controller's
// catch-all stub forwarding, which logged "Stub called" and returned no rectangle.
// Build: clang -fobjc-arc -framework AppKit appkit-splitviewcontroller-effective-rect.m
// Not covered: whether the macOS controller adjusts the rectangle (GUESS in the implementation).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface TestSplitViewController : NSSplitViewController
@end

@implementation TestSplitViewController
- (NSRect) splitView: (NSSplitView *) splitView
       effectiveRect: (NSRect) proposedEffectiveRect
        forDrawnRect: (NSRect) drawnRect
    ofDividerAtIndex: (NSInteger) index {
    return [super splitView: splitView effectiveRect: proposedEffectiveRect forDrawnRect: drawnRect ofDividerAtIndex: index];
}
@end

int main(void) {
    @autoreleasepool {
        CHECK([NSSplitViewController instancesRespondToSelector:
                @selector(splitView:effectiveRect:forDrawnRect:ofDividerAtIndex:)]);

        TestSplitViewController *controller = [[TestSplitViewController alloc] init];
        NSSplitView *split = [controller splitView];
        NSRect proposed = NSMakeRect(118, 0, 5, 300);
        NSRect drawn = NSMakeRect(120, 0, 1, 300);
        NSRect effective = [controller splitView: split effectiveRect: proposed forDrawnRect: drawn ofDividerAtIndex: 0];
        CHECK(NSEqualRects(effective, proposed));
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
