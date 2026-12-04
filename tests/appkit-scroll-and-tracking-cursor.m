// Horizontal scroll deltaX direction in NSScrollView (negative scrollingDeltaX
// scrolls right, positive scrolls left) and NSTrackingCursorUpdate tracking area
// delivery in NSWindow.
// Build without ARC. Prints PASS and exits 0 on success.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

#define CHECK_ORIGIN(sv, ex, ey) do { \
    NSPoint o_ = [[sv contentView] bounds].origin; \
    if (fabs(o_.x - (ex)) > 1e-6 || fabs(o_.y - (ey)) > 1e-6) { \
        fprintf(stderr, "FAIL line %d: origin (%g, %g), expected (%g, %g)\n", \
                __LINE__, o_.x, o_.y, (double)(ex), (double)(ey)); \
        failures++; \
    } \
} while (0)

@interface NSEvent (PrivateScrollTest)
- (void) _setPreciseScrollingDeltaX: (CGFloat) deltaX
                             deltaY: (CGFloat) deltaY
                              phase: (NSEventPhase) phase;
@end

@interface NSWindow (PrivateCursorTest)
- (BOOL) platformWindowSetCursorEvent: (id) window;
@end

@interface ProbeWindow : NSWindow {
@public
    NSPoint probeMousePoint;
}
@end

@implementation ProbeWindow
- (BOOL) isKeyWindow {
    return YES;
}
- (NSPoint) mouseLocationOutsideOfEventStream {
    return probeMousePoint;
}
@end

@interface CursorRecorder : NSObject {
@public
    int enteredCount;
    int exitedCount;
    int cursorUpdateCount;
}
@end

@implementation CursorRecorder
- (void) mouseEntered: (NSEvent *) event { enteredCount++; }
- (void) mouseExited: (NSEvent *) event { exitedCount++; }
- (void) cursorUpdate: (NSEvent *) event { cursorUpdateCount++; }
@end

static NSEvent *makeWheelEvent(CGFloat dx, CGFloat dy) {
    return [NSEvent mouseEventWithType: NSScrollWheel
                              location: NSMakePoint(10, 10)
                         modifierFlags: 0
                                window: nil
                            clickCount: 1
                                deltaX: dx
                                deltaY: dy];
}

static NSEvent *makePreciseScrollEvent(CGFloat dx, CGFloat dy) {
    NSEvent *event = makeWheelEvent(0, 0);
    [(id) event _setPreciseScrollingDeltaX: dx deltaY: dy phase: NSEventPhaseChanged];
    return event;
}

static void testHorizontalScrollDeltaX(NSWindow *window) {
    NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    [sv setHasVerticalScroller: NO];
    [sv setHasHorizontalScroller: NO];
    [sv setHorizontalLineScroll: 5];
    [sv setVerticalLineScroll: 7];

    NSView *doc = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1000, 800)] autorelease];
    [sv setDocumentView: doc];
    [window setContentView: sv];
    [[sv contentView] scrollToPoint: NSMakePoint(100, 200)];
    [sv reflectScrolledClipView: [sv contentView]];
    CHECK_ORIGIN(sv, 100, 200);

    // Negative scrollingDeltaX scrolls right (increases visible.origin.x).
    [sv scrollWheel: makePreciseScrollEvent(-25, 0)];
    CHECK_ORIGIN(sv, 125, 200);

    // Positive scrollingDeltaX scrolls left (decreases visible.origin.x).
    [sv scrollWheel: makePreciseScrollEvent(10, 0)];
    CHECK_ORIGIN(sv, 115, 200);

    // Non-precise wheel horizontal delta multiplies by horizontalLineScroll * 3.
    [sv scrollWheel: makeWheelEvent(-2, 0)];
    CHECK_ORIGIN(sv, 145, 200);

    // Clamping at document bounds.
    [sv scrollWheel: makePreciseScrollEvent(5000, 0)];
    CHECK_ORIGIN(sv, 0, 200);
    [sv scrollWheel: makePreciseScrollEvent(-5000, 0)];
    CHECK_ORIGIN(sv, 800, 200);
}

