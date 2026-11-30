// Copyright (C) 2026 Lubos Dolezel
//
// -scrollPoint: sent to an NSClipView moves that clip view: its bounds origin becomes the point, kept
// inside the document, and the enclosing scroll view is told through -reflectScrolledClipView:. GoPro Player's
// timeline scrubber (a clip view subclass that scrolls itself from -mouseDragged:) relies on this; with
// -scrollPoint: ignored the timeline never moves and dragging it never seeks the video.
// Not yet measured on macOS: the expected values follow from that application working there, and from
// the clip view scrolling to the same point -scrollToPoint: gives.
// Build: clang -framework AppKit appkit-clipview-scroll-point.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface ReflectCountingScrollView : NSScrollView {
    int reflected;
}
- (int) reflected;
@end

@implementation ReflectCountingScrollView
- (void) reflectScrolledClipView: (NSClipView *) clipView {
    reflected++;
    [super reflectScrolledClipView: clipView];
}
- (int) reflected {
    return reflected;
}
@end

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    ReflectCountingScrollView *scroll =
        [[[ReflectCountingScrollView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSView *doc = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    [scroll setDocumentView: doc];
    NSClipView *clip = [scroll contentView];
    [clip scrollToPoint: NSMakePoint(0, 0)];
    int before = [scroll reflected];

    [clip scrollPoint: NSMakePoint(40, 50)];
    CHECK([clip bounds].origin.x == 40 && [clip bounds].origin.y == 50);
    CHECK([scroll reflected] == before + 1);

    // Past the end of the document the origin stays inside it, as with -scrollToPoint:.
    [clip scrollPoint: NSMakePoint(500, 700)];
    NSPoint expected = [clip constrainScrollPoint: NSMakePoint(500, 700)];
    CHECK(NSEqualPoints([clip bounds].origin, expected));
    CHECK(expected.x == 200 && expected.y == 200);

    // A point of a view inside the document still scrolls the clip view that holds it.
    NSView *inner = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 50, 50)] autorelease];
    [doc addSubview: inner];
    [clip scrollToPoint: NSMakePoint(0, 0)];
    [inner scrollPoint: NSMakePoint(0, 0)];
    CHECK([clip bounds].origin.x == 10 && [clip bounds].origin.y == 10);

    if (failures == 0)
        printf("PASS appkit-clipview-scroll-point\n");
    [pool release];
    return failures != 0;
}
