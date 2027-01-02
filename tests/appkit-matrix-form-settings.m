// Copyright (C) 2027 Lubos Dolezel
//
// Settings of matrices and forms that archives keep, and actions sent for several cells. Observed on macOS 10.14.4 and 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void expectString(int line, NSString *got, NSString *want) {
    if (![got isEqual: want]) {
        printf("FAIL %d:\n  got  %s\n  want %s\n", line, [got UTF8String], [want UTF8String]);
        failures++;
    }
}
#define EXPECT(got, want) expectString(__LINE__, got, want)
#define EXPECT_EXCEPTION(wanted, ...) do { \
        NSString *raised = nil; \
        @try { __VA_ARGS__; } @catch (NSException *e) { raised = [e name]; } \
        expectString(__LINE__, raised, wanted); \
    } while (0)

@interface Visitor : NSObject {
  @public
    NSMutableString *log;
    int left;
}
@end

@implementation Visitor
- (BOOL) visit: (NSCell *) cell {
    [log appendFormat: @"%ld ", (long) [cell tag]];
    return --left > 0;
}
@end

static id archivedCopy(id object) {
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: object]];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSCell *prototype = [[[NSTextFieldCell alloc] initTextCell: @"abc"] autorelease];
    NSMatrix *matrix = [[[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 200, 100) mode: NSTrackModeMatrix prototype: prototype
                                           numberOfRows: 2 numberOfColumns: 2] autorelease];
    CHECK(![matrix autorecalculatesCellSize] && ![matrix autosizesCells]);
    [matrix setAutorecalculatesCellSize: YES];
    CHECK([matrix autorecalculatesCellSize] && ![matrix autosizesCells]);
    NSMatrix *copy = archivedCopy(matrix);
    CHECK([copy autorecalculatesCellSize] && ![copy autosizesCells]);
    CHECK([copy selectedRow] == -1 && [copy selectedColumn] == -1);

    NSMatrix *list = [[[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 200, 100) mode: NSListModeMatrix cellClass: [NSButtonCell class]
                                         numberOfRows: 2 numberOfColumns: 2] autorelease];
    for (int i = 0; i < 4; i++)
        [[[list cells] objectAtIndex: i] setTag: i + 1];
    Visitor *visitor = [[[Visitor alloc] init] autorelease];
    visitor->log = [NSMutableString string];
    visitor->left = 99;
    [list sendAction: @selector(visit:) to: visitor forAllCells: YES];
    EXPECT(visitor->log, @"1 2 3 4 ");
    // it ends when the action says so
    [visitor->log setString: @""];
    visitor->left = 2;
    [list sendAction: @selector(visit:) to: visitor forAllCells: YES];
    EXPECT(visitor->log, @"1 2 ");
    [list selectCellAtRow: 0 column: 1];
    [visitor->log setString: @""];
    visitor->left = 99;
    [list sendAction: @selector(visit:) to: visitor forAllCells: NO];
    EXPECT(visitor->log, @"2 ");

    NSMatrix *radio = [[[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 200, 100) mode: NSRadioModeMatrix cellClass: [NSButtonCell class]
                                          numberOfRows: 2 numberOfColumns: 2] autorelease];
    [radio selectCellAtRow: 1 column: 1];
    copy = archivedCopy(radio);
    CHECK([copy selectedRow] == 1 && [copy selectedColumn] == 1);

    NSForm *form = [[[NSForm alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
    NSFormCell *cell = [form addEntry: @"Name:"];
    CHECK([form preferredTextFieldWidth] == 0 && [cell preferredTextFieldWidth] == -1);
    CGFloat width = [cell cellSize].width;
    [form setPreferredTextFieldWidth: 180];
    CHECK([cell preferredTextFieldWidth] == 180 && [cell cellSize].width > width);
    CHECK(fabs([cell cellSize].width - [cell titleWidth] - 184) < 0.01 && fabs(width - [cell titleWidth] - 12) < 0.01);
    CHECK([cell cellSize].height > 10 && [cell cellSize].height < 40);
    [cell setPreferredTextFieldWidth: 90];
    CHECK([(NSFormCell *) archivedCopy(cell) preferredTextFieldWidth] == 90);
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