static void testCursorUpdateTrackingAreas(void) {
    ProbeWindow *win = [[ProbeWindow alloc]
            initWithContentRect: NSMakeRect(0, 0, 300, 200)
                      styleMask: NSWindowStyleMaskBorderless
                        backing: NSBackingStoreBuffered
                          defer: NO];
    [win setReleasedWhenClosed: NO];

    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    [win setContentView: view];

    CursorRecorder *outerRec = [[[CursorRecorder alloc] init] autorelease];
    CursorRecorder *innerRec = [[[CursorRecorder alloc] init] autorelease];

    NSTrackingArea *outer = [[[NSTrackingArea alloc]
            initWithRect: NSMakeRect(10, 10, 200, 150)
                 options: NSTrackingActiveInKeyWindow | NSTrackingCursorUpdate | NSTrackingMouseEnteredAndExited
                   owner: outerRec
                userInfo: nil] autorelease];
    NSTrackingArea *inner = [[[NSTrackingArea alloc]
            initWithRect: NSMakeRect(40, 40, 60, 60)
                 options: NSTrackingActiveInKeyWindow | NSTrackingCursorUpdate | NSTrackingMouseEnteredAndExited
                   owner: innerRec
                userInfo: nil] autorelease];
    [view addTrackingArea: outer];
    [view addTrackingArea: inner];

    // Outside all areas: no cursorUpdate: delivered.
    win->probeMousePoint = NSMakePoint(250, 180);
    [win platformWindowSetCursorEvent: nil];
    CHECK(outerRec->cursorUpdateCount == 0);
    CHECK(innerRec->cursorUpdateCount == 0);

    // Enter outer only: outer receives cursorUpdate:.
    win->probeMousePoint = NSMakePoint(20, 20);
    [win platformWindowSetCursorEvent: nil];
    CHECK(outerRec->enteredCount == 1);
    CHECK(outerRec->cursorUpdateCount == 1);
    CHECK(innerRec->cursorUpdateCount == 0);

    // Move into inner: inner receives cursorUpdate:, outer does not re-fire.
    win->probeMousePoint = NSMakePoint(50, 50);
    [win platformWindowSetCursorEvent: nil];
    CHECK(outerRec->cursorUpdateCount == 1);
    CHECK(innerRec->enteredCount == 1);
    CHECK(innerRec->cursorUpdateCount == 1);

    // Move within inner: no duplicate cursorUpdate:.
    win->probeMousePoint = NSMakePoint(60, 60);
    [win platformWindowSetCursorEvent: nil];
    CHECK(innerRec->cursorUpdateCount == 1);

    // Exit inner while remaining inside outer: outer receives cursorUpdate: via remaining list.
    win->probeMousePoint = NSMakePoint(20, 20);
    [win platformWindowSetCursorEvent: nil];
    CHECK(innerRec->exitedCount == 1);
    CHECK(outerRec->cursorUpdateCount == 2);

    // Exit outer as well: outer exits, no new cursorUpdate:.
    win->probeMousePoint = NSMakePoint(250, 180);
    [win platformWindowSetCursorEvent: nil];
    CHECK(outerRec->exitedCount == 1);
    CHECK(outerRec->cursorUpdateCount == 2);

    [win close];
    [win release];
}

int main(void) {
    setenv("DARLING_APPKIT_SMOOTH_SCROLL", "0", 1);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *scrollWin = [[NSWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 200, 100)
                          styleMask: NSWindowStyleMaskBorderless
                            backing: NSBackingStoreBuffered
                              defer: NO];
        [scrollWin setReleasedWhenClosed: NO];
        testHorizontalScrollDeltaX(scrollWin);
        [scrollWin close];
        [scrollWin release];

        testCursorUpdateTrackingAreas();
    }
    if (failures) {
        fprintf(stderr, "FAILED %d\n", failures);
        return 1;
    }
    printf("PASS: horizontal scroll deltaX and cursorUpdate tracking areas\n");
    return 0;
}
