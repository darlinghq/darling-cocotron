// -[NSView safeAreaInsets]: the documentation says the insets "reflect the superview's safe area plus any additional
// insets you specify". A subview that overlaps the part of its superview that the superview's additional insets take out
// of the safe area gets insets for that overlap; a subview inside the safe area gets none; the additional insets of the
// subview itself are added; the safe area passes down more than one level; the top of a flipped view is at its low y end.
// The expected values are derived from the documented summary, not observed on macOS; whether the window is on screen
// is not modelled.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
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

@interface FlippedSafeView : NSView
@end
@implementation FlippedSafeView
- (BOOL) isFlipped { return YES; }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        // the views are installed in a window, as the documentation describes the safe area
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *container = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [[window contentView] addSubview: container];
        NSView *parent = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [container addSubview: parent];
        [parent setAdditionalSafeAreaInsets: NSEdgeInsetsMake(10, 20, 5, 15)];
        expect(insetsAre([parent safeAreaInsets], 10, 20, 5, 15), "a view in the window whose superview has no safe area insets has only its additional insets");

        NSView *filling = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [parent addSubview: filling];
        expect(insetsAre([filling safeAreaInsets], 10, 20, 5, 15), "a subview that fills its superview gets the superview's insets");

        NSView *inside = [[NSView alloc] initWithFrame: NSMakeRect(30, 40, 40, 40)];
        [parent addSubview: inside];
        expect(insetsAre([inside safeAreaInsets], 0, 0, 0, 0), "a subview inside the safe area has no insets");

        NSView *corner = [[NSView alloc] initWithFrame: NSMakeRect(10, 0, 50, 50)];
        [parent addSubview: corner];
        expect(insetsAre([corner safeAreaInsets], 0, 10, 5, 0), "a subview over the left and bottom edge gets the overlap of those edges");

        [inside setAdditionalSafeAreaInsets: NSEdgeInsetsMake(1, 2, 3, 4)];
        expect(insetsAre([inside safeAreaInsets], 1, 2, 3, 4), "the subview's own additional insets are added to the inherited ones");
        [corner setAdditionalSafeAreaInsets: NSEdgeInsetsMake(1, 2, 3, 4)];
        expect(insetsAre([corner safeAreaInsets], 1, 12, 8, 4), "the inherited and the additional insets add up");

        NSView *grandchild = [[NSView alloc] initWithFrame: NSMakeRect(0, 50, 50, 50)];
        [filling addSubview: grandchild];
        expect(insetsAre([grandchild safeAreaInsets], 10, 20, 0, 0), "the safe area passes down two levels (top and left only: the child spans y 50 to 100 and x 0 to 50)");
        NSRect safe = [grandchild safeAreaRect];
        expect(NSEqualRects(safe, NSMakeRect(20, 0, 30, 40)), "the safe area rect of the grandchild is its bounds inside the insets");

        NSView *flippedParent = [[FlippedSafeView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [container addSubview: flippedParent];
        [flippedParent setAdditionalSafeAreaInsets: NSEdgeInsetsMake(10, 20, 5, 15)];
        NSView *plainChild = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [flippedParent addSubview: plainChild];
        expect(insetsAre([plainChild safeAreaInsets], 10, 20, 5, 15), "a non-flipped subview of a flipped superview gets the same visual insets");
        NSView *flippedChild = [[FlippedSafeView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [parent addSubview: flippedChild];
        expect(insetsAre([flippedChild safeAreaInsets], 10, 20, 5, 15), "a flipped subview of a non-flipped superview gets the same visual insets");
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
