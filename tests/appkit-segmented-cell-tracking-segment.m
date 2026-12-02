// Copyright (C) 2026 fr4nck
//
// -[NSSegmentedCell _trackingSegment], a method that is not in the public headers. Observed on macOS 26.7.3 and Mac OS X 10.14.4
// (type q16@0:8): it answers -1 while no tracking is going on, the segment under the pointer once tracking starts (the segment of the
// press), follows the pointer when it moves to another segment, answers -1 while the pointer is outside every segment, and -1 again
// once the mouse tracking has ended. The test draws a control of three 100-point segments in a window and drives the cell's
// tracking methods, also on a subclass.
// Build: clang -fobjc-arc -framework AppKit appkit-segmented-cell-tracking-segment.m
// Not covered: the display of the pressed segment. On master the call raises an unrecognized selector.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <string.h>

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
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 24)
                                                   styleMask:NSWindowStyleMaskBorderless
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)];
    [control setCell:[[cellClass alloc] init]];
    NSSegmentedCell *cell = [control cell];

    [cell setSegmentCount:3];
    for (int i = 0; i < 3; i++) {
        [cell setWidth:100 forSegment:i];
        [cell setLabel:[NSString stringWithFormat:@"s%d", i] forSegment:i];
    }
    [[window contentView] addSubview:control];
    [window display];

    Method method = class_getInstanceMethod(cellClass, sel_registerName("_trackingSegment"));
    CHECK(method != NULL);
#if __LP64__
    CHECK(strcmp(method_getTypeEncoding(method), "q16@0:8") == 0);
#endif
    CHECK(trackingSegment(cell) == -1);

    [cell startTrackingAt:NSMakePoint(50, 12) inView:control];
    CHECK(trackingSegment(cell) == 0);
    [cell continueTracking:NSMakePoint(50, 12) at:NSMakePoint(250, 12) inView:control];
    CHECK(trackingSegment(cell) == 2);
    [cell continueTracking:NSMakePoint(250, 12) at:NSMakePoint(350, 12) inView:control];
    CHECK(trackingSegment(cell) == -1);   // outside every segment
    [cell continueTracking:NSMakePoint(350, 12) at:NSMakePoint(150, 12) inView:control];
    CHECK(trackingSegment(cell) == 1);
    [cell stopTracking:NSMakePoint(150, 12) at:NSMakePoint(150, 12) inView:control mouseIsUp:YES];

    // a complete tracking through the cell's mouse tracking ends with -1
    NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(250, 12)
                                  modifierFlags:0 timestamp:0 windowNumber:[window windowNumber]
                                        context:nil eventNumber:0 clickCount:1 pressure:1];
    NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:NSMakePoint(250, 12)
                                modifierFlags:0 timestamp:0 windowNumber:[window windowNumber]
                                      context:nil eventNumber:0 clickCount:1 pressure:1];
    [NSApp postEvent:up atStart:NO];
    [cell trackMouse:down inRect:NSMakeRect(0, 0, 300, 24) ofView:control untilMouseUp:YES];
    CHECK(trackingSegment(cell) == -1);
    [window orderOut:nil];   // not -close: under ARC the window would be released a second time (releasedWhenClosed)
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        checkCell([NSSegmentedCell class]);
        checkCell([MySegmentedCell class]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
