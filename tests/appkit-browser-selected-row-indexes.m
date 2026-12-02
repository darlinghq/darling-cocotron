// Copyright (C) 2026 fr4nck
//
// -[NSBrowser selectedRowIndexesInColumn:] and -selectRowIndexes:inColumn: (macOS 10.6): the first returns the indexes of the
// selected rows of a column, the second selects rows. Behaviour not stated in the documentation was observed on macOS 26.7.3 and
// Mac OS X 10.14.4 (identical on both): a column that is not loaded answers nil (also a negative one) and is ignored by the setter,
// a column without selection answers an empty set, an empty set clears the selection (selectedRowInColumn: is -1 afterwards), a set
// of several rows selects only its first when multiple selection is not allowed, and selects all of them when it is allowed; with
// multiple selection, a row beyond the rows of the column raises NSRangeException.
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
        CHECK([browser selectedRowIndexesInColumn:0] != nil);
        CHECK([browser selectedRowIndexesInColumn:7] == nil);
        CHECK([browser selectedRowIndexesInColumn:-1] == nil);

        [browser selectRow:2 inColumn:0];
        CHECK([[browser selectedRowIndexesInColumn:0] isEqualToIndexSet:[NSIndexSet indexSetWithIndex:2]]);

        [browser selectRowIndexes:[NSIndexSet indexSetWithIndex:4] inColumn:0];
        CHECK([[browser selectedRowIndexesInColumn:0] isEqualToIndexSet:[NSIndexSet indexSetWithIndex:4]]);
        CHECK([browser selectedRowInColumn:0] == 4);

        NSMutableIndexSet *two = [NSMutableIndexSet indexSetWithIndex:1];
        [two addIndex:3];
        [browser selectRowIndexes:two inColumn:0];   // only the first without multiple selection
        CHECK([browser selectedRowInColumn:0] == 1);

        [browser selectRowIndexes:[NSIndexSet indexSet] inColumn:0];   // clears the selection
        CHECK([[browser selectedRowIndexesInColumn:0] count] == 0);
        CHECK([browser selectedRowInColumn:0] == -1);

        [browser selectRowIndexes:[NSIndexSet indexSetWithIndex:1] inColumn:7];   // a column that is not loaded is ignored
        CHECK([browser lastColumn] == 0);

        NSBrowser *multi = makeBrowser(YES);
        [multi selectRowIndexes:two inColumn:0];
        CHECK([[multi selectedRowIndexesInColumn:0] isEqualToIndexSet:two]);
        [multi selectRowIndexes:[NSIndexSet indexSet] inColumn:0];
        CHECK([[multi selectedRowIndexesInColumn:0] count] == 0);

        NSMutableIndexSet *beyond = [NSMutableIndexSet indexSetWithIndex:2];
        [beyond addIndex:9];
        BOOL raised = NO;
        @try {
            [multi selectRowIndexes:beyond inColumn:0];
        } @catch (NSException *e) {
            raised = [[e name] isEqualToString:NSRangeException];
        }
        CHECK(raised);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
