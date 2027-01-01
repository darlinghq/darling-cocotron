// A subview that extends beyond a zero-height or smaller superview must not inherit safeAreaInsets from the
// overflow region (observed on macOS 26.1): only the overlap with the superview's unsafe margin strips counts.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

static BOOL insetsAre(NSEdgeInsets i, CGFloat top, CGFloat left, CGFloat bottom, CGFloat right)
{
    return i.top == top && i.left == left && i.bottom == bottom && i.right == right;
}

@interface SafeOverflowFlippedView : NSView
@end
@implementation SafeOverflowFlippedView
- (BOOL) isFlipped { return YES; }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSView *unflippedZero = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 185, 0)] autorelease];
        NSView *flippedChild = [[[SafeOverflowFlippedView alloc] initWithFrame: NSMakeRect(0, 0, 185, 110)] autorelease];
        [unflippedZero addSubview: flippedChild];
        expect(insetsAre([flippedChild safeAreaInsets], 0, 0, 0, 0),
               "unflipped(185x0) -> flipped(185x110) has zero safeAreaInsets");
        expect(NSEqualRects([flippedChild safeAreaRect], NSMakeRect(0, 0, 185, 110)),
               "unflipped(185x0) -> flipped(185x110) safeAreaRect equals bounds");

        NSView *unflippedChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 185, 110)] autorelease];
        [unflippedZero addSubview: unflippedChild];
        expect(insetsAre([unflippedChild safeAreaInsets], 0, 0, 0, 0),
               "unflipped(185x0) -> unflipped(185x110) has zero safeAreaInsets");
        expect(NSEqualRects([unflippedChild safeAreaRect], NSMakeRect(0, 0, 185, 110)),
               "unflipped(185x0) -> unflipped(185x110) safeAreaRect equals bounds");

        NSView *flippedZero = [[[SafeOverflowFlippedView alloc] initWithFrame: NSMakeRect(0, 0, 185, 0)] autorelease];
        NSView *flippedOfFlipped = [[[SafeOverflowFlippedView alloc] initWithFrame: NSMakeRect(0, 0, 185, 110)] autorelease];
        [flippedZero addSubview: flippedOfFlipped];
        expect(insetsAre([flippedOfFlipped safeAreaInsets], 0, 0, 0, 0),
               "flipped(185x0) -> flipped(185x110) has zero safeAreaInsets");
        expect(NSEqualRects([flippedOfFlipped safeAreaRect], NSMakeRect(0, 0, 185, 110)),
               "flipped(185x0) -> flipped(185x110) safeAreaRect equals bounds");

        NSView *zeroWidthParent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 0, 110)] autorelease];
        NSView *wideChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 110)] autorelease];
        [zeroWidthParent addSubview: wideChild];
        expect(insetsAre([wideChild safeAreaInsets], 0, 0, 0, 0),
               "unflipped(0x110) -> unflipped(50x110) has zero safeAreaInsets");

        NSView *rowParent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 441, 17)] autorelease];
        NSView *tallFlippedChild = [[[SafeOverflowFlippedView alloc] initWithFrame: NSMakeRect(10, -6, 431, 28)] autorelease];
        [rowParent addSubview: tallFlippedChild];
        expect(insetsAre([tallFlippedChild safeAreaInsets], 0, 0, 0, 0),
               "unflipped(441x17) -> flipped(10,-6,431x28) has zero safeAreaInsets");
        expect(NSEqualRects([tallFlippedChild safeAreaRect], NSMakeRect(0, 0, 431, 28)),
               "unflipped(441x17) -> flipped(10,-6,431x28) safeAreaRect equals bounds");

        NSView *insetParent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [insetParent setAdditionalSafeAreaInsets: NSEdgeInsetsMake(10, 20, 5, 15)];

        NSView *exactChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [insetParent addSubview: exactChild];
        expect(insetsAre([exactChild safeAreaInsets], 10, 20, 5, 15),
               "inset(100x100) -> child(100x100) inherits (10,20,5,15)");
        expect(NSEqualRects([exactChild safeAreaRect], NSMakeRect(20, 5, 65, 85)),
               "inset(100x100) -> child(100x100) safeAreaRect is (20,5,65,85)");

        NSView *overflowChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 120)] autorelease];
        [insetParent addSubview: overflowChild];
        expect(insetsAre([overflowChild safeAreaInsets], 10, 20, 5, 15),
               "inset(100x100) -> overflowing child(100x120) still inherits only (10,20,5,15)");
        expect(NSEqualRects([overflowChild safeAreaRect], NSMakeRect(20, 5, 65, 105)),
               "inset(100x100) -> overflowing child(100x120) safeAreaRect is (20,5,65,105)");

        NSView *overflowFlippedChild = [[[SafeOverflowFlippedView alloc] initWithFrame: NSMakeRect(0, 0, 100, 120)] autorelease];
        [insetParent addSubview: overflowFlippedChild];
        expect(insetsAre([overflowFlippedChild safeAreaInsets], 10, 20, 5, 15),
               "inset(100x100) -> overflowing flipped child(100x120) still inherits only (10,20,5,15)");
        expect(NSEqualRects([overflowFlippedChild safeAreaRect], NSMakeRect(20, 10, 65, 105)),
               "inset(100x100) -> overflowing flipped child(100x120) safeAreaRect is (20,10,65,105)");

        NSView *flippedInsetParent = [[[SafeOverflowFlippedView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [flippedInsetParent setAdditionalSafeAreaInsets: NSEdgeInsetsMake(10, 20, 5, 15)];
        NSView *unflippedOverflow = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 120)] autorelease];
        [flippedInsetParent addSubview: unflippedOverflow];
        expect(insetsAre([unflippedOverflow safeAreaInsets], 10, 20, 5, 15),
               "flipped inset(100x100) -> overflowing unflipped child(100x120) inherits (10,20,5,15)");
        expect(NSEqualRects([unflippedOverflow safeAreaRect], NSMakeRect(20, 5, 65, 105)),
               "flipped inset(100x100) -> overflowing unflipped child(100x120) safeAreaRect is (20,5,65,105)");

        NSView *partialOverlap = [[[NSView alloc] initWithFrame: NSMakeRect(-10, 95, 25, 20)] autorelease];
        [insetParent addSubview: partialOverlap];
        expect(insetsAre([partialOverlap safeAreaInsets], 10, 20, 0, 0),
               "inset(100x100) -> partial corner overflow (-10,95,25x20) inherits (10,20,0,0)");

        NSView *outsideChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 110, 100, 20)] autorelease];
        [insetParent addSubview: outsideChild];
        expect(insetsAre([outsideChild safeAreaInsets], 10, 20, 0, 15),
               "inset(100x100) -> non-overlapping child(0,110,100x20) inherits (10,20,0,15)");

        NSView *edgeTouchingChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 100, 100, 20)] autorelease];
        [insetParent addSubview: edgeTouchingChild];
        expect(insetsAre([edgeTouchingChild safeAreaInsets], 10, 20, 0, 15),
               "inset(100x100) -> edge-touching child(0,100,100x20) inherits (10,20,0,15)");

        // Multi-level overflow and scrolled (non-zero bounds origin) superview.
        NSView *grandchildOverflow = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 130)] autorelease];
        [overflowChild addSubview: grandchildOverflow];
        expect(insetsAre([grandchildOverflow safeAreaInsets], 10, 20, 5, 15),
               "multi-level overflowing grandchild inherits (10,20,5,15)");

        NSView *scrolledParent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [scrolledParent setBoundsOrigin: NSMakePoint(0, 20)];
        [scrolledParent setAdditionalSafeAreaInsets: NSEdgeInsetsMake(10, 0, 5, 0)];
        NSView *scrolledChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 20, 100, 120)] autorelease];
        [scrolledParent addSubview: scrolledChild];
        expect(insetsAre([scrolledChild safeAreaInsets], 10, 0, 5, 0),
               "scrolled superview bounds origin(0,20) -> child(0,20,100x120) inherits (10,0,5,0)");

        // Overlapping vertical insets on superview must not invert via convertRect Y-swap.
        NSView *overlappingInsetsParent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [overlappingInsetsParent setAdditionalSafeAreaInsets: NSEdgeInsetsMake(60, 0, 60, 0)];
        NSView *bottomHalfChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
        [overlappingInsetsParent addSubview: bottomHalfChild];
        expect(insetsAre([bottomHalfChild safeAreaInsets], 10, 0, 60, 0),
               "exhausted vertical parent insets (60,0,60,0) -> child(0,0,100x50) gets (10,0,60,0)");

        // Collapsed zero-height frame with non-empty bounds has no overlap area.
        NSView *collapsedFrameChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 50, 100, 0)] autorelease];
        [collapsedFrameChild setBoundsSize: NSMakeSize(100, 100)];
        [insetParent addSubview: collapsedFrameChild];
        expect(insetsAre([collapsedFrameChild safeAreaInsets], 0, 20, 0, 15),
               "zero-height frame with non-empty bounds (0,50,100x0) gets (0,20,0,15)");
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
