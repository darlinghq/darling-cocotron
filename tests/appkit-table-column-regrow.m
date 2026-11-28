// Copyright (C) 2026 Lubos Dolezel
//
// How a table's columns follow its scroll view's width when the scroll view
// starts out narrower than the columns (as a split view's panes do while they
// are laid out): the columns must not collapse, and must fill the clip view
// again once it is wide enough. The expected values were observed on
// macOS 10.14.4 (black-box probe of scroll view widths, x86_64).
// The tests named quirk pin the QUIRK in -[NSTableView resizeWithOldSuperviewSize:].
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdarg.h>

static int failures;

static void fail(const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    fprintf(stderr, "FAIL ");
    vfprintf(stderr, format, ap);
    fprintf(stderr, "\n");
    va_end(ap);
    failures++;
}

static NSTableView *table;
static NSScrollView *scroll;

static void make(int count, CGFloat width, CGFloat minWidth) {
    table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    for (int i = 0; i < count; i++) {
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: [NSString stringWithFormat: @"c%d", i]]
                autorelease];
        [column setWidth: width];
        [column setMinWidth: minWidth];
        [table addTableColumn: column];
    }
    scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 0, 300)] autorelease];
    [scroll setDocumentView: table];
}

// Sets the scroll view's width and expects the width of the last column
static void widthGivesLast(CGFloat width, CGFloat expectedLast) {
    [scroll setFrame: NSMakeRect(0, 0, width, 300)];
    CGFloat last = [[[table tableColumns] lastObject] width];
    if (last != expectedLast)
        fail("scroll view %g wide: last column %g wide, expected %g", width, last, expectedLast);
}

// A narrow scroll view leaves a column that was wider alone, and the column fills the clip view once there is room.
static void test_quirk_narrow_start_regrows(void) {
    make(1, 100, 10);
    widthGivesLast(0, 100);
    widthGivesLast(12, 100);
    widthGivesLast(210, 207);
    widthGivesLast(600, 597);
}

// Columns that overflow the scroll view stay as they are while it changes, until the columns fit.
static void test_quirk_overflowing_columns_stay(void) {
    make(3, 130, 40);
    widthGivesLast(200, 130);
    widthGivesLast(210, 130);
    widthGivesLast(150, 130);
    widthGivesLast(500, 231);
}

// Columns that filled the old width follow the scroll view down to their minimum and up again.
static void test_filled_columns_follow(void) {
    make(3, 130, 40);
    widthGivesLast(1000, 731);
    widthGivesLast(300, 40);
    widthGivesLast(200, 40);
    widthGivesLast(100, 40);
    widthGivesLast(500, 231);

    make(1, 100, 10);
    widthGivesLast(500, 497);
    widthGivesLast(12, 10);
    widthGivesLast(13, 10);
    widthGivesLast(14, 11);
    widthGivesLast(210, 207);
}

// Once the columns were fitted, a width changed by hand does not stop them following the scroll view.
static void test_quirk_fitted_columns_follow_after_edit(void) {
    make(3, 130, 40);
    widthGivesLast(1000, 731);
    [[[table tableColumns] objectAtIndex: 0] setWidth: 50];
    widthGivesLast(1200, 1011);
    widthGivesLast(800, 611);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_quirk_narrow_start_regrows();
        test_quirk_overflowing_columns_stay();
        test_filled_columns_follow();
        test_quirk_fitted_columns_follow_after_edit();
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
