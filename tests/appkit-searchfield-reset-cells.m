#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

@interface TrackingSearchFieldCell : NSSearchFieldCell {
@public
    int _resetSearchCalls;
    int _resetCancelCalls;
}
@end

@implementation TrackingSearchFieldCell
- (void) resetSearchButtonCell {
    _resetSearchCalls++;
    [super resetSearchButtonCell];
}
- (void) resetCancelButtonCell {
    _resetCancelCalls++;
    [super resetCancelButtonCell];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        TrackingSearchFieldCell *cell = [[TrackingSearchFieldCell alloc] initTextCell: @"q"];
        CHECK(cell->_resetSearchCalls == 1);
        CHECK(cell->_resetCancelCalls == 1);
        CHECK([cell searchButtonCell] != nil);
        CHECK([cell cancelButtonCell] != nil);
        CHECK([[cell searchButtonCell] imageScaling] == NSImageScaleProportionallyUpOrDown);
        CHECK([[cell cancelButtonCell] imageScaling] == NSImageScaleProportionallyUpOrDown);

        NSButtonCell *customSearch = [[[NSButtonCell alloc] initTextCell: @"S"] autorelease];
        NSButtonCell *customCancel = [[[NSButtonCell alloc] initTextCell: @"C"] autorelease];
        [cell setSearchButtonCell: customSearch];
        [cell setCancelButtonCell: customCancel];
        CHECK([cell searchButtonCell] == customSearch);
        CHECK([cell cancelButtonCell] == customCancel);

        [cell resetSearchButtonCell];
        [cell resetCancelButtonCell];
        CHECK(cell->_resetSearchCalls == 2);
        CHECK(cell->_resetCancelCalls == 2);
        CHECK([cell searchButtonCell] != nil && [cell searchButtonCell] != customSearch);
        CHECK([cell cancelButtonCell] != nil && [cell cancelButtonCell] != customCancel);
        CHECK([[cell cancelButtonCell] image] != nil);
        CHECK([[cell searchButtonCell] imageScaling] == NSImageScaleProportionallyUpOrDown);
        CHECK([[cell cancelButtonCell] imageScaling] == NSImageScaleProportionallyUpOrDown);

        TrackingSearchFieldCell *copied = [cell copy];
        CHECK(copied != nil);
        CHECK([copied searchButtonCell] != nil && [copied searchButtonCell] != [cell searchButtonCell]);
        CHECK([copied cancelButtonCell] != nil && [copied cancelButtonCell] != [cell cancelButtonCell]);
        [copied release];

        // Keyed archive decode must also invoke resetSearchButtonCell and resetCancelButtonCell.
        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [cell encodeWithCoder: archiver];
        [archiver finishEncoding];

        NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
        TrackingSearchFieldCell *decoded = [[TrackingSearchFieldCell alloc] initWithCoder: unarchiver];
        [unarchiver finishDecoding];

        CHECK(decoded->_resetSearchCalls == 1);
        CHECK(decoded->_resetCancelCalls == 1);
        CHECK([decoded searchButtonCell] != nil);
        CHECK([decoded cancelButtonCell] != nil);
        CHECK([[decoded searchButtonCell] imageScaling] == NSImageScaleProportionallyUpOrDown);
        CHECK([[decoded cancelButtonCell] imageScaling] == NSImageScaleProportionallyUpOrDown);

        [decoded release];
        [cell release];
    }
    if (failures == 0)
        printf("PASS appkit-searchfield-reset-cells\n");
    return failures != 0;
}
