// Copyright (C) 2026 Lubos Dolezel
//
// A layout pass leaves the document view of a clip view where it is, whatever the clip view's bounds
// origin: that origin is the scroll position, no layout input. GoPro Player's timeline scrubber pins its
// document view to the scroll view's edges with constraints and scrolls its clip view while a video
// plays; the pass that follows every scroll moved the document by the scroll offset, so the timeline
// jumped back and the play position could not move.
// Not measured on macOS: the document view of a scroll view pinned to the clip view's edges scrolls
// there, which this expects (frame unchanged by layout, bounds origin kept).
// Build: clang -framework AppKit appkit-layout-clipview-document-keeps-frame.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
    NSView *doc = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 50)] autorelease];
    [doc setTranslatesAutoresizingMaskIntoConstraints: NO];
    [scroll setDocumentView: doc];
    NSClipView *clip = [scroll contentView];
    [NSLayoutConstraint activateConstraints: @[
        [[doc topAnchor] constraintEqualToAnchor: [clip topAnchor]],
        [[doc leadingAnchor] constraintEqualToAnchor: [clip leadingAnchor]],
        [[doc heightAnchor] constraintEqualToAnchor: [clip heightAnchor]],
        [[doc widthAnchor] constraintEqualToConstant: 400]]];
    [scroll layoutSubtreeIfNeeded];
    CHECK(NSEqualRects([doc frame], NSMakeRect(0, 0, 400, 50)));

    [clip scrollToPoint: NSMakePoint(120, 0)];
    CHECK([clip bounds].origin.x == 120);
    [scroll setNeedsLayout: YES];
    [clip setNeedsLayout: YES];
    [doc setNeedsLayout: YES];
    [scroll layoutSubtreeIfNeeded];
    CHECK([clip bounds].origin.x == 120);
    CHECK(NSEqualRects([doc frame], NSMakeRect(0, 0, 400, 50)));

    if (failures == 0)
        printf("PASS appkit-layout-clipview-document-keeps-frame\n");
    [pool release];
    return failures != 0;
}
