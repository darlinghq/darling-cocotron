// Rotated NSView partial repaint (setNeedsDisplayInRect: avoids double bbox growth)
// and NSClipView copy-on-scroll fallback to full redisplay when clip or document is rotated.
// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

@interface DirtyTrackingView : NSView {
@public
    NSRect lastDirty;
    int drawCount;
}
@end
@implementation DirtyTrackingView
- (void) drawRect: (NSRect) dirtyRect {
    lastDirty = dirtyRect;
    drawCount++;
}
@end

@interface SpyClipView : NSClipView {
@public
    int scrollRectCalls;
}
@end
@implementation SpyClipView
- (void) scrollRect: (NSRect) rect by: (NSSize) delta {
    scrollRectCalls++;
    [super scrollRect: rect by: delta];
}
@end

@interface OpaqueDocView : NSView
@end
@implementation OpaqueDocView
- (BOOL) isOpaque { return YES; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Rotated setNeedsDisplayInRect: does not double-grow dirty rect through window bbox round-trip
        NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 300)
                                                     styleMask: NSWindowStyleMaskBorderless
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO] autorelease];
        [win setReleasedWhenClosed: NO];
        [win orderFront: nil];
        DirtyTrackingView *v = [[[DirtyTrackingView alloc] initWithFrame: NSMakeRect(80, 80, 100, 100)] autorelease];
        [[win contentView] addSubview: v];
        [v setFrameRotation: 30.0];
        [win display];
        v->drawCount = 0;

        NSRect patch = NSMakeRect(20, 20, 10, 10);
        [v setNeedsDisplayInRect: patch];
        [win displayIfNeeded];
        CHECK(v->drawCount >= 1, "rotated partial repaint drew");
        // With the fix: 10x10 converts once to window (~13.66 -> integral 14) and back (~19.12).
        // Without the fix: it round-trips twice (~19.12 -> ~26.12 -> integral 27 -> ~36.88).
        CHECK(NSWidth(v->lastDirty) >= 10.0 && NSHeight(v->lastDirty) >= 10.0 &&
              NSWidth(v->lastDirty) <= 22.0 && NSHeight(v->lastDirty) <= 22.0,
              "rotated partial repaint covers patch without double bbox growth");

        // 2. NSClipView copy-on-scroll falls back to redisplay when clip view or document view is rotated
        SpyClipView *clip = [[[SpyClipView alloc] initWithFrame: NSMakeRect(10, 10, 100, 100)] autorelease];
        OpaqueDocView *doc = [[[OpaqueDocView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
        [clip setDocumentView: doc];
        [clip setCopiesOnScroll: YES];
        [[win contentView] addSubview: clip];
        [win display];

        // Positive control: unrotated clip view + unrotated document view uses scrollRect:by:
        clip->scrollRectCalls = 0;
        [clip scrollToPoint: NSMakePoint(0, 10)];
        CHECK(clip->scrollRectCalls == 1, "unrotated clip view uses scrollRect:by: copy-on-scroll");
        [win display];

        // Rotated clip view must not call scrollRect:by:
        [clip setFrameRotation: 30.0];
        clip->scrollRectCalls = 0;
        [clip scrollToPoint: NSMakePoint(0, 20)];
        CHECK(clip->scrollRectCalls == 0, "rotated clip view skips scrollRect:by: copy-on-scroll");
        CHECK([clip needsDisplay], "rotated clip view falls back to redisplay");

        // Unrotated clip view with rotated document view must not call scrollRect:by:
        [clip setFrameRotation: 0.0];
        [doc setFrameRotation: 30.0];
        [win display];
        clip->scrollRectCalls = 0;
        [clip scrollToPoint: NSMakePoint(0, 40)];
        CHECK(clip->scrollRectCalls == 0, "clip view with rotated document skips copy-on-scroll");
        CHECK([clip needsDisplay], "clip view with rotated document falls back to redisplay");

        [win close];
    }
    printf(failures ? "FAIL appkit-view-rotation-repaint-and-scroll\n"
                    : "PASS appkit-view-rotation-repaint-and-scroll\n");
    return failures != 0;
}
