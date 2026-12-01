// Copyright (C) 2026 fr4nck
//
// -[NSBrowser selectedRowIndexesInColumn:] and -selectRowIndexes:inColumn: (macOS 10.6). DEVONthink's columns view (an NSBrowser
// subclass) asks for the selected rows of a column when the user clicks in it; with the method missing the exception is uncaught
// and the application aborts. The documented part: the first returns the indexes of the selected rows of a column; the second
// selects rows. GUESS (not stated in the documentation text used): an empty set clears the selection, a column that does not
// exist answers an empty set, and a set of several rows selects only its first when multiple selection is not allowed.
// Build: clang -fobjc-arc -framework AppKit appkit-browser-selected-row-indexes.m
// Not covered: scrolling, display. On master the first call raises an unrecognized selector.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Rows : NSObject
@end
@implementation Rows
- (NSInteger)browser:(NSBrowser *)browser numberOfRowsInColumn:(NSInteger)column { return column == 0 ? 5 : 0; }
- (void)browser:(NSBrowser *)browser willDisplayCell:(id)cell atRow:(NSInteger)row column:(NSInteger)column {
    [cell setStringValue:[NSString stringWithFormat:@"row %ld", (long)row]];
    [cell setLeaf:YES];
}
@end

static Rows *rows;

static NSBrowser *makeBrowser(BOOL multiple) {
    NSBrowser *browser = [[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];

    rows = [Rows new];
    [browser setDelegate:(id)rows];
    [browser setAllowsMultipleSelection:multiple];
    [browser loadColumnZero];
    return browser;
}

int main(void) {
    @autoreleasepool {
        NSBrowser *browser = makeBrowser(NO);

        CHECK([browser respondsToSelector:@selector(selectedRowIndexesInColumn:)]);
        CHECK([[browser selectedRowIndexesInColumn:0] count] == 0);
        CHECK([[browser selectedRowIndexesInColumn:7] count] == 0);   // GUESS: a missing column answers an empty set

        [browser selectRow:2 inColumn:0];
        CHECK([[browser selectedRowIndexesInColumn:0] isEqualToIndexSet:[NSIndexSet indexSetWithIndex:2]]);

        [browser selectRowIndexes:[NSIndexSet indexSetWithIndex:4] inColumn:0];
        CHECK([[browser selectedRowIndexesInColumn:0] isEqualToIndexSet:[NSIndexSet indexSetWithIndex:4]]);

        NSMutableIndexSet *two = [NSMutableIndexSet indexSetWithIndex:1];
        [two addIndex:3];
        [browser selectRowIndexes:two inColumn:0];   // GUESS: only the first without multiple selection
        CHECK([[browser selectedRowIndexesInColumn:0] isEqualToIndexSet:[NSIndexSet indexSetWithIndex:1]]);

        [browser selectRowIndexes:[NSIndexSet indexSet] inColumn:0];   // GUESS: clears the selection
        CHECK([[browser selectedRowIndexesInColumn:0] count] == 0);

        NSBrowser *multi = makeBrowser(YES);
        [multi selectRowIndexes:two inColumn:0];
        CHECK([[multi selectedRowIndexesInColumn:0] isEqualToIndexSet:two]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
