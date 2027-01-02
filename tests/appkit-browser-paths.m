// Copyright (C) 2027 Lubos Dolezel
//
// Paths, selection index paths and column widths of a browser. Observed on macOS 10.14.4 and 26.7.3.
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

// Four rows per column, called a0...a3 in the first one, b0...b3 in the second...; the third has leaves
@interface MatrixSource : NSObject <NSBrowserDelegate>
@end

@implementation MatrixSource
- (NSInteger) browser: (NSBrowser *) browser numberOfRowsInColumn: (NSInteger) column {
    return column > 3 ? 0 : 4;
}

- (void) browser: (NSBrowser *) browser willDisplayCell: (NSBrowserCell *) cell atRow: (NSInteger) row column: (NSInteger) column {
    [cell setStringValue: [NSString stringWithFormat: @"%c%ld", (char) ('a' + column), (long) row]];
    [cell setLeaf: column >= 2];
}
@end

// Refuses the selection of the program's choice
@interface RefusingSource : MatrixSource {
  @public
    int rows, strings;
}
@end

@implementation RefusingSource
- (BOOL) browser: (NSBrowser *) browser selectRow: (NSInteger) row inColumn: (NSInteger) column {
    rows++;
    return NO;
}

- (BOOL) browser: (NSBrowser *) browser selectCellWithString: (NSString *) title inColumn: (NSInteger) column {
    strings++;
    return NO;
}
@end

// Three children under every item down to the third level
@interface ItemSource : NSObject <NSBrowserDelegate> {
    NSMutableDictionary *items;
}
@end

@implementation ItemSource
- (void) dealloc {
    [items release];
    [super dealloc];
}

- (NSInteger) browser: (NSBrowser *) browser numberOfChildrenOfItem: (id) item {
    return 3;
}

- (id) browser: (NSBrowser *) browser child: (NSInteger) index ofItem: (id) item {
    NSString *name = [NSString stringWithFormat: @"%@%ld", item ?: @"", (long) index];
    if (items == nil)
        items = [NSMutableDictionary new];
    if ([items objectForKey: name] == nil)
        [items setObject: name forKey: name];
    return [items objectForKey: name];
}

- (BOOL) browser: (NSBrowser *) browser isLeafItem: (id) item {
    return [item length] >= 3;
}

- (id) browser: (NSBrowser *) browser objectValueForItem: (id) item {
    return item;
}
@end

static NSBrowser *browserWithDelegate(id delegate) {
    NSBrowser *browser = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 500, 300)] autorelease];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    [window autorelease];
    [window setReleasedWhenClosed: NO];
    [[window contentView] addSubview: browser];
    [browser setDelegate: delegate];
    [browser loadColumnZero];
    return browser;
}

static NSString *describe(NSArray *paths) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSIndexPath *path in paths) {
        NSMutableArray *parts = [NSMutableArray array];
        for (NSUInteger i = 0; i < [path length]; i++)
            [parts addObject: [NSString stringWithFormat: @"%lu", (unsigned long) [path indexAtPosition: i]]];
        [result addObject: [parts componentsJoinedByString: @","]];
    }
    return [result componentsJoinedByString: @" "];
}

static NSIndexPath *path2(NSUInteger first, NSUInteger second) {
    NSUInteger indexes[] = {first, second};
    return [NSIndexPath indexPathWithIndexes: indexes length: 2];
}

static void testPaths(void) {
    NSBrowser *plain = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 500, 300)] autorelease];
    EXPECT([plain pathSeparator], @"/");
    EXPECT([plain path], @"");
    CHECK([plain allowsTypeSelect] && ![plain isLoaded] && [plain lastColumn] == -1);
    CHECK([plain minColumnWidth] == 100 && [plain defaultColumnWidth] == -1);

    MatrixSource *source = [[[MatrixSource alloc] init] autorelease];
    NSBrowser *browser = browserWithDelegate(source);
    EXPECT([browser path], @"");
    [browser selectRow: 1 inColumn: 0];
    EXPECT([browser path], @"/a1");
    CHECK([browser lastColumn] == 1);
    [browser selectRow: 2 inColumn: 1];
    EXPECT([browser path], @"/a1/b2");
    EXPECT([browser pathToColumn: 0], @"");
    EXPECT([browser pathToColumn: 1], @"/a1");
    CHECK([browser setPath: @"/"] && [browser lastColumn] == 0);
    EXPECT([browser path], @"");
    CHECK([browser setPath: @"/a2/b3/c0"] && [browser lastColumn] == 2);
    EXPECT([browser path], @"/a2/b3/c0");
    // the part that exists is selected
    CHECK(![browser setPath: @"/a2/zz"]);
    EXPECT([browser path], @"/a2");
    // without a separator at the start the path goes on from the selection
    [browser setPath: @"/a1"];
    CHECK([browser setPath: @"b2"]);
    EXPECT([browser path], @"/a1/b2");
    CHECK([browser setPath: @"/a1/"]);
    EXPECT([browser path], @"/a1");
    CHECK([browser setPath: @""]);
    EXPECT([browser path], @"/a1");
    [browser setPathSeparator: @":"];
    [browser setPath: @":a1:b1"];
    EXPECT([browser path], @":a1:b1");

    NSInteger row = -7, column = -7;
    NSRect frame = [browser frameOfRow: 1 inColumn: 1];
    CHECK([browser getRow: &row column: &column forPoint: NSMakePoint(NSMidX(frame), NSMidY(frame))]);
    CHECK(row == 1 && column == 1);
    CHECK(![browser getRow: &row column: &column forPoint: NSMakePoint(-50, -50)]);
    CHECK(row == -1 && column == -1);

    RefusingSource *refusing = [[[RefusingSource alloc] init] autorelease];
    browser = browserWithDelegate(refusing);
    CHECK(![browser setPath: @"/a1/b2"] && refusing->strings == 1);
    [browser selectRow: 2 inColumn: 0];
    CHECK(refusing->rows == 1);
    EXPECT([browser path], @"");
}

