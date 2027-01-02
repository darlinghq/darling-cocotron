// Regression test for -[NSBrowser addColumn] and scroll-view bounds safety
// in -scrollColumnsLeftBy: / -scrollColumnsRightBy:.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

@interface AddColumnDelegate : NSObject {
    NSInteger _lastLoadedColumn;
}
- (NSInteger) lastLoadedColumn;
@end

@implementation AddColumnDelegate
- (id) init {
    self = [super init];
    if (self != nil)
        _lastLoadedColumn = -1;
    return self;
}
- (NSInteger) lastLoadedColumn {
    return _lastLoadedColumn;
}
- (NSInteger) browser: (NSBrowser *) browser numberOfRowsInColumn: (NSInteger) column {
    _lastLoadedColumn = column;
    return column + 2;
}
- (NSString *) browser: (NSBrowser *) browser titleOfColumn: (NSInteger) column {
    return [NSString stringWithFormat: @"Col %ld", (long) column];
}
- (void) browser: (NSBrowser *) browser
        willDisplayCell: (id) cell
                  atRow: (NSInteger) row
                 column: (NSInteger) column
{
    [cell setStringValue: [NSString stringWithFormat: @"c%ld r%ld", (long) column, (long) row]];
    [cell setLeaf: NO];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        AddColumnDelegate *delegate = [[[AddColumnDelegate alloc] init] autorelease];
        NSBrowser *browser = [[[NSBrowser alloc]
                initWithFrame: NSMakeRect(0, 0, 600, 200)] autorelease];
        [browser setDelegate: (id) delegate];
        [browser setMaxVisibleColumns: 2];
        [browser setMinColumnWidth: 150];
        [browser tile];

        // Empty browser starts with no columns; addColumn loads column 0.
        CHECK([browser lastColumn] == -1, "empty browser lastColumn=%ld, expected -1",
              (long) [browser lastColumn]);
        [browser addColumn];
        CHECK([browser lastColumn] == 0, "first addColumn lastColumn=%ld, expected 0",
              (long) [browser lastColumn]);
        CHECK([delegate lastLoadedColumn] == 0, "delegate lastLoadedColumn=%ld, expected 0",
              (long) [delegate lastLoadedColumn]);
        CHECK([[browser matrixInColumn: 0] numberOfRows] == 2,
              "column 0 should have 2 rows");
        CHECK([[browser titleOfColumn: 0] isEqualToString: @"Col 0"],
              "column 0 title mismatch");

        // Adding columns 1, 2, 3 preserves earlier columns and scrolls into view.
        [browser addColumn];
        CHECK([browser lastColumn] == 1, "second addColumn lastColumn=%ld, expected 1",
              (long) [browser lastColumn]);
        CHECK([[browser matrixInColumn: 1] numberOfRows] == 3,
              "column 1 should have 3 rows");
        CHECK([browser firstVisibleColumn] == 0, "column 1 fits without scrolling");

        [browser addColumn];
        CHECK([browser lastColumn] == 2, "third addColumn lastColumn=%ld, expected 2",
              (long) [browser lastColumn]);
        CHECK([[browser matrixInColumn: 2] numberOfRows] == 4,
              "column 2 should have 4 rows");
        CHECK([[browser titleOfColumn: 2] isEqualToString: @"Col 2"],
              "column 2 title mismatch");
        CHECK([browser firstVisibleColumn] == 1,
              "expected firstVisibleColumn=1 after adding col 2, got %ld",
              (long) [browser firstVisibleColumn]);
        CHECK([[browser matrixInColumn: 0] numberOfRows] == 2,
              "column 0 should remain preserved");

        [browser addColumn];
        CHECK([browser lastColumn] == 3, "fourth addColumn lastColumn=%ld, expected 3",
              (long) [browser lastColumn]);
        CHECK([browser firstVisibleColumn] == 2,
              "expected firstVisibleColumn=2 after adding col 3, got %ld",
              (long) [browser firstVisibleColumn]);

        // Negative scroll offsets are no-ops (must not wrap around and scroll).
        [browser scrollColumnsLeftBy: 1];
        CHECK([browser firstVisibleColumn] == 1,
              "expected firstVisibleColumn=1 after scroll left by 1, got %ld",
              (long) [browser firstVisibleColumn]);
        [browser scrollColumnsRightBy: -5];
        CHECK([browser firstVisibleColumn] == 1,
              "negative scrollColumnsRightBy: must not change firstVisibleColumn (got %ld)",
              (long) [browser firstVisibleColumn]);
        [browser scrollColumnsLeftBy: -5];
        CHECK([browser firstVisibleColumn] == 1,
              "negative scrollColumnsLeftBy: must not change firstVisibleColumn (got %ld)",
              (long) [browser firstVisibleColumn]);

        // Scroll left back to column 0 safely.
        [browser scrollColumnsLeftBy: 2];
        CHECK([browser firstVisibleColumn] == 0,
              "expected firstVisibleColumn=0 after scroll left, got %ld",
              (long) [browser firstVisibleColumn]);

        // Narrow browser (fewer scroll views than _numberOfVisibleColumns) never throws.
        // Adding a 4th column (index 3) exceeds maxVisibleColumns (3), exercising both
        // scrollColumnsRightBy: and scrollColumnsLeftBy: bounds clamping.
        NSBrowser *narrow = [[[NSBrowser alloc]
                initWithFrame: NSMakeRect(0, 0, 100, 200)] autorelease];
        [narrow setDelegate: (id) delegate];
        [narrow setMinColumnWidth: 150];
        [narrow setMaxVisibleColumns: 3];
        [narrow tile];
        @try {
            [narrow addColumn];
            [narrow addColumn];
            [narrow addColumn];
            [narrow addColumn];
            CHECK([narrow lastColumn] == 3, "narrow addColumn lastColumn=%ld, expected 3",
                  (long) [narrow lastColumn]);
            CHECK([narrow firstVisibleColumn] == 1,
                  "narrow addColumn firstVisibleColumn=%ld, expected 1",
                  (long) [narrow firstVisibleColumn]);
            [narrow scrollColumnsLeftBy: 1];
            CHECK([narrow firstVisibleColumn] == 0,
                  "narrow scrollColumnsLeftBy:1 firstVisibleColumn=%ld, expected 0",
                  (long) [narrow firstVisibleColumn]);
        } @catch (NSException *ex) {
            failures++;
            fprintf(stderr, "FAIL narrow addColumn raised %s: %s\n",
                    [[ex name] UTF8String], [[ex reason] UTF8String]);
        }

        // Nil delegate creates empty column without crashing.
        NSBrowser *nilDel = [[[NSBrowser alloc]
                initWithFrame: NSMakeRect(0, 0, 400, 200)] autorelease];
        [nilDel setDelegate: nil];
        [nilDel addColumn];
        CHECK([nilDel lastColumn] == 0, "nil-delegate addColumn lastColumn=%ld, expected 0",
              (long) [nilDel lastColumn]);
        CHECK([nilDel matrixInColumn: 0] != nil, "nil-delegate column 0 matrix should exist");
    }
    if (failures) {
        fprintf(stderr, "%d failure(s)\n", failures);
        return 1;
    }
    puts("PASS");
    return 0;
}
