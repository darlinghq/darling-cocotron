/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A layout pass of a frame-based split view calls -adjustSubviews only when the arrangement changed since the split
// view last arranged its panes: a pane frame changed by the application, or the split view resized. Panes that are
// already arranged are left alone, so a subclass whose -adjustSubviews rearranges the panes (Xcode's DVTSplitView)
// is not called again by every pass. Observed on macOS 26.1 with a black-box probe: 5 passes over fitting panes
// call -adjustSubviews 0 times; 5 passes after the application set a pane to a width that does not fit call it once
// each and refit the panes; after both hidden panes came back from -setPosition:ofDividerAtIndex: further passes call
// it 0 times and leave the frames alone. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) do { if (!(cond)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface CountingSplitView : NSSplitView {
@public
    int adjustCount;
}
@end

@implementation CountingSplitView
- (void) adjustSubviews {
    adjustCount++;
    [super adjustSubviews];
}
@end

// Arranges the panes itself on a resize: the first pane gets a fixed width.
@interface FixedWidthDelegate : NSObject
@end

@implementation FixedWidthDelegate
- (void) splitView: (NSSplitView *) split resizeSubviewsWithOldSize: (NSSize) oldSize {
    NSView *a = [[split subviews] objectAtIndex: 0], *b = [[split subviews] objectAtIndex: 1];
    CGFloat width = NSWidth([split bounds]);

    [a setFrame: NSMakeRect(0, 0, 50, 100)];
    [b setFrame: NSMakeRect(50 + [split dividerThickness], 0, width - 50 - [split dividerThickness], 100)];
}
@end

// The shape of Xcode's DVTSplitView: after the default arrangement it collapses the last pane.
@interface CollapsingSplitView : NSSplitView {
@public
    int adjustCount;
}
@end

@implementation CollapsingSplitView
- (void) adjustSubviews {
    adjustCount++;
    [super adjustSubviews];
    [[[self subviews] lastObject] setHidden: YES];
}
@end

static void layoutRound(NSSplitView *split) {
    [split setNeedsLayout: YES];
    [split layoutSubtreeIfNeeded];
}

