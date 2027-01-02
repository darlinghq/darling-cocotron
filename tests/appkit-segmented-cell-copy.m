// CFLAGS: -framework Foundation -framework AppKit
//
// A copy of a segmented cell has segments of its own: changing or releasing it leaves the original as it was. The image
// of a segment is the same object in both.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSegmentedCell *cell = [[[NSSegmentedCell alloc] init] autorelease];
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(8, 8)] autorelease];

        [cell setSegmentCount: 2];
        [cell setLabel: @"one" forSegment: 0];
        [cell setImage: image forSegment: 0];
        [cell setTag: 7 forSegment: 0];
        [cell setToolTip: @"tip" forSegment: 0];
        [cell setSelectedSegment: 0];

        NSSegmentedCell *copy = [cell copy];
        expect([copy segmentCount] == 2 && [[copy labelForSegment: 0] isEqualToString: @"one"] &&
                       [copy tagForSegment: 0] == 7 && [[copy toolTipForSegment: 0] isEqualToString: @"tip"] &&
                       [copy imageForSegment: 0] == image && [copy selectedSegment] == 0,
               "the copy has the segments of the original");
        [copy setLabel: @"other" forSegment: 0];
        [copy setSelectedSegment: 1];
        [copy setSegmentCount: 3];
        expect([[cell labelForSegment: 0] isEqualToString: @"one"], "the original keeps its label");
        expect([cell isSelectedForSegment: 0] && ![cell isSelectedForSegment: 1], "the original keeps its selection");
        expect([cell segmentCount] == 2, "the original keeps its segment count");

        // Releasing a copy that shares the original's arrays would free them under it.
        if (failures == 0) {
            [copy release];
            expect([cell segmentCount] == 2 && [[cell labelForSegment: 0] isEqualToString: @"one"] &&
                           [cell imageForSegment: 0] == image && [[cell toolTipForSegment: 0] isEqualToString: @"tip"],
                   "the original is whole after the copy is released");
        }
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        puts("ALL PASSED");
    return failures ? 1 : 0;
}
