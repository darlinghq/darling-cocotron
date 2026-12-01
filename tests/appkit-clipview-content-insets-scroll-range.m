// Copyright (C) 2026 Lubos Dolezel
//
// The content insets of a clip view extend the scrollable range: the clip view scrolls until the
// document's edge is the inset away from its own, so with a leading inset the lowest bounds origin lies
// below the document's origin, and with a trailing one the highest lies past the document's end. GoPro
// Player's timeline scrubber (clip view of 1440 points, insets of 680 on both sides, the play head at
// the center) scrolls to bounds origin -680 at time zero; with the origin held at the document's own the
// scrubber could not show its start.
// Not measured on macOS: the expected values follow from the documented meaning of -contentInsets and
// from that application working there.
// Build: clang -framework AppKit appkit-clipview-content-insets-scroll-range.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSClipView *clip = [[[NSClipView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSView *doc = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    [clip setDocumentView: doc];
    [clip setAutomaticallyAdjustsContentInsets: NO];
    [clip setContentInsets: NSEdgeInsetsMake(0, 40, 0, 60)];

    // Horizontal: from -40 (the leading inset) to 300 + 60 - 100 = 260.
    [clip scrollToPoint: NSMakePoint(-100, 0)];
    CHECK([clip bounds].origin.x == -40);
    [clip scrollToPoint: NSMakePoint(-25, 0)];
    CHECK([clip bounds].origin.x == -25);
    [clip scrollToPoint: NSMakePoint(1000, 0)];
    CHECK([clip bounds].origin.x == 260);
    CHECK([clip constrainScrollPoint: NSMakePoint(-100, 0)].x == -40);
    CHECK([clip constrainScrollPoint: NSMakePoint(1000, 0)].x == 260);

    // Vertical, not flipped: the bottom inset is the leading one. From -10 to 300 + 20 - 100 = 220.
    [clip setContentInsets: NSEdgeInsetsMake(20, 0, 10, 0)];
    CHECK([clip constrainScrollPoint: NSMakePoint(0, -100)].y == -10);
    CHECK([clip constrainScrollPoint: NSMakePoint(0, 1000)].y == 220);

    // Without insets the range is the document's, as before.
    [clip setContentInsets: NSEdgeInsetsMake(0, 0, 0, 0)];
    CHECK([clip constrainScrollPoint: NSMakePoint(-50, 500)].x == 0);
    CHECK([clip constrainScrollPoint: NSMakePoint(-50, 500)].y == 200);

    if (failures == 0)
        printf("PASS appkit-clipview-content-insets-scroll-range\n");
    [pool release];
    return failures != 0;
}
