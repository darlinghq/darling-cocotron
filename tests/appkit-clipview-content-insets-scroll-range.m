// Copyright (C) 2026 Lubos Dolezel
//
// The content insets of a clip view extend the scrollable range: the clip view scrolls until the
// document's edge is the inset away from its own, so with a leading inset the lowest bounds origin lies
// below the document's origin, and with a trailing one the highest lies past the document's end. A
// timeline scrubber (clip view of 1440 points, insets of 680 on both sides, the play head at the center)
// scrolls to bounds origin -680 at time zero; with the origin held at the document's own the scrubber
// could not show its start.
// Measured on macOS 10.14.4 and 26.7.3: the lowest origin is the document's minus the leading inset, the
// highest is the document's end plus the trailing inset minus the clip view's size, the same for a
// flipped and an unflipped clip view (the top inset leads when flipped), and a document smaller than the
// clip view is held at the lowest origin on an axis where the highest is below it. -scrollPoint: and
// -constrainBoundsRect: give those origins there. (-scrollToPoint: does not constrain on macOS, so it is
// not used here.)
// Build: clang -framework AppKit appkit-clipview-content-insets-scroll-range.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL) isFlipped { return YES; }
@end

static NSClipView *makeClip(BOOL flipped, NSSize docSize) {
    NSClipView *clip = [[[NSClipView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSView *doc = [[[flipped ? [FlippedView class] : [NSView class] alloc] initWithFrame: NSMakeRect(0, 0, docSize.width, docSize.height)] autorelease];
    [clip setDocumentView: doc];
    [clip setAutomaticallyAdjustsContentInsets: NO];
    return clip;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSClipView *clip = makeClip(NO, NSMakeSize(300, 300));
    [clip setContentInsets: NSEdgeInsetsMake(0, 40, 0, 60)];

    // Horizontal: from -40 (the leading inset) to 300 + 60 - 100 = 260.
    [clip setBoundsOrigin: NSMakePoint(0, 0)];
    [clip scrollPoint: NSMakePoint(-100, 0)];
    CHECK([clip bounds].origin.x == -40);
    [clip scrollPoint: NSMakePoint(-25, 0)];
    CHECK([clip bounds].origin.x == -25);
    [clip scrollPoint: NSMakePoint(1000, 0)];
    CHECK([clip bounds].origin.x == 260);
    CHECK([clip constrainScrollPoint: NSMakePoint(-100, 0)].x == -40);
    CHECK([clip constrainScrollPoint: NSMakePoint(1000, 0)].x == 260);
    CHECK([clip constrainBoundsRect: NSMakeRect(-100, 0, 100, 100)].origin.x == -40);
    CHECK([clip constrainBoundsRect: NSMakeRect(1000, 0, 100, 100)].origin.x == 260);

    // Vertical, not flipped: the bottom inset is the leading one. From -10 to 300 + 20 - 100 = 220.
    [clip setContentInsets: NSEdgeInsetsMake(20, 0, 10, 0)];
    CHECK([clip constrainScrollPoint: NSMakePoint(0, -100)].y == -10);
    CHECK([clip constrainScrollPoint: NSMakePoint(0, 1000)].y == 220);

    // Vertical, flipped: the top inset is the leading one. From -20 to 300 + 10 - 100 = 210.
    NSClipView *flipped = makeClip(YES, NSMakeSize(300, 300));
    [flipped setContentInsets: NSEdgeInsetsMake(20, 0, 10, 0)];
    CHECK([flipped constrainScrollPoint: NSMakePoint(0, -100)].y == -20);
    CHECK([flipped constrainScrollPoint: NSMakePoint(0, 1000)].y == 210);

    // A document smaller than the clip view: held at the lowest origin where the highest is below it (the
    // vertical axis here: 40 + 10 - 100 < -10), and between the two where it is not (the horizontal axis:
    // lowest -40, highest 40 + 60 - 100 = 0).
    NSClipView *small = makeClip(NO, NSMakeSize(40, 40));
    [small setContentInsets: NSEdgeInsetsMake(20, 40, 10, 60)];
    CHECK([small constrainScrollPoint: NSMakePoint(500, 500)].y == -10);
    CHECK([small constrainScrollPoint: NSMakePoint(-500, -500)].y == -10);
    CHECK([small constrainScrollPoint: NSMakePoint(500, 0)].x == 0);
    CHECK([small constrainScrollPoint: NSMakePoint(-500, 0)].x == -40);

    // Without insets the range is the document's, as before.
    [clip setContentInsets: NSEdgeInsetsMake(0, 0, 0, 0)];
    CHECK([clip constrainScrollPoint: NSMakePoint(-50, 500)].x == 0);
    CHECK([clip constrainScrollPoint: NSMakePoint(-50, 500)].y == 200);

    if (failures == 0)
        printf("PASS appkit-clipview-content-insets-scroll-range\n");
    [pool release];
    return failures != 0;
}
