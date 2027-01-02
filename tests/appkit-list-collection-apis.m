// Copyright (C) 2027 Lubos Dolezel
//
// Collection layouts describe their elements independently of view reuse.
// Snapshot changes keep identifiers attached to their views across moves.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface LayoutObserver : NSCollectionViewFlowLayout {
    @public
    NSArray *lastUpdates;
}
@end

@implementation LayoutObserver
- (void) prepareForCollectionViewUpdates: (NSArray *) updates {
    [lastUpdates release];
    lastUpdates = [updates copy];
    [super prepareForCollectionViewUpdates: updates];
}
- (void) dealloc {
    [lastUpdates release];
    [super dealloc];
}
@end

static void runFor(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static BOOL onDarling(void) {
    return access("/Volumes/SystemRoot", F_OK) == 0;
}

@interface DiffableItem : NSCollectionViewItem
@end
@implementation DiffableItem
- (void) loadView {
    [self setView: [[[NSView alloc] initWithFrame: NSZeroRect] autorelease]];
}
@end

@interface Prefetcher : NSObject <NSCollectionViewPrefetching>
@end
@implementation Prefetcher
- (void) collectionView: (NSCollectionView *) view prefetchItemsAtIndexPaths: (NSArray *) paths {}
- (void) collectionView: (NSCollectionView *) view cancelPrefetchingForItemsAtIndexPaths: (NSArray *) paths {}
@end

static void testLayout(void)
{
    NSIndexPath *first = [NSIndexPath indexPathForItem: 0 inSection: 0];
    NSIndexPath *second = [NSIndexPath indexPathForItem: 1 inSection: 0];
    NSSet *one = [NSSet setWithObject: first];
    NSSet *two = [NSSet setWithObject: second];
    NSCollectionViewLayoutInvalidationContext *context = [[[NSCollectionViewLayoutInvalidationContext alloc] init] autorelease];
    [context invalidateItemsAtIndexPaths: one];
    [context invalidateSupplementaryElementsOfKind: NSCollectionElementKindSectionHeader atIndexPaths: two];
    [context invalidateDecorationElementsOfKind: @"decoration" atIndexPaths: one];
    NSDictionary *saved = [context invalidatedSupplementaryIndexPaths];
    [context invalidateSupplementaryElementsOfKind: NSCollectionElementKindSectionHeader atIndexPaths: one];
    CHECK([[context invalidatedItemIndexPaths] isEqual: one]);
    CHECK([[saved objectForKey: NSCollectionElementKindSectionHeader] isEqual: two]);
    CHECK([[[context invalidatedSupplementaryIndexPaths] objectForKey: NSCollectionElementKindSectionHeader] count] == 2);
    CHECK([[[context invalidatedDecorationIndexPaths] objectForKey: @"decoration"] isEqual: one]);

    NSCollectionViewLayout *layout = [[[NSCollectionViewLayout alloc] init] autorelease];
    NSCollectionViewLayoutAttributes *attributes = [NSCollectionViewLayoutAttributes layoutAttributesForItemWithIndexPath: first];
    CHECK(![layout shouldInvalidateLayoutForPreferredLayoutAttributes: attributes withOriginalAttributes: attributes]);
    CHECK([layout invalidationContextForPreferredLayoutAttributes: attributes withOriginalAttributes: attributes] != nil);
    CHECK(NSEqualPoints([layout targetContentOffsetForProposedContentOffset: NSMakePoint(3.5, 1)
                                                     withScrollingVelocity: NSMakePoint(1, 0)], NSMakePoint(3.5, 1)));
    CHECK([layout initialLayoutAttributesForAppearingItemAtIndexPath: first] == nil);
    CHECK([layout finalLayoutAttributesForDisappearingItemAtIndexPath: first] == nil);
    CHECK([layout initialLayoutAttributesForAppearingSupplementaryElementOfKind: @"header" atIndexPath: first] == nil);
    CHECK([layout finalLayoutAttributesForDisappearingSupplementaryElementOfKind: @"header" atIndexPath: first] == nil);
    CHECK([layout initialLayoutAttributesForAppearingDecorationElementOfKind: @"decoration" atIndexPath: first] == nil);
    CHECK([layout finalLayoutAttributesForDisappearingDecorationElementOfKind: @"decoration" atIndexPath: first] == nil);
    CHECK([[layout indexPathsToInsertForSupplementaryViewOfKind: @"header"] count] == 0);
    CHECK([[layout indexPathsToDeleteForSupplementaryViewOfKind: @"header"] count] == 0);
    CHECK([[layout indexPathsToInsertForDecorationViewOfKind: @"decoration"] count] == 0);
    CHECK([[layout indexPathsToDeleteForDecorationViewOfKind: @"decoration"] count] == 0);
    [layout prepareForAnimatedBoundsChange: NSZeroRect];
    [layout finalizeAnimatedBoundsChange];
    [layout prepareForCollectionViewUpdates: [NSArray array]];
    [layout finalizeCollectionViewUpdates];
    [layout prepareForTransitionFromLayout: layout];
    [layout prepareForTransitionToLayout: layout];
    [layout finalizeLayoutTransition];

    NSCollectionViewGridLayout *grid = [[[NSCollectionViewGridLayout alloc] init] autorelease];
    [grid setMargins: NSEdgeInsetsMake(1, 2, 3, 4)];
    [grid setMinimumItemSize: NSMakeSize(16.5, 18)];
    [grid setMaximumItemSize: NSMakeSize(28, 22)];
    [grid setMaximumNumberOfRows: 4];
    [grid setMaximumNumberOfColumns: 3];
    [grid setMinimumInteritemSpacing: 0.5];
    [grid setMinimumLineSpacing: 2];
    [grid setBackgroundColors: [NSArray arrayWithObject: [NSColor redColor]]];
    CHECK([grid margins].right == 4);
    CHECK([grid minimumItemSize].width == 16.5 && [grid maximumItemSize].height == 22);
    CHECK([grid maximumNumberOfRows] == 4 && [grid maximumNumberOfColumns] == 3);
    CHECK([grid minimumInteritemSpacing] == 0.5 && [grid minimumLineSpacing] == 2);
    NSCollectionViewGridLayout *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: grid]];
    CHECK([[decoded backgroundColors] count] == 1 && [decoded maximumNumberOfColumns] == 3);

    NSCollectionViewTransitionLayout *transition = [[[NSCollectionViewTransitionLayout alloc]
        initWithCurrentLayout: layout nextLayout: grid] autorelease];
    CHECK([transition currentLayout] == layout && [transition nextLayout] == grid);
    [transition setTransitionProgress: 0.25];
    [transition updateValue: 1.5 forAnimatedKey: @"alpha"];
    CHECK([transition transitionProgress] == 0.25);
    // The value set last, as documented. Real macOS answers 0 here (observed on 10.14.4, 26.7.3 and 27.3); only the documented
    // value counts in Darling.
    CGFloat value = [transition valueForAnimatedKey: @"alpha"];
    CHECK(value == 1.5 || (!onDarling() && value == 0));
    CHECK([[transition layoutAttributesForElementsInRect: NSZeroRect] count] == 0);
}

