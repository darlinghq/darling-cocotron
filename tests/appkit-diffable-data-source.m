// Copyright (C) 2027 Lubos Dolezel
//
// Snapshots applied to a table and to a collection view: the views have the new contents on return, the completion handler is called
// once, one snapshot can be applied from the handler of another or from a background queue. Observed on macOS 26.7.3.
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

static NSArray *numbers(int first, int count) {
    NSMutableArray *result = [NSMutableArray array];
    for (int i = 0; i < count; i++)
        [result addObject: [NSNumber numberWithInt: first + i]];
    return result;
}

static void runFor(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void addItem(NSDiffableDataSourceSnapshot *snapshot, int number) {
    [snapshot appendItemsWithIdentifiers: numbers(number, 1)];
}

static void testSnapshot(void) {
    NSDiffableDataSourceSnapshot *snapshot = [[[NSDiffableDataSourceSnapshot alloc] init] autorelease];
    EXPECT_EXCEPTION(NSInternalInconsistencyException, addItem(snapshot, 1));
    [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObject: @"A"]];
    EXPECT_EXCEPTION(NSInternalInconsistencyException, [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObject: @"A"]]);
    addItem(snapshot, 1);
    [snapshot deleteItemsWithIdentifiers: numbers(9, 1)];
    CHECK([snapshot numberOfItems] == 1);
}

static void testTable(void) {
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease]];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 300) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    [[window contentView] addSubview: table];
    NSTableViewDiffableDataSource *source = [[NSTableViewDiffableDataSource alloc]
        initWithTableView: table cellProvider: ^NSView *(NSTableView *view, NSTableColumn *column, NSInteger row, id identifier) {
            NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 50, 17)] autorelease];
            [field setObjectValue: identifier];
            return field;
        }];
    CHECK([table dataSource] == (id) source);
    NSDiffableDataSourceSnapshot *snapshot = [[[NSDiffableDataSourceSnapshot alloc] init] autorelease];
    [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObjects: @"A", @"B", nil]];
    [snapshot appendItemsWithIdentifiers: numbers(1, 3) intoSectionWithIdentifier: @"A"];
    [snapshot appendItemsWithIdentifiers: numbers(4, 2) intoSectionWithIdentifier: @"B"];
    __block int completed = 0;
    [source applySnapshot: snapshot animatingDifferences: NO completion: ^{ completed++; }];
    CHECK([table numberOfRows] == 5);
    runFor(0.3);
    CHECK(completed == 1);
    CHECK([source rowForItemIdentifier: [NSNumber numberWithInt: 4]] == 3);
    CHECK([source rowForItemIdentifier: [NSNumber numberWithInt: 99]] == NSNotFound);
    CHECK([source rowForSectionIdentifier: @"A"] == NSNotFound); // it has no header
    CHECK([source itemIdentifierForRow: 77] == nil);

    // the selection stays with the item
    [window orderFront: nil];
    [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 1] byExtendingSelection: NO];
    snapshot = [source snapshot];
    [snapshot moveItemWithIdentifier: [NSNumber numberWithInt: 3] afterItemWithIdentifier: [NSNumber numberWithInt: 5]];
    [snapshot insertItemsWithIdentifiers: numbers(7, 1) beforeItemWithIdentifier: [NSNumber numberWithInt: 1]];
    [source applySnapshot: snapshot animatingDifferences: YES];
    CHECK([table numberOfRows] == 6);
    CHECK([table selectedRow] == 2);
    runFor(1);
    [source applySnapshot: [source snapshot] animatingDifferences: NO completion: ^{ completed++; }];
    runFor(0.5);
    CHECK(completed == 2);
    snapshot = [source snapshot];
    [snapshot deleteItemsWithIdentifiers: numbers(2, 1)];
    [source applySnapshot: snapshot animatingDifferences: NO];
    CHECK([table numberOfRows] == 5 && [table selectedRow] == -1);

    [source setSectionHeaderViewProvider: ^NSView *(NSTableView *view, NSInteger row, id section) {
        return [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    }];
    snapshot = [source snapshot];
    addItem(snapshot, 8);
    [source applySnapshot: snapshot animatingDifferences: NO];
    runFor(0.2);
    CHECK([table numberOfRows] == 8);
    CHECK([source rowForSectionIdentifier: @"A"] == 0 && [source rowForSectionIdentifier: @"B"] == 3);
    EXPECT([source sectionIdentifierForRow: 0], @"A");
    CHECK([source itemIdentifierForRow: 0] == nil);

    // one from the completion handler of another
    __block int inner = 0;
    snapshot = [source snapshot];
    addItem(snapshot, 20);
    [source applySnapshot: snapshot animatingDifferences: NO completion: ^{
        NSDiffableDataSourceSnapshot *next = [source snapshot];
        addItem(next, 21);
        dispatch_async(dispatch_get_main_queue(), ^{ [source applySnapshot: next animatingDifferences: NO completion: ^{ inner++; }]; });
    }];
    runFor(1.5);
    CHECK(inner == 1 && [table numberOfRows] == 10);

    // a big change: everything turned round, half of it gone
    snapshot = [[[NSDiffableDataSourceSnapshot alloc] init] autorelease];
    [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObject: @"A"]];
    [snapshot appendItemsWithIdentifiers: numbers(0, 5000)];
    [source setSectionHeaderViewProvider: nil];
    [source applySnapshot: snapshot animatingDifferences: NO];
    NSMutableArray *reversed = [NSMutableArray array];
    for (int i = 4998; i >= 0; i -= 2)
        [reversed addObject: [NSNumber numberWithInt: i]];
    snapshot = [[[NSDiffableDataSourceSnapshot alloc] init] autorelease];
    [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObject: @"A"]];
    [snapshot appendItemsWithIdentifiers: reversed];
    [source applySnapshot: snapshot animatingDifferences: NO];
    CHECK([table numberOfRows] == 2500);
    CHECK([[source itemIdentifierForRow: 0] intValue] == 4998 && [[source itemIdentifierForRow: 2499] intValue] == 0);
    [table setDataSource: nil];
    [source release];
    [window release];
}

