// Copyright (C) 2026 fr4nck
//
// -[NSBrowser reloadColumn:] for a column that is among the maximum number of visible columns but does not fit the
// width of the browser. DEVONthink's columns view does this while the window is first laid out; the browser indexed
// its list of scroll views (one per column that fits) by the column and raised NSRangeException, which aborted
// applicationDidFinishLaunching and left the application without its main window. The documented part: a browser
// loads the columns its delegate answers for. GUESS (not stated in the documentation text used): a column that does
// not fit still gets its matrix, so it is available through matrixInColumn: once the browser is wide enough.
// Build: clang -fobjc-arc -framework AppKit appkit-browser-column-beyond-scroll-views.m
// Not covered: the display of the columns, and a column without a title (see the .md). On master the reload raises
// "index (1) beyond array bounds (1)".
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

int main(void) {
    @autoreleasepool {
        // 100 points wide with 150 point columns: one column fits, three are asked for
        NSBrowser *browser = [[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 100, 200)];
        rows = [Rows new];
        [browser setDelegate:(id)rows];
        [browser setMinColumnWidth:150];
        [browser setMaxVisibleColumns:3];
        [browser loadColumnZero];
        CHECK([browser matrixInColumn:0] != nil);

        @try {
            [browser reloadColumn:1];
            [browser reloadColumn:2];
        } @catch (NSException *e) {
            fprintf(stderr, "FAIL: raised %s %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
            failures++;
        }
        CHECK([browser matrixInColumn:1] != nil);
        CHECK([browser lastColumn] >= 1);

        // a browser wide enough for all three columns takes the same calls
        NSBrowser *wide = [[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 600, 200)];
        [wide setDelegate:(id)rows];
        [wide setMinColumnWidth:150];
        [wide setMaxVisibleColumns:3];
        [wide loadColumnZero];
        @try {
            [wide reloadColumn:1];
        } @catch (NSException *e) {
            fprintf(stderr, "FAIL: wide raised %s\n", [[e name] UTF8String]);
            failures++;
        }
        CHECK([wide matrixInColumn:1] != nil);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