#if __BLOCKS__
static void testCollection(void)
{
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: [scroll bounds]] autorelease];
    [scroll setDocumentView: view];
    LayoutObserver *layout = [[[LayoutObserver alloc] init] autorelease];
    [layout setHeaderReferenceSize: NSMakeSize(40, 10)];
    [view setCollectionViewLayout: layout];
    Prefetcher *prefetcher = [[[Prefetcher alloc] init] autorelease];
    [view setPrefetchDataSource: prefetcher];
    CHECK([view prefetchDataSource] == prefetcher);
    [view setPrefetchDataSource: nil];
    [view registerClass: [DiffableItem class] forItemWithIdentifier: @"cell"];
    [view registerClass: [NSView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"header"];
    NSCollectionViewDiffableDataSource *source = [[[NSCollectionViewDiffableDataSource alloc]
        initWithCollectionView: view itemProvider: ^NSCollectionViewItem *(NSCollectionView *collection, NSIndexPath *path, id identifier) {
            NSCollectionViewItem *item = [collection makeItemWithIdentifier: @"cell" forIndexPath: path];
            if (![item isViewLoaded])
                [item setView: [[[NSView alloc] initWithFrame: NSZeroRect] autorelease]];
            [item setRepresentedObject: identifier];
            return item;
        }] autorelease];
    [source setSupplementaryViewProvider: ^NSView *(NSCollectionView *collection,
            NSCollectionViewSupplementaryElementKind kind, NSIndexPath *path) {
        return [collection makeSupplementaryViewOfKind: kind withIdentifier: @"header" forIndexPath: path];
    }];
    CHECK([source supplementaryViewProvider] != nil);
    NSDiffableDataSourceSnapshot *snapshot = [source snapshot];
    [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObject: @"group"]];
    [snapshot appendItemsWithIdentifiers: [NSArray arrayWithObjects: @"a", @"b", @"c", nil]];
    [source applySnapshot: snapshot animatingDifferences: NO];
    NSIndexPath *first = [NSIndexPath indexPathForItem: 0 inSection: 0];
    CHECK([[source itemIdentifierForIndexPath: first] isEqual: @"a"]);
    CHECK([source indexPathForItemIdentifier: @"missing"] == nil);
    [view layoutSubtreeIfNeeded];
    CHECK([view layoutAttributesForSupplementaryElementOfKind: NSCollectionElementKindSectionHeader atIndexPath: first] != nil);
    CHECK([view supplementaryViewForElementKind: @"missing" atIndexPath: first] == nil);
    CHECK([[view indexPathsForVisibleSupplementaryElementsOfKind: @"missing"] count] == 0);
    CHECK([[view visibleSupplementaryViewsOfKind: @"missing"] count] == 0);
    CHECK([view draggingImageForItemsAtIndexPaths: [NSSet set] withEvent: nil offset: NULL] != nil);
    CHECK([view draggingImageForItemsAtIndexes: [NSIndexSet indexSet] withEvent: nil offset: NULL] != nil);

    [snapshot moveItemWithIdentifier: @"c" beforeItemWithIdentifier: @"a"];
    __block NSUInteger completed = 0;
    [source applySnapshot: snapshot animatingDifferences: YES];
    runFor(0.5);
    [source applySnapshot: [source snapshot] animatingDifferences: NO completion: ^{ completed++; }];
    runFor(0.2);
    CHECK(completed == 1);
    CHECK([layout->lastUpdates count] == 1); // the layout hears nothing of it on macOS 27.3
    NSCollectionViewUpdateItem *update = [layout->lastUpdates firstObject];
    CHECK([update updateAction] == NSCollectionUpdateActionMove);
    CHECK([[update indexPathBeforeUpdate] item] == 2 && [[update indexPathAfterUpdate] item] == 0);
    CHECK([[source indexPathForItemIdentifier: @"a"] item] == 1);

    [layout collapseSectionAtIndex: 0];
    CHECK([layout sectionAtIndexIsCollapsed: 0]);
    [layout expandSectionAtIndex: 0];
    [view performBatchUpdates: ^{
        [view insertItemsAtIndexPaths: [NSSet set]];
        [view deleteItemsAtIndexPaths: [NSSet set]];
        [view reloadItemsAtIndexPaths: [NSSet setWithObject: first]];
        [view insertSections: [NSIndexSet indexSet]];
        [view deleteSections: [NSIndexSet indexSet]];
        [view reloadSections: [NSIndexSet indexSetWithIndex: 0]];
        [view moveItemAtIndexPath: first toIndexPath: first];
        [view moveSection: 0 toSection: 0];
    } completionHandler: ^(BOOL finished) { CHECK(finished); completed++; }];
    runFor(1);
    CHECK(completed == 2);
}

