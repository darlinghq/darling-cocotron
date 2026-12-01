// Copyright (C) 2026 fr4nck
//
// -[NSSegmentedCell _trackingSegment], a selector that is not in the public NSSegmentedCell documentation or headers. DEVONthink's
// segmented cell subclass sends it; the log reports that the class does not respond. GUESS: it answers the index of the segment the
// mouse tracking started on. The test checks that the call works on a cell of three segments after a tracking started, and on a subclass, and that the answer is a
// segment index. It does not check WHICH segment (the hit test needs a drawn control), anything on macOS, or the value before tracking.
// Build: clang -fobjc-arc -framework AppKit appkit-segmented-cell-tracking-segment.m
// Not covered: dragging to other segments. On master the call raises an unrecognized selector.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface MySegmentedCell : NSSegmentedCell
@end
@implementation MySegmentedCell
@end

static NSInteger trackingSegment(NSSegmentedCell *cell) {
    return ((NSInteger (*)(id, SEL))objc_msgSend)(cell, sel_registerName("_trackingSegment"));
}

static void checkCell(Class cellClass) {
    NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)];
    [control setCell:[[cellClass alloc] init]];
    NSSegmentedCell *cell = [control cell];

    [cell setSegmentCount:3];
    for (int i = 0; i < 3; i++) {
        [cell setWidth:100 forSegment:i];
        [cell setLabel:[NSString stringWithFormat:@"s%d", i] forSegment:i];
    }
    CHECK([cell respondsToSelector:sel_registerName("_trackingSegment")]);

    [cell startTrackingAt:NSMakePoint(150, 12) inView:control];
    CHECK(trackingSegment(cell) >= 0 && trackingSegment(cell) < 3);   // which segment needs a drawn control (hit testing uses its layout)
    [cell stopTracking:NSMakePoint(150, 12) at:NSMakePoint(150, 12) inView:control mouseIsUp:YES];

    [cell startTrackingAt:NSMakePoint(250, 12) inView:control];
    CHECK(trackingSegment(cell) >= 0 && trackingSegment(cell) < 3);
    [cell stopTracking:NSMakePoint(250, 12) at:NSMakePoint(250, 12) inView:control mouseIsUp:YES];
}

int main(void) {
    @autoreleasepool {
        checkCell([NSSegmentedCell class]);
        checkCell([MySegmentedCell class]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
