// NSMatrix -setToolTip:forCell: and -toolTipForCell: store per-cell tooltips,
// register/update NSView tooltip rects without retain cycles, and coexist with
// view-level tooltips.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static int deallocCount;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

@interface TrackedMatrix : NSMatrix
@end

@implementation TrackedMatrix
- (void) dealloc {
    deallocCount++;
    [super dealloc];
}
@end

static BOOL hasTrackingAreaWithRectAndOwner(NSMatrix *matrix, NSRect expectedRect, NSString *expectedOwner) {
    for (NSTrackingArea *area in [matrix trackingAreas]) {
        if (NSEqualRects([area rect], expectedRect) &&
            [[area owner] isKindOfClass: [NSString class]] &&
            [(NSString *) [area owner] isEqualToString: expectedOwner])
            return YES;
    }
    return NO;
}

static NSComparisonResult reverseTitleCompare(id a, id b, void *ctx) {
    (void) ctx;
    return [[b title] compare: [a title]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSButtonCell *proto = [[[NSButtonCell alloc] init] autorelease];
        TrackedMatrix *matrix = [[TrackedMatrix alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)
                                                                mode: NSRadioModeMatrix
                                                           prototype: proto
                                                        numberOfRows: 2
                                                     numberOfColumns: 2];
        [matrix setCellSize: NSMakeSize(80, 30)];
        [matrix setIntercellSpacing: NSMakeSize(10, 10)];

        NSCell *c00 = [matrix cellAtRow: 0 column: 0];
        NSCell *c01 = [matrix cellAtRow: 0 column: 1];
        NSCell *c10 = [matrix cellAtRow: 1 column: 0];
        NSCell *c11 = [matrix cellAtRow: 1 column: 1];
        [c00 setTitle: @"A"];
        [c01 setTitle: @"B"];
        [c10 setTitle: @"C"];
        [c11 setTitle: @"D"];
        NSCell *foreign = [[[NSButtonCell alloc] init] autorelease];

        // Default is nil
        CHECK([matrix toolTipForCell: c00] == nil, "default tooltip is nil");
        CHECK([matrix toolTipForCell: nil] == nil, "nil cell tooltip is nil");
        CHECK([matrix toolTip] == nil, "default view tooltip is nil");

        // Foreign cell is ignored
        [matrix setToolTip: @"Foreign" forCell: foreign];
        CHECK([matrix toolTipForCell: foreign] == nil, "foreign cell tooltip ignored");

        // Set tooltip with mutable string and verify copy semantics + tracking area registration
        NSMutableString *mut = [NSMutableString stringWithString: @"Top Left"];
        [matrix setToolTip: mut forCell: c00];
        [mut appendString: @" Mutated"];
        CHECK([[matrix toolTipForCell: c00] isEqualToString: @"Top Left"], "tooltip copied on set");
        CHECK([matrix toolTip] == nil, "cell tooltip does not pollute view -toolTip");
        CHECK(hasTrackingAreaWithRectAndOwner(matrix, [matrix cellFrameAtRow: 0 column: 0], @"Top Left"),
              "cell tooltip rect registered at c00 frame");

        // View-level tooltip coexists with cell tooltips
        [matrix setToolTip: @"Matrix Tip"];
        CHECK([[matrix toolTip] isEqualToString: @"Matrix Tip"], "view -toolTip returns matrix tip");
        CHECK(hasTrackingAreaWithRectAndOwner(matrix, [matrix cellFrameAtRow: 0 column: 0], @"Top Left"),
              "cell tooltip rect survives setToolTip:");

        [matrix setToolTip: @"Bottom Right" forCell: c11];
        CHECK([[matrix toolTipForCell: c11] isEqualToString: @"Bottom Right"], "c11 tooltip stored");
        CHECK([matrix toolTipForCell: c01] == nil, "c01 still has no tooltip");
        CHECK(hasTrackingAreaWithRectAndOwner(matrix, [matrix cellFrameAtRow: 1 column: 1], @"Bottom Right"),
              "c11 tooltip rect registered");

        // Empty string stores empty string without registering a tooltip rect
        [matrix setToolTip: @"" forCell: c01];
        CHECK([[matrix toolTipForCell: c01] isEqualToString: @""], "empty string stored");
        CHECK(!hasTrackingAreaWithRectAndOwner(matrix, [matrix cellFrameAtRow: 0 column: 1], @""),
              "empty tooltip does not register tracking area");
        [matrix setToolTip: nil forCell: c01];

        // Geometry changes update registered tooltip rects
        [matrix setCellSize: NSMakeSize(60, 25)];
        [matrix setIntercellSpacing: NSMakeSize(5, 5)];
        CHECK(hasTrackingAreaWithRectAndOwner(matrix, [matrix cellFrameAtRow: 1 column: 1], @"Bottom Right"),
              "tooltip rect updated after setCellSize:/setIntercellSpacing:");

        // Sorting updates tooltip rects to the cells' new positions
        [matrix sortUsingFunction: reverseTitleCompare context: NULL];
        CHECK([matrix cellAtRow: 0 column: 0] == c11, "c11 moved to (0,0) after reverse sort");
        CHECK(hasTrackingAreaWithRectAndOwner(matrix, [matrix cellFrameAtRow: 0 column: 0], @"Bottom Right"),
              "c11 tooltip rect moved to (0,0) after sort");
        CHECK(hasTrackingAreaWithRectAndOwner(matrix, [matrix cellFrameAtRow: 1 column: 1], @"Top Left"),
              "c00 tooltip rect moved to (1,1) after sort");

        // Clear tooltip with nil removes its rect
        [matrix setToolTip: nil forCell: c11];
        CHECK([matrix toolTipForCell: c11] == nil, "nil clears tooltip");
        CHECK(!hasTrackingAreaWithRectAndOwner(matrix, [matrix cellFrameAtRow: 0 column: 0], @"Bottom Right"),
              "cleared tooltip rect removed");

        // Removing a column drops tooltips for removed cells while keeping surviving cells
        [c00 retain];
        [matrix removeColumn: 1];
        CHECK([matrix toolTipForCell: c00] == nil, "removed column cell tooltip cleared");
        [c00 release];

        // Replacing a cell via putCell:atRow:column: clears old cell tooltip
        NSCell *surviving = [matrix cellAtRow: 0 column: 0];
        [matrix setToolTip: @"Before Replace" forCell: surviving];
        [surviving retain];
        NSCell *replacement = [[[NSButtonCell alloc] init] autorelease];
        [matrix putCell: replacement atRow: 0 column: 0];
        CHECK([matrix toolTipForCell: surviving] == nil, "replaced cell tooltip cleared");
        CHECK([matrix toolTipForCell: replacement] == nil, "replacement cell starts with nil tooltip");
        [surviving release];

        // Leave an active cell tooltip on the matrix and verify no retain cycle on release
        [matrix setToolTip: @"Active On Dealloc" forCell: replacement];
        [matrix release];
    }
    CHECK(deallocCount == 1, "matrix with active cell tooltip deallocates without retain cycle");
    printf(failures ? "FAIL appkit-matrix-tooltips\n" : "PASS appkit-matrix-tooltips\n");
    return failures != 0;
}