static void testIndexPaths(void) {
    ItemSource *source = [[[ItemSource alloc] init] autorelease];
    NSBrowser *browser = browserWithDelegate(source);
    CHECK([browser selectionIndexPath] == nil && [[browser selectionIndexPaths] count] == 0);
    CHECK([[browser indexPathForColumn: 0] length] == 0);
    [browser setSelectionIndexPath: path2(1, 2)];
    EXPECT(describe([browser selectionIndexPaths]), @"1,2");
    EXPECT([browser path], @"/1/12");
    CHECK([browser lastColumn] == 2);
    EXPECT(describe([NSArray arrayWithObject: [browser indexPathForColumn: 1]]), @"1");
    EXPECT([browser itemAtIndexPath: path2(1, 1)], @"11");
    [browser setAllowsMultipleSelection: YES];
    [browser setSelectionIndexPaths: [NSArray arrayWithObjects: path2(0, 1), path2(0, 2), nil]];
    EXPECT(describe([browser selectionIndexPaths]), @"0,1 0,2");
    EXPECT_EXCEPTION(NSInvalidArgumentException,
                     [browser setSelectionIndexPaths: [NSArray arrayWithObjects: path2(0, 1), path2(1, 2), nil]]);
    [browser setSelectionIndexPaths: [NSArray array]];
    CHECK([[browser selectionIndexPaths] count] == 0 && [browser lastColumn] == 0);
    CHECK([browser isLeafItem: @"000"] && ![browser isLeafItem: @"00"]);
}

static void testWidths(void) {
    NSBrowser *browser = browserWithDelegate([[[MatrixSource alloc] init] autorelease]);
    [browser setColumnResizingType: NSBrowserUserColumnResizing];
    [browser setPath: @"/a1/b1"];
    [browser setWidth: 150 ofColumn: 0];
    CHECK([browser widthOfColumn: 0] == 150 && NSWidth([browser frameOfColumn: 0]) == 150);
    [browser setWidth: 10 ofColumn: 0];
    CHECK([browser widthOfColumn: 0] == 100); // the minimum

    [browser setMaxVisibleColumns: 3];
    [browser setAllowsMultipleSelection: YES];
    NSBrowser *copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: browser]];
    CHECK([copy columnResizingType] == NSBrowserUserColumnResizing);
    CHECK([copy maxVisibleColumns] == 3 && [copy minColumnWidth] == 100 && [copy allowsMultipleSelection]);
    EXPECT([copy pathSeparator], @"/");
}

// A browser that was never resized shows the columns that it loads beside the first one.
static void testColumnsShown(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSBrowser *browser = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 500, 300)] autorelease];
    MatrixSource *source = [[[MatrixSource alloc] init] autorelease];
    [browser setDelegate: (id) source];
    [[window contentView] addSubview: browser];
    [browser loadColumnZero];
    [browser selectRow: 0 inColumn: 0];
    CHECK([browser lastColumn] == 1);
    CHECK(NSEqualRects(NSMakeRect(0, 0, 124, 1), NSMakeRect(NSMinX([browser frameOfColumn: 0]), 0, NSWidth([browser frameOfColumn: 0]), 1)));
    CHECK(NSMinX([browser frameOfColumn: 1]) == 126);
    NSMatrix *matrix = [browser matrixInColumn: 1];
    CHECK([matrix window] == window);
    CHECK(NSIntersectsRect([browser convertRect: [matrix visibleRect] fromView: matrix], [browser frameOfColumn: 1]));
    CHECK(!NSIntersectsRect([browser convertRect: [matrix visibleRect] fromView: matrix], [browser frameOfColumn: 0]));
    [browser setDelegate: nil];
    [window release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    testPaths();
    testIndexPaths();
    testWidths();
    testColumnsShown();
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