static void testTable(void)
{
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 180, 90)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"main"] autorelease];
    [table addTableColumn: column];
    NSTableViewDiffableDataSource *source = [[[NSTableViewDiffableDataSource alloc]
        initWithTableView: table cellProvider: ^NSView *(NSTableView *view, NSTableColumn *c, NSInteger row, id identifier) {
            NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
            [field setStringValue: identifier];
            return field;
        }] autorelease];
    [source setRowViewProvider: ^NSTableRowView *(NSTableView *view, NSInteger row, id identifier) {
        return [[[NSTableRowView alloc] initWithFrame: NSZeroRect] autorelease];
    }];
    [source setSectionHeaderViewProvider: ^NSView *(NSTableView *view, NSInteger row, id identifier) {
        return [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    }];
    CHECK([source rowViewProvider] != nil && [source sectionHeaderViewProvider] != nil);
    [source setDefaultRowAnimation: NSTableViewAnimationSlideUp];
    CHECK([source defaultRowAnimation] == NSTableViewAnimationSlideUp);
    NSDiffableDataSourceSnapshot *snapshot = [source snapshot];
    [snapshot appendSectionsWithIdentifiers: [NSArray arrayWithObject: @"group"]];
    [snapshot appendItemsWithIdentifiers: [NSArray arrayWithObjects: @"a", @"b", @"c", nil]];
    [source applySnapshot: snapshot animatingDifferences: NO];
    [table layoutSubtreeIfNeeded];
    CHECK([[source sectionIdentifierForRow: [source rowForSectionIdentifier: @"group"]] isEqual: @"group"]);
    CHECK([[source itemIdentifierForRow: [source rowForItemIdentifier: @"c"]] isEqual: @"c"]);
    CHECK([source itemIdentifierForRow: [table numberOfRows]] == nil && [source rowForItemIdentifier: @"missing"] == NSNotFound);

    NSInteger before = [source rowForItemIdentifier: @"b"];
    [snapshot moveItemWithIdentifier: @"b" beforeItemWithIdentifier: @"a"];
    __block NSUInteger completed = 0;
    [source applySnapshot: snapshot animatingDifferences: NO completion: ^{ completed++; }];
    runFor(0.2);
    CHECK(completed == 1 && [source rowForItemIdentifier: @"b"] == before - 1);

    NSIndexSet *hidden = [NSIndexSet indexSetWithIndex: 1];
    [table hideRowsAtIndexes: hidden withAnimation: NSTableViewAnimationEffectNone];
    CHECK([[table hiddenRowIndexes] isEqual: hidden]);
    CHECK(NSHeight([table rectOfRow: 1]) == 0);
    [table unhideRowsAtIndexes: hidden withAnimation: NSTableViewAnimationEffectNone];
    CHECK([[table hiddenRowIndexes] count] == 0 && NSHeight([table rectOfRow: 1]) > 0);
    CHECK([[table registeredNibsByIdentifier] count] == 0);
    [table setFocusedColumn: 0];
    CHECK([table focusedColumn] == 0);
    NSCell *focusCell = [[[NSCell alloc] initTextCell: @""] autorelease];
    CHECK(![table shouldFocusCell: focusCell atColumn: -1 row: 0]);
    CHECK([table canDragRowsWithIndexes: [NSIndexSet indexSetWithIndex: 0] atPoint: NSZeroPoint]);
    NSTextView *text = [[[NSTextView alloc] initWithFrame: NSZeroRect] autorelease];
    CHECK([table textShouldBeginEditing: text] && [table textShouldEndEditing: text]);
    NSTableRowView *row = [[[NSTableRowView alloc] initWithFrame: NSZeroRect] autorelease];
    [table didAddRowView: row forRow: 0];
    [table didRemoveRowView: row forRow: 0];
}
#endif

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    testLayout();
#if __BLOCKS__
    if (NSClassFromString(@"NSTableViewDiffableDataSource") != Nil) {
        testCollection();
        testTable();
    }
#endif
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
