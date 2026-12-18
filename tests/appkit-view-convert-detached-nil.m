// Regression test for -[NSView convertPoint:/convertRect:{to,from}View:nil]
// when the receiver is detached from any window ([view window] == nil).
//
// Build: clang -framework AppKit appkit-view-convert-detached-nil.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int gFailures;

static BOOL nearVal(CGFloat a, CGFloat b) {
    return fabs(a - b) < 1e-4;
}

static BOOL nearRect(NSRect a, NSRect b) {
    return nearVal(a.origin.x, b.origin.x) &&
           nearVal(a.origin.y, b.origin.y) &&
           nearVal(a.size.width, b.size.width) &&
           nearVal(a.size.height, b.size.height);
}

static BOOL nearPoint(NSPoint a, NSPoint b) {
    return nearVal(a.x, b.x) && nearVal(a.y, b.y);
}

static BOOL nearSize(NSSize a, NSSize b) {
    return nearVal(a.width, b.width) && nearVal(a.height, b.height);
}

#define CHECK(cond, fmt, ...)                                                   \
    do {                                                                        \
        if (!(cond)) {                                                          \
            printf("FAIL line %d: " fmt "\n", __LINE__, ##__VA_ARGS__);        \
            gFailures++;                                                        \
        }                                                                       \
    } while (0)

@interface ConvertDetachedFlippedView : NSView
@end

@implementation ConvertDetachedFlippedView
- (BOOL) isFlipped {
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* Group 1: Detached unflipped views with nil target/source view. */
        NSView *u0 = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 0, 27)] autorelease];
        NSRect u0From = [u0 convertRect: NSMakeRect(0, 0, 0, 27) fromView: nil];
        CHECK(nearRect(u0From, NSMakeRect(0, 0, 0, 27)),
              "Group 1 u0 fromView:nil expected (0,0 0x27) got (%.1f,%.1f %.1fx%.1f)",
              u0From.origin.x, u0From.origin.y, u0From.size.width, u0From.size.height);

        NSView *u = [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 100, 27)] autorelease];
        NSRect uFrom = [u convertRect: NSMakeRect(10, 20, 30, 27) fromView: nil];
        NSRect uTo = [u convertRect: NSMakeRect(0, 0, 30, 27) toView: nil];
        NSPoint pTo = [u convertPoint: NSMakePoint(5, 7) toView: nil];
        NSPoint pFrom = [u convertPoint: pTo fromView: nil];
        CHECK(nearRect(uFrom, NSMakeRect(0, 0, 30, 27)),
              "Group 1 u fromView:nil expected (0,0 30x27) got (%.1f,%.1f %.1fx%.1f)",
              uFrom.origin.x, uFrom.origin.y, uFrom.size.width, uFrom.size.height);
        CHECK(nearRect(uTo, NSMakeRect(10, 20, 30, 27)),
              "Group 1 u toView:nil expected (10,20 30x27) got (%.1f,%.1f %.1fx%.1f)",
              uTo.origin.x, uTo.origin.y, uTo.size.width, uTo.size.height);
        CHECK(nearPoint(pTo, NSMakePoint(15, 27)),
              "Group 1 convertPoint toView:nil expected (15,27) got (%.1f,%.1f)",
              pTo.x, pTo.y);
        CHECK(nearPoint(pFrom, NSMakePoint(5, 7)),
              "Group 1 convertPoint round-trip expected (5,7) got (%.1f,%.1f)",
              pFrom.x, pFrom.y);

        /* Group 2: Detached flipped superview with unflipped child. */
        ConvertDetachedFlippedView *parent = [[[ConvertDetachedFlippedView alloc]
                initWithFrame: NSMakeRect(0, 0, 185, 0)] autorelease];
        NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(82, 2, 98, 21)] autorelease];
        [parent addSubview: child];

        NSRect rWin = [parent convertRect: NSMakeRect(3, 0, 79, 14) toView: nil];
        NSRect rChild = [child convertRect: rWin fromView: nil];
        NSRect rRoundTrip = [child convertRect: rChild toView: parent];
        CHECK(nearSize(rWin.size, NSMakeSize(79, 14)),
              "Group 2 rWin size expected 79x14 got %.1fx%.1f",
              rWin.size.width, rWin.size.height);
        CHECK(nearRect(rChild, NSMakeRect(-79, 9, 79, 14)),
              "Group 2 rChild expected (-79,9 79x14) got (%.1f,%.1f %.1fx%.1f)",
              rChild.origin.x, rChild.origin.y, rChild.size.width, rChild.size.height);
        CHECK(nearRect(rRoundTrip, NSMakeRect(3, 0, 79, 14)),
              "Group 2 round-trip expected (3,0 79x14) got (%.1f,%.1f %.1fx%.1f)",
              rRoundTrip.origin.x, rRoundTrip.origin.y, rRoundTrip.size.width, rRoundTrip.size.height);

        [parent setFrame: NSMakeRect(0, 0, 260, 143)];
        NSRect rWin2 = [parent convertRect: NSMakeRect(3, 0, 79, 14) toView: nil];
        NSRect rChild2 = [child convertRect: rWin2 fromView: nil];
        NSRect rRoundTrip2 = [child convertRect: rChild2 toView: parent];
        CHECK(nearRect(rRoundTrip2, NSMakeRect(3, 0, 79, 14)),
              "Group 2 resized round-trip expected (3,0 79x14) got (%.1f,%.1f %.1fx%.1f)",
              rRoundTrip2.origin.x, rRoundTrip2.origin.y, rRoundTrip2.size.width, rRoundTrip2.size.height);

        /* Group 3: Attached views in an NSWindow preserve window coordinates. */
        NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
        NSView *content = [win contentView];
        ConvertDetachedFlippedView *wFlipped = [[[ConvertDetachedFlippedView alloc]
                initWithFrame: NSMakeRect(10, 20, 200, 100)] autorelease];
        NSView *wChild = [[[NSView alloc] initWithFrame: NSMakeRect(30, 15, 50, 20)] autorelease];
        [content addSubview: wFlipped];
        [wFlipped addSubview: wChild];

        NSRect wChildRect = [wChild convertRect: NSMakeRect(4, 5, 25, 10) toView: nil];
        NSRect wChildBack = [wChild convertRect: wChildRect fromView: nil];
        NSPoint wChildPt = [wChild convertPoint: NSMakePoint(4, 5) toView: nil];
        NSPoint wChildPtBack = [wChild convertPoint: wChildPt fromView: nil];
        CHECK(nearRect(wChildRect, NSMakeRect(44, 90, 25, 10)),
              "Group 3 attached toView:nil expected (44,90 25x10) got (%.1f,%.1f %.1fx%.1f)",
              wChildRect.origin.x, wChildRect.origin.y, wChildRect.size.width, wChildRect.size.height);
        CHECK(nearRect(wChildBack, NSMakeRect(4, 5, 25, 10)),
              "Group 3 attached rect round-trip expected (4,5 25x10) got (%.1f,%.1f %.1fx%.1f)",
              wChildBack.origin.x, wChildBack.origin.y, wChildBack.size.width, wChildBack.size.height);
        CHECK(nearPoint(wChildPtBack, NSMakePoint(4, 5)),
              "Group 3 attached point round-trip expected (4,5) got (%.1f,%.1f)",
              wChildPtBack.x, wChildPtBack.y);
        [win release];

        /* Group 4: Detached hierarchy sibling conversions match direct and via-nil paths. */
        NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(15, 25, 400, 300)] autorelease];
        NSView *sibA = [[[NSView alloc] initWithFrame: NSMakeRect(20, 30, 100, 80)] autorelease];
        ConvertDetachedFlippedView *sibB = [[[ConvertDetachedFlippedView alloc]
                initWithFrame: NSMakeRect(150, 40, 120, 90)] autorelease];
        [root addSubview: sibA];
        [root addSubview: sibB];

        NSRect srcRect = NSMakeRect(12, 14, 36, 22);
        NSRect directRect = [sibA convertRect: srcRect toView: sibB];
        NSRect viaNilRect = [sibB convertRect: [sibA convertRect: srcRect toView: nil] fromView: nil];
        CHECK(nearRect(directRect, viaNilRect),
              "Group 4 rect direct (%.1f,%.1f %.1fx%.1f) != via nil (%.1f,%.1f %.1fx%.1f)",
              directRect.origin.x, directRect.origin.y, directRect.size.width, directRect.size.height,
              viaNilRect.origin.x, viaNilRect.origin.y, viaNilRect.size.width, viaNilRect.size.height);

        NSPoint srcPt = NSMakePoint(12, 14);
        NSPoint directPt = [sibA convertPoint: srcPt toView: sibB];
        NSPoint viaNilPt = [sibB convertPoint: [sibA convertPoint: srcPt toView: nil] fromView: nil];
        CHECK(nearPoint(directPt, viaNilPt),
              "Group 4 point direct (%.1f,%.1f) != via nil (%.1f,%.1f)",
              directPt.x, directPt.y, viaNilPt.x, viaNilPt.y);

        NSSize srcSz = NSMakeSize(36, 22);
        NSSize directSz = [sibA convertSize: srcSz toView: sibB];
        NSSize viaNilSz = [sibB convertSize: [sibA convertSize: srcSz toView: nil] fromView: nil];
        CHECK(nearSize(directSz, viaNilSz),
              "Group 4 size direct (%.1fx%.1f) != via nil (%.1fx%.1f)",
              directSz.width, directSz.height, viaNilSz.width, viaNilSz.height);
    }

    if (gFailures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
