// Copyright (C) 2027 Lubos Dolezel
//
// Hidden rows keep their indexes, take no room and are passed over by the arrow keys. Observed on macOS 10.14.4 and 26.7.3.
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

@interface RowSource : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
  @public
    NSInteger rows;
}
@end

// The first row is a group row
@interface GroupSource : RowSource
@end

@implementation GroupSource
- (BOOL) tableView: (NSTableView *) table isGroupRow: (NSInteger) row {
    return row == 0;
}
@end

@implementation RowSource
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return rows;
}

- (NSView *) tableView: (NSTableView *) table viewForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 50, 17)] autorelease];
    [field setIntegerValue: row];
    return field;
}
@end

static NSString *indexes(NSIndexSet *set) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = [set firstIndex]; i != NSNotFound; i = [set indexGreaterThanIndex: i])
        [parts addObject: [NSString stringWithFormat: @"%lu", (unsigned long) i]];
    return [parts componentsJoinedByString: @","];
}

static void press(NSTableView *table, unichar key, NSUInteger flags) {
    NSString *characters = [NSString stringWithCharacters: &key length: 1];
    [table keyDown: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint
                                modifierFlags: flags | NSFunctionKeyMask | NSNumericPadKeyMask timestamp: 0
                                 windowNumber: [[table window] windowNumber] context: nil characters: characters
                  charactersIgnoringModifiers: characters isARepeat: NO keyCode: key == NSDownArrowFunctionKey ? 125 : 126]];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 300) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease];
    RowSource *source = [[RowSource alloc] init];
    source->rows = 8;
    [table addTableColumn: column];
    [table setRowHeight: 17];
    [table setIntercellSpacing: NSMakeSize(3, 2)];
    [table setDataSource: source];
    [table setDelegate: source];
    [scroll setDocumentView: table];
    [[window contentView] addSubview: scroll];
    [table reloadData];
    [window makeFirstResponder: table];
    [window layoutIfNeeded];

    NSIndexSet *hidden = [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(2, 2)];
    CGFloat before = NSMinY([table rectOfRow: 2]);
    [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 1] byExtendingSelection: NO];
    [table hideRowsAtIndexes: hidden withAnimation: NSTableViewAnimationEffectNone];
    EXPECT(indexes([table hiddenRowIndexes]), @"2,3");
    CHECK([table numberOfRows] == 8);
    CHECK(NSMinY([table rectOfRow: 4]) == before);
    CHECK(NSEqualRects([table rectOfRow: 2], [table rectOfRow: 1]) && NSEqualRects([table rectOfRow: 3], [table rectOfRow: 1]));
    CHECK([table rowAtPoint: NSMakePoint(5, NSMidY([table rectOfRow: 4]))] == 4);

    press(table, NSDownArrowFunctionKey, 0);
    EXPECT(indexes([table selectedRowIndexes]), @"4");
    press(table, NSUpArrowFunctionKey, 0);
    EXPECT(indexes([table selectedRowIndexes]), @"1");
    // extending the selection and the program reach them
    [table setAllowsMultipleSelection: YES];
    press(table, NSDownArrowFunctionKey, NSShiftKeyMask);
    EXPECT(indexes([table selectedRowIndexes]), @"1,2");
    [table selectAll: nil];
    EXPECT(indexes([table selectedRowIndexes]), @"0,1,2,3,4,5,6,7");
    [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 5] byExtendingSelection: NO];
    [table hideRowsAtIndexes: [NSIndexSet indexSetWithIndex: 5] withAnimation: NSTableViewAnimationEffectNone];
    EXPECT(indexes([table selectedRowIndexes]), @"5");
    EXPECT(indexes([table hiddenRowIndexes]), @"2,3,5");

    source->rows = 9;
    [table insertRowsAtIndexes: [NSIndexSet indexSetWithIndex: 0] withAnimation: NSTableViewAnimationEffectNone];
    EXPECT(indexes([table hiddenRowIndexes]), @"3,4,6");
    source->rows = 8;
    [table removeRowsAtIndexes: [NSIndexSet indexSetWithIndex: 3] withAnimation: NSTableViewAnimationEffectNone];
    EXPECT(indexes([table hiddenRowIndexes]), @"3,5");
    [table moveRowAtIndex: 3 toIndex: 0];
    EXPECT(indexes([table hiddenRowIndexes]), @"0,5");
    [table reloadData];
    EXPECT(indexes([table hiddenRowIndexes]), @"");
    EXPECT_EXCEPTION(@"NSTableViewException", [table hideRowsAtIndexes: [NSIndexSet indexSetWithIndex: 50]
                                                         withAnimation: NSTableViewAnimationEffectNone]);
    [table hideRowsAtIndexes: hidden withAnimation: NSTableViewAnimationEffectNone];
    [table unhideRowsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(1, 2)] withAnimation: NSTableViewAnimationEffectNone];
    EXPECT(indexes([table hiddenRowIndexes]), @"3");
    CHECK(NSMinY([table rectOfRow: 4]) == before + NSHeight([table rectOfRow: 2]));
    [table setDataSource: nil];
    [table setDelegate: nil];

    // beside a group row a hidden row has no height
    GroupSource *groups = [[[GroupSource alloc] init] autorelease];
    groups->rows = 4;
    table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease]];
    [table setDataSource: groups];
    [table setDelegate: groups];
    [table reloadData];
    before = NSMinY([table rectOfRow: 1]);
    [table hideRowsAtIndexes: [NSIndexSet indexSetWithIndex: 1] withAnimation: NSTableViewAnimationEffectNone];
    CHECK(NSHeight([table rectOfRow: 1]) == 0 && NSMinY([table rectOfRow: 1]) == before && NSMinY([table rectOfRow: 2]) == before);
    [table setDataSource: nil];
    [table setDelegate: nil];
    [window release];
    [source release];
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