// all snapshots of a data source may come from a background queue
static void testBackgroundQueue(void) {
    NSTableView *table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)];
    [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease]];
    NSTableViewDiffableDataSource *source = [[NSTableViewDiffableDataSource alloc]
        initWithTableView: table cellProvider: ^NSView *(NSTableView *view, NSTableColumn *column, NSInteger row, id identifier) {
            return [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 17)] autorelease];
        }];
    __block int completed = 0;
    dispatch_queue_t queue = dispatch_queue_create("snapshots", NULL);
    for (int i = 1; i <= 2; i++) {
        dispatch_async(queue, ^{
            NSAutoreleasePool *pool = [NSAutoreleasePool new];
            NSDiffableDataSourceSnapshot *snapshot = [[[NSDiffableDataSourceSnapshot alloc] init] autorelease];
            [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObject: @"A"]];
            [snapshot appendItemsWithIdentifiers: numbers(0, 10 * i)];
            [source applySnapshot: snapshot animatingDifferences: NO completion: ^{ completed++; }];
            [pool drain];
        });
    }
    for (int i = 0; i < 60 && completed < 2; i++)
        runFor(0.05);
    CHECK(completed == 2);
    CHECK([table numberOfRows] == 20);
    dispatch_release(queue);
    [table setDataSource: nil];
    [source release];
    [table release];
}

@interface PlainItem : NSCollectionViewItem
@end

@implementation PlainItem
- (void) loadView {
    [self setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease]];
}
@end

static void testCollection(void) {
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSCollectionViewFlowLayout *layout = [[[NSCollectionViewFlowLayout alloc] init] autorelease];
    [layout setItemSize: NSMakeSize(50, 40)];
    [view setCollectionViewLayout: layout];
    [view setSelectable: YES];
    [view registerClass: [PlainItem class] forItemWithIdentifier: @"item"];
    [scroll setDocumentView: view];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 300) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    [[window contentView] addSubview: scroll];
    NSCollectionViewDiffableDataSource *source = [[NSCollectionViewDiffableDataSource alloc]
        initWithCollectionView: view itemProvider: ^NSCollectionViewItem *(NSCollectionView *collection, NSIndexPath *path, id identifier) {
            return [collection makeItemWithIdentifier: @"item" forIndexPath: path];
        }];
    NSDiffableDataSourceSnapshot *snapshot = [[[NSDiffableDataSourceSnapshot alloc] init] autorelease];
    [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObjects: @"A", @"B", nil]];
    [snapshot appendItemsWithIdentifiers: numbers(1, 3) intoSectionWithIdentifier: @"A"];
    [snapshot appendItemsWithIdentifiers: numbers(4, 2) intoSectionWithIdentifier: @"B"];
    [source applySnapshot: snapshot animatingDifferences: YES];
    CHECK([view numberOfSections] == 2);
    [window orderFront: nil];
    [window layoutIfNeeded];
    runFor(0.5);
    [view setSelectionIndexPaths: [NSSet setWithObject: [NSIndexPath indexPathForItem: 1 inSection: 0]]];
    snapshot = [source snapshot];
    [snapshot moveItemWithIdentifier: [NSNumber numberWithInt: 2] afterItemWithIdentifier: [NSNumber numberWithInt: 4]];
    [source applySnapshot: snapshot animatingDifferences: YES];
    runFor(1);
    CHECK([[view selectionIndexPaths] isEqual: [NSSet setWithObject: [NSIndexPath indexPathForItem: 1 inSection: 1]]]);
    CHECK([view numberOfItemsInSection: 0] == 2 && [view numberOfItemsInSection: 1] == 3);
    [view setDataSource: nil];
    [source release];
    [window release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    if (NSClassFromString(@"NSTableViewDiffableDataSource") == Nil) {
        printf("SKIP: no diffable data sources\n");
        return 0;
    }
    testSnapshot();
    testTable();
    testCollection();
    testBackgroundQueue();
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
