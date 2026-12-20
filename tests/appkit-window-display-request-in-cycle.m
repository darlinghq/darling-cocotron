// Copyright (C) 2026 Lubos Dolezel
//
// A display request made while the window is in a chained display cycle is not lost. The window runs one chained cycle
// after the cycle an outside request started, and a request another view makes in that chained cycle used to be dropped
// (the flag stayed set, no performer was queued, and the cycle cleared the flag): the view was drawn with its new state
// only at the next outside request (an input event). Six sibling views form a chain: the trigger view draws and requests
// the next one with a new value, which does the same when it draws that value, down to the last view, which must draw the
// new value although the chain is longer than the cycle and its one chained cycle.
// A second check: two views that request each other's display from every -drawRect: keep drawing, paced at about one
// display cycle per frame rather than in a busy loop. A third: requests made in many limited cycles before the retry fires
// leave one retry pending, not one per cycle.
// Provenance: public NSView/NSWindow display documentation; no Apple binary or private source was read.
// Build: clang -framework AppKit appkit-window-display-request-in-cycle.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); failures++; } } while (0)

static BOOL gTrigger;
static int gLast = -1, gLastDraws, gLoopDraws;

// Each view that draws its requested state (value 1) hands the next one a new state and requests its display; that view was
// drawn earlier in the pass (the last view added is drawn first), so the request waits for the next cycle.
@interface ChainView : NSView {
@public
    int value;
    ChainView *next;
    BOOL isTrigger;
}
@end
@implementation ChainView
- (void) drawRect: (NSRect) rect {
    if (next == nil) {
        gLast = value;
        gLastDraws++;
    } else if (isTrigger ? gTrigger : value == 1) {
        gTrigger = NO;
        value = 2;
        next->value = 1;
        [next setNeedsDisplay: YES];
    }
}
@end

// Two views that mark each other for display from -drawRect: keep the window's display request alive forever.
@interface LoopView : NSView {
@public
    LoopView *other;
}
@end
@implementation LoopView
- (void) drawRect: (NSRect) rect {
    gLoopDraws++;
    [other setNeedsDisplay: YES];
}
@end

@interface NSWindow (CycleProbe)
- (void) _layoutAndDisplayIfNeeded;
@end

static int gRetries;

@interface CountWindow : NSWindow
@end
@implementation CountWindow
- (void) _deferredDisplayRequest {
    gRetries++;
    [super _deferredDisplayRequest];
}
@end

static void spin(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

static NSWindow *makeWindow(void) {
    NSWindow *window = [[CountWindow alloc] initWithContentRect: NSMakeRect(-30000, -30000, 500, 100)
                                                   styleMask: NSBorderlessWindowMask backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    return window;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    [NSApp finishLaunching];

    NSWindow *window = makeWindow();
    ChainView *views[6];
    for (int i = 0; i < 6; i++) {
        views[i] = [[[ChainView alloc] initWithFrame: NSMakeRect(75 * i, 0, 70, 90)] autorelease];
        [[window contentView] addSubview: views[i]];
    }
    // views[0] is the last view of the chain, views[5] the trigger
    for (int i = 1; i < 6; i++)
        views[i]->next = views[i - 1];
    views[5]->isTrigger = YES;
    [window orderFront: nil];
    spin(0.5);
    CHECK(gLastDraws >= 1 && gLast == 0, "initial draw of the last view: draws %d value %d", gLastDraws, gLast);

    gTrigger = YES;
    [views[5] setNeedsDisplay: YES];
    spin(0.5); // no input events: only run-loop turns
    CHECK(gTrigger == NO, "the trigger view was not redrawn");
    CHECK(gLast == 1, "last view drawn with value %d, expected 1: a request made in a chained cycle was dropped", gLast);
    [window orderOut: nil];
    [window close];
    [window release];

    // The cap on chained cycles stays: views that request display from every draw keep drawing at about the frame
    // rate (one cycle per frame, both views drawn in it), neither stopped nor in a busy loop.
    window = makeWindow();
    LoopView *loopA = [[[LoopView alloc] initWithFrame: NSMakeRect(0, 0, 90, 90)] autorelease];
    LoopView *loopB = [[[LoopView alloc] initWithFrame: NSMakeRect(100, 0, 90, 90)] autorelease];
    loopA->other = loopB;
    loopB->other = loopA;
    [[window contentView] addSubview: loopA];
    [[window contentView] addSubview: loopB];
    [window orderFront: nil];
    spin(0.3);
    int turns = 0, total = 0;
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 0.5];
    while ([end timeIntervalSinceNow] > 0) {
        int before = gLoopDraws;
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        int n = gLoopDraws - before;
        turns++;
        total += n;
    }
    // 2 views * 60 frames/s * 0.5 s = 60 draws; 80 leaves a third for timing slack and fails at a 1/90 s delay (90)
    // or two cycles per frame (120).
    CHECK(total <= 80, "self-requesting views drew %d times in 0.5 s: not paced by frames", total);
    CHECK(total >= 20, "self-requesting views drew only %d times in %d turns: stopped or too slow", total, turns);
    [window orderOut: nil];
    [window close];
    [window release];

    // Many limited cycles before the retry can fire: each re-arms the retry, which cancels the pending one. Without the
    // cancel every cycle leaves its own retry and they all fire.
    window = makeWindow();
    loopA = [[[LoopView alloc] initWithFrame: NSMakeRect(0, 0, 90, 90)] autorelease];
    loopB = [[[LoopView alloc] initWithFrame: NSMakeRect(100, 0, 90, 90)] autorelease];
    loopA->other = loopB;
    loopB->other = loopA;
    [[window contentView] addSubview: loopA];
    [[window contentView] addSubview: loopB];
    [window orderFront: nil];
    spin(0.3);
    gRetries = 0;
    for (int i = 0; i < 20; i++) {
        [window setViewsNeedDisplay: YES]; // outside request: a full cycle, then a chained one, then a limited one
        [window _layoutAndDisplayIfNeeded];
        [window _layoutAndDisplayIfNeeded];
        [window _layoutAndDisplayIfNeeded];
    }
    spin(0.05);
    // one pending retry fires, then at most one per frame of the 0.05 s (3), well under the 20 an uncancelled arm leaves
    CHECK(gRetries >= 1 && gRetries <= 8, "%d deferred retries after 20 limited cycles", gRetries);
    [window orderOut: nil];
    [window close];
    [window release];

    [pool drain];
    if (failures == 0)
        printf("PASS appkit-window-display-request-in-cycle\n");
    printf("checks=%d\n", failures);
    return failures != 0;
}
