// Copyright (C) 2026 Lubos Dolezel
// guest test: the text of a search field (drawn, edited, hit) goes where the field's
// rectForSearchTextWhenCentered: puts it, so a field that moves the search button and the text together (the filter
// bar of Xcode's navigator) does not draw the placeholder over the glyph. A field that overrides nothing keeps the
// default layout, and a cell drawn in a frame other than its field's bounds keeps its own layout.
// macOS 26.1 black-box probes X1, X4 cover the field override and the centered YES flag; the other-frame case is a
// GUESS (see NSSearchFieldCell.m).
// Build: clang -framework AppKit appkit-searchfield-text-rect.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

@interface ShiftedSearchField : NSSearchField
@end

@implementation ShiftedSearchField
- (NSRect) rectForSearchTextWhenCentered: (BOOL) isCentered {
    NSRect r = [super rectForSearchTextWhenCentered: isCentered];
    r.origin.x += 30;
    r.size.width -= 30;
    return r;
}
@end

// Returns different rects for YES and NO, as the probe X4 field did
@interface FlagSearchField : NSSearchField
@end

@implementation FlagSearchField
- (NSRect) rectForSearchTextWhenCentered: (BOOL) isCentered {
    return isCentered ? NSMakeRect(31, 3, 101, 16) : NSMakeRect(47, 5, 53, 12);
}
- (NSRect) rectForSearchButtonWhenCentered: (BOOL) isCentered {
    return isCentered ? NSMakeRect(7, 4, 15, 14) : NSMakeRect(9, 6, 11, 10);
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 200, 22);

        NSSearchField *plain = [[NSSearchField alloc] initWithFrame: frame];
        NSSearchFieldCell *plainCell = [plain cell];
        NSRect defaultText = [plainCell searchTextRectForBounds: [plain bounds]];
        CHECK(NSEqualRects([plainCell titleRectForBounds: [plain bounds]], defaultText));
        CHECK(NSEqualRects([plainCell drawingRectForBounds: [plain bounds]], defaultText));
        CHECK(NSMinX(defaultText) == 20 && NSWidth(defaultText) == 200 - 20 - 22);

        ShiftedSearchField *shifted = [[ShiftedSearchField alloc] initWithFrame: frame];
        NSSearchFieldCell *cell = [shifted cell];
        NSRect text = [cell searchTextRectForBounds: [shifted bounds]];
        CHECK(NSMinX(text) == NSMinX(defaultText) + 30);
        CHECK(NSEqualRects([cell titleRectForBounds: [shifted bounds]], text));

        CHECK(NSEqualRects([cell drawingRectForBounds: [shifted bounds]], text));

        // another frame: the cell's own layout
        NSRect other = NSMakeRect(5, 0, 120, 22);
        CHECK(NSMinX([cell titleRectForBounds: other]) == 5 + 20);
        CHECK(NSWidth([cell titleRectForBounds: other]) == 120 - 20 - 22);
        CHECK(NSEqualRects([cell drawingRectForBounds: other], [cell titleRectForBounds: other]));

        // a cell that has no field: horizontal layout is the cell's own; y and height come from the bare cell's bezel
        // state, which differs from a configured field's cell, so only x and width are compared
        NSSearchFieldCell *loose = [[NSSearchFieldCell alloc] initTextCell: @""];
        NSRect looseTitle = [loose titleRectForBounds: frame];
        CHECK(NSMinX(looseTitle) == NSMinX(defaultText) && NSWidth(looseTitle) == NSWidth(defaultText));
        CHECK(NSEqualRects([loose searchTextRectForBounds: frame], looseTitle));
        CHECK(NSEqualRects([loose drawingRectForBounds: frame], looseTitle));
        [loose release];

        // the cell always asks with centered YES
        FlagSearchField *flag = [[FlagSearchField alloc] initWithFrame: frame];
        NSSearchFieldCell *flagCell = [flag cell];
        NSRect yesText = NSMakeRect(31, 3, 101, 16);
        CHECK(NSEqualRects([flagCell titleRectForBounds: [flag bounds]], yesText));
        CHECK(NSEqualRects([flagCell searchTextRectForBounds: [flag bounds]], yesText));
        CHECK(NSEqualRects([flagCell drawingRectForBounds: [flag bounds]], yesText));
        CHECK(NSEqualRects([flagCell searchButtonRectForBounds: [flag bounds]], NSMakeRect(7, 4, 15, 14)));
        [flag release];
        [shifted release];
        [plain release];
    }
    if (failures) {
        fprintf(stderr, "FAIL: %d check(s) failed\n", failures);
        return 1;
    }
    printf("PASS appkit-searchfield-text-rect\n");
    return 0;
}
