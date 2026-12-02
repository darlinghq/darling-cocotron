// Copyright (C) 2026 fr4nck
//
// A browser that is narrower than its columns needs: selecting a row of a branch cell loads the next column even when the browser
// is too narrow to show it, and the browser must not index a scroll view it did not make for that column (on master the selection
// raised NSRangeException, "index (1) beyond array bounds (1)"). Observed on macOS 26.7.3 and Mac OS X 10.14.4 (identical): in a
// browser 100 points wide with columns of at least 150 points and at most 3 visible columns, selecting row 1 of column 0 loads
// column 1 (lastColumn 1, matrixInColumn:1 not nil), selecting row 1 of column 1 loads column 2, and reloadColumn: of a column that
// is not loaded changes nothing there. A browser wide enough for all three columns takes the same calls.
// Build: clang -fobjc-arc -framework AppKit appkit-browser-column-beyond-scroll-views.m
// Not covered: the display and scrolling of the columns (Mojave scrolls to the last column and macOS 26 does not). reloadColumn:
// of a column that is not loaded is not covered: Darling creates the column, macOS leaves it unloaded.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Rows : NSObject
@end
@implementation Rows
- (NSInteger)browser:(NSBrowser *)browser numberOfRowsInColumn:(NSInteger)column { return 3; }
- (NSString *)browser:(NSBrowser *)browser titleOfColumn:(NSInteger)column { return @"title"; }
- (void)browser:(NSBrowser *)browser willDisplayCell:(id)cell atRow:(NSInteger)row column:(NSInteger)column {
    [cell setStringValue:[NSString stringWithFormat:@"row %ld", (long)row]];
    [cell setLeaf:NO];
}
@end

static Rows *rows;

static void checkWidth(CGFloat width) {
    NSBrowser *browser = [[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, width, 200)];
    rows = [Rows new];
    [browser setDelegate:(id)rows];
    [browser setMinColumnWidth:150];
    [browser setMaxVisibleColumns:3];
    [browser loadColumnZero];
    CHECK([browser matrixInColumn:0] != nil);
    CHECK([browser matrixInColumn:1] == nil);
    CHECK([browser lastColumn] == 0);

    @try {
        [browser selectRow:1 inColumn:0];
        CHECK([browser lastColumn] == 1);
        CHECK([browser matrixInColumn:1] != nil);
        [browser reloadColumn:1];
        [browser selectRow:1 inColumn:1];
        CHECK([browser lastColumn] == 2);
        CHECK([browser matrixInColumn:2] != nil);
        [browser reloadColumn:2];
        CHECK([browser matrixInColumn:1] != nil);
    } @catch (NSException *e) {
        fprintf(stderr, "FAIL: raised %s %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        checkWidth(100);   // one column fits, three are asked for
        checkWidth(600);   // all three fit
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
