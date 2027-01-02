// Regression test for -[NSClipView setDocumentCursor:], -[NSClipView resetCursorRects],
// -[NSClipView dealloc], and -[NSScrollView documentCursor] / -setDocumentCursor: delegation.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSObject (TestCursorRectTracking)
- (BOOL) _isLegacy;
- (id) owner;
- (NSCursor *) cursor;
@end

static int failures;
static int cursorDeallocCount;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

@interface TrackedCursor : NSCursor
@end

@implementation TrackedCursor
- (void) dealloc {
    cursorDeallocCount++;
    [super dealloc];
}
@end

static NSUInteger countCursorRectsForCursor(NSView *view, NSCursor *target,
                                            NSRect *outRect)
{
    NSUInteger count = 0;
    for (NSTrackingArea *area in [view trackingAreas]) {
        if ([area _isLegacy] && [[area owner] respondsToSelector: @selector(cursor)] &&
            [[area owner] cursor] == target) {
            if (outRect != NULL)
                *outRect = [area rect];
            count++;
        }
    }
    return count;
}

static void flushRunLoop(void) {
    [[NSRunLoop currentRunLoop]
            runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSCursor *arrow = [NSCursor arrowCursor];
        NSCursor *ibeam = [NSCursor IBeamCursor];
        NSCursor *crosshair = [NSCursor crosshairCursor];

        NSClipView *clip = [[[NSClipView alloc]
                initWithFrame: NSMakeRect(0, 0, 200, 120)] autorelease];
        CHECK([clip documentCursor] == nil, "initial documentCursor should be nil");

        // Setting documentCursor does not eagerly delete an unrelated rect with the same cursor.
        [clip addCursorRect: NSMakeRect(10, 10, 20, 20) cursor: arrow];
        [clip setDocumentCursor: arrow];
        CHECK([clip documentCursor] == arrow, "documentCursor getter mismatch");
        [clip setDocumentCursor: ibeam];
        CHECK(countCursorRectsForCursor(clip, arrow, NULL) == 1,
              "setDocumentCursor: must not eagerly remove unrelated rect for same cursor");
        [clip setDocumentCursor: arrow];
        [clip setDocumentCursor: nil];
        CHECK(countCursorRectsForCursor(clip, arrow, NULL) == 1,
              "clearing documentCursor must not remove unrelated rect for same cursor");

        // Window resetCursorRects registers documentCursor across current bounds.
        NSWindow *window = [[[NSWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 300, 200)
                          styleMask: NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: NO] autorelease];
        [window setReleasedWhenClosed: NO];
        [window setContentView: clip];
        [clip setFrameSize: NSMakeSize(260, 150)];
        [clip setDocumentCursor: crosshair];
        [window resetCursorRects];
        NSRect rect = NSZeroRect;
        CHECK(countCursorRectsForCursor(clip, crosshair, &rect) == 1,
              "resetCursorRects should register documentCursor");
        CHECK(NSEqualRects(rect, [clip bounds]),
              "resetCursorRects rect %s != resized bounds %s",
              [NSStringFromRect(rect) UTF8String],
              [NSStringFromRect([clip bounds]) UTF8String]);

        // Deferred invalidation via run loop updates cursor rects without manual resetCursorRects.
        [clip setDocumentCursor: ibeam];
        flushRunLoop();
        CHECK(countCursorRectsForCursor(clip, crosshair, NULL) == 0,
              "old crosshair cursor rect should be replaced after run-loop flush");
        CHECK(countCursorRectsForCursor(clip, ibeam, &rect) == 1,
              "new ibeam cursor rect should be installed after run-loop flush");

        // Clearing documentCursor removes its cursor rect on flush.
        [clip setDocumentCursor: nil];
        flushRunLoop();
        CHECK([clip documentCursor] == nil, "documentCursor should be nil after clear");
        CHECK(countCursorRectsForCursor(clip, ibeam, NULL) == 0,
              "ibeam cursor rect should be removed after clear and flush");

        // Empty bounds do not register an empty cursor rect; appears after resize + reset.
        NSClipView *emptyClip = [[[NSClipView alloc] initWithFrame: NSZeroRect] autorelease];
        [emptyClip setDocumentCursor: ibeam];
        CHECK([emptyClip documentCursor] == ibeam,
              "empty clip should still store documentCursor");
        [emptyClip resetCursorRects];
        CHECK(countCursorRectsForCursor(emptyClip, ibeam, NULL) == 0,
              "empty clip should not register cursor rect");
        [emptyClip setFrameSize: NSMakeSize(80, 40)];
        [emptyClip discardCursorRects];
        [emptyClip resetCursorRects];
        CHECK(countCursorRectsForCursor(emptyClip, ibeam, &rect) == 1,
              "cursor rect should appear once resized and resetCursorRects runs");
        CHECK(NSEqualRects(rect, [emptyClip bounds]),
              "resized emptyClip cursor rect mismatch");

        // NSScrollView delegates documentCursor to its contentView and survives tile/reset.
        NSScrollView *scroll = [[[NSScrollView alloc]
                initWithFrame: NSMakeRect(0, 0, 240, 160)] autorelease];
        [window setContentView: scroll];
        [scroll setDocumentCursor: crosshair];
        CHECK([[scroll contentView] documentCursor] == crosshair,
              "NSScrollView setDocumentCursor: should update contentView");
        CHECK([scroll documentCursor] == crosshair,
              "NSScrollView documentCursor should return contentView cursor");
        [window resetCursorRects];
        [scroll tile];
        CHECK(countCursorRectsForCursor([scroll contentView], crosshair, NULL) == 1,
              "NSScrollView documentCursor should survive tile after resetCursorRects");

        // Setting directly on contentView survives tile and is reflected by NSScrollView.
        [[scroll contentView] setDocumentCursor: ibeam];
        CHECK([scroll documentCursor] == ibeam,
              "NSScrollView documentCursor should reflect direct contentView change");
        [window resetCursorRects];
        [scroll tile];
        CHECK(countCursorRectsForCursor([scroll contentView], ibeam, NULL) == 1,
              "direct contentView documentCursor should survive NSScrollView tile");

        // Non-singleton cursor is released in -[NSClipView dealloc].
        @autoreleasepool {
            NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
            TrackedCursor *custom = [[TrackedCursor alloc] initWithImage: img
                                                                 hotSpot: NSZeroPoint];
            NSClipView *tempClip = [[NSClipView alloc]
                    initWithFrame: NSMakeRect(0, 0, 50, 50)];
            [tempClip setDocumentCursor: custom];
            [custom release];
            CHECK(cursorDeallocCount == 0, "clip should retain custom documentCursor");
            [tempClip release];
        }
        CHECK(cursorDeallocCount == 1, "NSClipView dealloc should release documentCursor");
    }
    if (failures) {
        fprintf(stderr, "%d failure(s)\n", failures);
        return 1;
    }
    puts("PASS");
    return 0;
}
