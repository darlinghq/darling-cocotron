// Copyright (C) 2026 Lubos Dolezel
// guest test: -[NSSearchFieldCell resetSearchButtonCell] and -resetCancelButtonCell.
// A new cell (-initTextCell:) sends both messages once and has a search and a cancel button cell with images. The
// messages give a cell that is set already its default image and leave it the cell of the search field cell;
// -initWithCoder: does not send them; a copy has cells of its own.
// The default search glass image is checked in appkit-search-glass-image.m.
// Observed on macOS 10.14.4 and 26.7.3 (see the comment in NSSearchFieldCell.m).
// Build: clang -framework AppKit appkit-searchfield-reset-cells.m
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
        CHECK([[cell searchButtonCell] image] != nil);
        CHECK([[cell cancelButtonCell] image] != nil);

        NSButtonCell *customSearch = [[[NSButtonCell alloc] initTextCell: @"S"] autorelease];
        NSButtonCell *customCancel = [[[NSButtonCell alloc] initTextCell: @"C"] autorelease];
        [cell setSearchButtonCell: customSearch];
        [cell setCancelButtonCell: customCancel];
        CHECK([cell searchButtonCell] == customSearch);
        CHECK([cell cancelButtonCell] == customCancel);
        CHECK([customSearch image] == nil);
        CHECK([customCancel image] == nil);

        [cell resetSearchButtonCell];
        [cell resetCancelButtonCell];
        CHECK(cell->_resetSearchCalls == 2);
        CHECK(cell->_resetCancelCalls == 2);
        CHECK([cell searchButtonCell] == customSearch);
        CHECK([cell cancelButtonCell] == customCancel);
        CHECK([customSearch image] != nil);
        CHECK([customCancel image] != nil);

        TrackingSearchFieldCell *copied = [cell copy];
        CHECK(copied != nil);
        CHECK([copied searchButtonCell] != nil && [copied searchButtonCell] != [cell searchButtonCell]);
        CHECK([copied cancelButtonCell] != nil && [copied cancelButtonCell] != [cell cancelButtonCell]);
        [copied release];

        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [cell encodeWithCoder: archiver];
        [archiver finishEncoding];

        NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
        TrackingSearchFieldCell *decoded = [[TrackingSearchFieldCell alloc] initWithCoder: unarchiver];
        [unarchiver finishDecoding];
        CHECK(decoded->_resetSearchCalls == 0);
        CHECK(decoded->_resetCancelCalls == 0);
        CHECK([decoded searchButtonCell] != nil);
        CHECK([decoded cancelButtonCell] != nil);

        [decoded release];
        [cell release];
    }
    if (failures == 0)
        printf("PASS appkit-searchfield-reset-cells\n");
    return failures != 0;
}