// The panes and the divider between them fill the split view.
static BOOL fills(NSSplitView *split, NSView *a, NSView *b) {
    return NSMinX([a frame]) == 0 && NSMaxX([a frame]) + [split dividerThickness] == NSMinX([b frame]) &&
           NSMaxX([b frame]) == NSWidth([split bounds]);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        CountingSplitView *split = [[[CountingSplitView alloc] initWithFrame: NSMakeRect(0, 0, 370, 100)] autorelease];
        [split setVertical: YES];
        NSView *a = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 180, 100)] autorelease];
        NSView *b = [[[NSView alloc] initWithFrame: NSMakeRect(189, 0, 181, 100)] autorelease];
        [split addSubview: a];
        [split addSubview: b];
        [split layoutSubtreeIfNeeded];
        CHECK(split->adjustCount >= 1, "the first pass arranges the panes (%d calls)", split->adjustCount);
        CHECK(fills(split, a, b), "the first pass fits the panes");

        // X35 (a): panes that fit, nothing changed.
        NSRect frameA = [a frame], frameB = [b frame];
        split->adjustCount = 0;
        for (int round = 0; round < 5; round++) {
            layoutRound(split);
            CHECK(split->adjustCount == 0, "(a) round %d: %d adjustSubviews calls, expected 0", round, split->adjustCount);
            CHECK(NSEqualRects([a frame], frameA) && NSEqualRects([b frame], frameB), "(a) round %d: frames changed", round);
        }

        // X35 (b): the application sets a pane to a width that does not fit.
        for (int round = 0; round < 5; round++) {
            NSRect f = [a frame];
            f.size.width = 100;
            [a setFrame: f];
            split->adjustCount = 0;
            layoutRound(split);
            CHECK(split->adjustCount == 1, "(b) round %d: %d adjustSubviews calls, expected 1", round, split->adjustCount);
            CHECK(fills(split, a, b), "(b) round %d: panes do not fill the split view", round);
        }

        // A divider that changes thickness leaves the panes short of the split view: they are fitted again.
        [split setDividerStyle: NSSplitViewDividerStyleThin];
        split->adjustCount = 0;
        layoutRound(split);
        CHECK(split->adjustCount == 1, "divider style: %d adjustSubviews calls, expected 1", split->adjustCount);
        CHECK(fills(split, a, b), "divider style: panes do not fill the split view");
        [split setDividerStyle: NSSplitViewDividerStyleThick];
        [split adjustSubviews];

        // setPosition: arranges the panes itself; the next pass leaves them alone.
        [split setPosition: 100 ofDividerAtIndex: 0];
        frameA = [a frame];
        split->adjustCount = 0;
        layoutRound(split);
        CHECK(split->adjustCount == 0, "setPosition: then layout: %d adjustSubviews calls, expected 0", split->adjustCount);
        CHECK(NSEqualRects([a frame], frameA), "setPosition: then layout: the pane moved");

        // A resized split view is arranged again.
        split->adjustCount = 0;
        [split setFrameSize: NSMakeSize(400, 100)];
        layoutRound(split);
        CHECK(fills(split, a, b), "a resized split view fits the panes");
        int afterResize = split->adjustCount;
        layoutRound(split);
        CHECK(split->adjustCount == afterResize, "no call once the resized split view is arranged");

        // A delegate that resizes the panes itself: its widths stay through the next layout pass.
        FixedWidthDelegate *delegate = [[FixedWidthDelegate new] autorelease];
        [split setDelegate: delegate];
        [split setFrameSize: NSMakeSize(500, 100)];
        split->adjustCount = 0;
        layoutRound(split);
        CHECK(split->adjustCount == 0, "delegate resize: %d adjustSubviews calls, expected 0", split->adjustCount);
        CHECK(NSWidth([a frame]) == 50, "delegate resize: pane width %g, expected 50", NSWidth([a frame]));
        [split setDelegate: nil];
        [split adjustSubviews];

        // An adjustSubviews that rearranges the panes after super (DVTSplitView): called once, then left alone.
        CollapsingSplitView *collapsing = [[[CollapsingSplitView alloc] initWithFrame: NSMakeRect(0, 0, 370, 100)] autorelease];
        [collapsing setVertical: YES];
        [collapsing addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 180, 100)] autorelease]];
        [collapsing addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(189, 0, 181, 100)] autorelease]];
        collapsing->adjustCount = 0; // setVertical: above already called adjustSubviews
        layoutRound(collapsing);
        CHECK(collapsing->adjustCount == 1, "collapsing subclass, first pass: %d calls, expected 1", collapsing->adjustCount);
        for (int round = 0; round < 3; round++) {
            layoutRound(collapsing);
            CHECK(collapsing->adjustCount == 1, "collapsing subclass, round %d: %d calls, expected 1", round, collapsing->adjustCount);
        }

        // X35 (c), (d): both panes hidden, then -setPosition: brings both back. Darling fits them to the split view
        // there where macOS leaves them at zero width, so only the calls and the stability of the frames are checked.
        [a setHidden: YES];
        [b setHidden: YES];
        [split setPosition: 310 ofDividerAtIndex: 0];
        CHECK(![a isHidden] && ![b isHidden], "(c) both panes come back");
        frameA = [a frame];
        frameB = [b frame];
        split->adjustCount = 0;
        for (int round = 0; round < 3; round++) {
            layoutRound(split);
            CHECK(split->adjustCount == 0, "(d) round %d: %d adjustSubviews calls, expected 0", round, split->adjustCount);
            CHECK(NSEqualRects([a frame], frameA) && NSEqualRects([b frame], frameB), "(d) round %d: frames changed", round);
            CHECK(![a isHidden] && ![b isHidden], "(d) round %d: hidden flags changed", round);
        }
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
