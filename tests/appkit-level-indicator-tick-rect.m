// NSLevelIndicator / NSLevelIndicatorCell -rectOfTickMarkAtIndex: returns the
// tick mark bounding rect matching drawWithFrame:inView:.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

@interface FlippedControlView : NSView
@end

@implementation FlippedControlView
- (BOOL) isFlipped {
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSLevelIndicator *ind = [[[NSLevelIndicator alloc] initWithFrame: NSMakeRect(0, 0, 101, 24)] autorelease];
        [ind setLevelIndicatorStyle: NSLevelIndicatorStyleContinuousCapacity];
        [ind setMinValue: 0];
        [ind setMaxValue: 10];
        [ind setNumberOfTickMarks: 0];
        CHECK(NSIsEmptyRect([ind rectOfTickMarkAtIndex: 0]), "zero tick marks returns empty rect");

        [ind setNumberOfTickMarks: 5];
        [ind setNumberOfMajorTickMarks: 3];
        [ind setTickMarkPosition: NSTickMarkPositionBelow];

        // Out-of-bounds indices return NSZeroRect
        CHECK(NSIsEmptyRect([ind rectOfTickMarkAtIndex: -1]), "negative index is empty");
        CHECK(NSIsEmptyRect([ind rectOfTickMarkAtIndex: 5]), "index == count is empty");

        NSRect t0 = [ind rectOfTickMarkAtIndex: 0];
        NSRect t1 = [ind rectOfTickMarkAtIndex: 1];
        NSRect t2 = [ind rectOfTickMarkAtIndex: 2];
        NSRect t4 = [ind rectOfTickMarkAtIndex: 4];

        CHECK(!NSIsEmptyRect(t0) && !NSIsEmptyRect(t1) && !NSIsEmptyRect(t2) && !NSIsEmptyRect(t4),
              "valid tick rects are non-empty");
        // Strictly increasing x positions across width 101 (0, 25, 50, 75, 100)
        CHECK(fabs(NSMinX(t0) - 0.0) < 0.5, "first tick at x=0");
        CHECK(fabs(NSMinX(t1) - 25.0) < 0.5, "second tick at x=25");
        CHECK(fabs(NSMinX(t2) - 50.0) < 0.5, "middle tick at x=50");
        CHECK(fabs(NSMinX(t4) - 100.0) < 0.5, "last tick at x=100");
        // Major ticks (0, 2, 4) are taller than minor tick (1)
        CHECK(NSHeight(t0) > NSHeight(t1), "major tick taller than minor tick");
        CHECK(NSHeight(t2) == NSHeight(t0), "middle major tick matches first major tick");

        // Discrete capacity style also produces matching tick rects
        [ind setLevelIndicatorStyle: NSLevelIndicatorStyleDiscreteCapacity];
        NSRect d0 = [ind rectOfTickMarkAtIndex: 0];
        NSRect d2 = [ind rectOfTickMarkAtIndex: 2];
        CHECK(NSEqualRects(d0, t0), "discrete capacity tick 0 matches continuous capacity");
        CHECK(NSEqualRects(d2, t2), "discrete capacity tick 2 matches continuous capacity");
        [ind setLevelIndicatorStyle: NSLevelIndicatorStyleContinuousCapacity];

        // Unflipped NSLevelIndicator: ticks above have larger y than ticks below
        [ind setTickMarkPosition: NSTickMarkPositionAbove];
        NSRect t0Above = [ind rectOfTickMarkAtIndex: 0];
        CHECK(!NSIsEmptyRect(t0Above), "tick above is non-empty");
        CHECK(NSMinY(t0Above) > NSMinY(t0), "unflipped: above tick has larger y than below tick");

        // Flipped controlView: ticks above have smaller y than ticks below
        FlippedControlView *flippedView = [[[FlippedControlView alloc] initWithFrame: NSMakeRect(0, 0, 101, 24)] autorelease];
        NSLevelIndicatorCell *flippedCell = [[[NSLevelIndicatorCell alloc] initWithLevelIndicatorStyle: NSLevelIndicatorStyleContinuousCapacity] autorelease];
        [flippedCell setControlView: flippedView];
        [flippedCell setNumberOfTickMarks: 5];
        [flippedCell setNumberOfMajorTickMarks: 3];
        [flippedCell setTickMarkPosition: NSTickMarkPositionBelow];
        NSRect fBelow = [flippedCell rectOfTickMarkAtIndex: 0];
        [flippedCell setTickMarkPosition: NSTickMarkPositionAbove];
        NSRect fAbove = [flippedCell rectOfTickMarkAtIndex: 0];
        CHECK(!NSIsEmptyRect(fBelow) && !NSIsEmptyRect(fAbove), "flipped tick rects non-empty");
        CHECK(NSMinY(fAbove) < NSMinY(fBelow), "flipped: above tick has smaller y than below tick");

        // Empty frame returns NSZeroRect
        NSLevelIndicator *emptyInd = [[[NSLevelIndicator alloc] initWithFrame: NSZeroRect] autorelease];
        [emptyInd setLevelIndicatorStyle: NSLevelIndicatorStyleContinuousCapacity];
        [emptyInd setNumberOfTickMarks: 3];
        CHECK(NSIsEmptyRect([emptyInd rectOfTickMarkAtIndex: 0]), "empty frame returns empty rect");

        // Single tick mark centers horizontally
        [ind setNumberOfTickMarks: 1];
        [ind setNumberOfMajorTickMarks: 1];
        NSRect single = [ind rectOfTickMarkAtIndex: 0];
        CHECK(fabs(NSMinX(single) - 50.0) < 0.5, "single tick centered at x=50");

        // Non-capacity styles return NSZeroRect
        [ind setNumberOfTickMarks: 5];
        [ind setLevelIndicatorStyle: NSLevelIndicatorStyleRating];
        CHECK(NSIsEmptyRect([ind rectOfTickMarkAtIndex: 0]), "rating style has no tick rects");
        [ind setLevelIndicatorStyle: NSLevelIndicatorStyleRelevancy];
        CHECK(NSIsEmptyRect([ind rectOfTickMarkAtIndex: 0]), "relevancy style has no tick rects");

        // Standalone cell with no controlView returns NSZeroRect
        NSLevelIndicatorCell *cell = [[[NSLevelIndicatorCell alloc] initWithLevelIndicatorStyle: NSLevelIndicatorStyleContinuousCapacity] autorelease];
        [cell setNumberOfTickMarks: 3];
        CHECK(NSIsEmptyRect([cell rectOfTickMarkAtIndex: 0]), "detached cell returns empty rect");
    }
    printf(failures ? "FAIL appkit-level-indicator-tick-rect\n" : "PASS appkit-level-indicator-tick-rect\n");
    return failures != 0;
}
