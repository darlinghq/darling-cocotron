// Copyright (C) 2027 Lubos Dolezel
//
// Updates of a collection view and collapsed sections of a flow layout. Observed on macOS 10.14.4 and 26.7.3.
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

@interface PlainItem : NSCollectionViewItem
@end

@implementation PlainItem
- (void) loadView {
    [self setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease]];
}
@end

@interface SectionSource : NSObject <NSCollectionViewDataSource> {
  @public
    NSInteger counts[2];
}
@end

@implementation SectionSource
- (NSInteger) numberOfSectionsInCollectionView: (NSCollectionView *) view {
    return 2;
}

- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section {
    return counts[section];
}

- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    return [view makeItemWithIdentifier: @"item" forIndexPath: path];
}

- (NSView *) collectionView: (NSCollectionView *) view viewForSupplementaryElementOfKind: (NSString *) kind atIndexPath: (NSIndexPath *) path {
    return [view makeSupplementaryViewOfKind: kind withIdentifier: @"header" forIndexPath: path];
}
@end

static NSIndexPath *at(NSInteger item, NSInteger section) {
    return [NSIndexPath indexPathForItem: item inSection: section];
}

static void runFor(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 300) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSCollectionViewFlowLayout *layout = [[[NSCollectionViewFlowLayout alloc] init] autorelease];
    [layout setItemSize: NSMakeSize(60, 40)];
    [layout setMinimumInteritemSpacing: 5];
    [layout setMinimumLineSpacing: 6];
    [layout setHeaderReferenceSize: NSMakeSize(0, 20)];
    SectionSource *source = [[SectionSource alloc] init];
    source->counts[0] = 10;
    source->counts[1] = 3;
    [scroll setDocumentView: view];
    [view setCollectionViewLayout: layout];
    [view setSelectable: YES];
    [view setAllowsMultipleSelection: YES];
    [view registerClass: [PlainItem class] forItemWithIdentifier: @"item"];
    [view registerClass: [NSView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"header"];
    [view setDataSource: source];
    [[window contentView] addSubview: scroll];
    [view reloadData];
    [window layoutIfNeeded];
    runFor(0.2);

    // a collapsed section has one line, its items overlap
    CGFloat height = [layout collectionViewContentSize].height;
    [layout collapseSectionAtIndex: 0];
    [window layoutIfNeeded];
    runFor(0.5);
    CHECK([layout sectionAtIndexIsCollapsed: 0]);
    CHECK([layout collectionViewContentSize].height == 120);
    CGFloat y = NSMinY([[layout layoutAttributesForItemAtIndexPath: at(0, 0)] frame]);
    CGFloat step = NSMinX([[layout layoutAttributesForItemAtIndexPath: at(1, 0)] frame]);
    CHECK(step > 0 && step < 60);
    CHECK(NSMinY([[layout layoutAttributesForItemAtIndexPath: at(9, 0)] frame]) == y);
    CHECK(NSMinX([[layout layoutAttributesForItemAtIndexPath: at(9, 0)] frame]) == 9 * step);
    [layout expandSectionAtIndex: 0];
    [window layoutIfNeeded];
    runFor(0.5);
    CHECK([layout collectionViewContentSize].height == height);

    // the header that the sender is in tells the section
    [view toggleSectionCollapse: [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease]];
    CHECK(![layout sectionAtIndexIsCollapsed: 0] && ![layout sectionAtIndexIsCollapsed: 1]);
    NSView *header = [view supplementaryViewForElementKind: NSCollectionElementKindSectionHeader atIndexPath: at(0, 1)];
    NSButton *button = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
    CHECK(header != nil);
    [header addSubview: button];
    [view toggleSectionCollapse: button];
    CHECK(![layout sectionAtIndexIsCollapsed: 0] && [layout sectionAtIndexIsCollapsed: 1]);
    [view toggleSectionCollapse: button];
    CHECK(![layout sectionAtIndexIsCollapsed: 1]);
    [window layoutIfNeeded];
    runFor(0.5);

    // an invalidated item keeps its view
    NSCollectionViewItem *second = [view itemAtIndexPath: at(2, 0)];
    NSCollectionViewFlowLayoutInvalidationContext *context = [[[NSCollectionViewFlowLayoutInvalidationContext alloc] init] autorelease];
    [context invalidateItemsAtIndexPaths: [NSSet setWithObject: at(2, 0)]];
    [layout invalidateLayoutWithContext: context];
    [window layoutIfNeeded];
    CHECK(second != nil && [view itemAtIndexPath: at(2, 0)] == second);

#if __BLOCKS__
    // the paths of deletions and reloads count the items from before the updates, a reloaded item loses its selection
    [view setSelectionIndexPaths: [NSSet setWithObjects: at(2, 0), at(1, 1), nil]];
    NSCollectionViewItem *third = [view itemAtIndexPath: at(3, 0)];
    __block int finished = 0;
    [view performBatchUpdates: ^{
        [view insertItemsAtIndexPaths: [NSSet setWithObject: at(0, 0)]];
        [view reloadItemsAtIndexPaths: [NSSet setWithObject: at(2, 0)]];
        [view deleteItemsAtIndexPaths: [NSSet setWithObject: at(5, 0)]];
    } completionHandler: ^(BOOL done) { finished += done ? 1 : 100; }];
    runFor(1);
    CHECK(finished == 1);
    CHECK([view itemAtIndexPath: at(4, 0)] == third);
    CHECK([[view selectionIndexPaths] isEqual: [NSSet setWithObject: at(1, 1)]]);

    // updates within updates are one change; the handlers run in the order in which the calls began
    NSMutableString *order = [NSMutableString string];
    [view performBatchUpdates: ^{
        [view performBatchUpdates: ^{ [order appendString: @"inner "]; }
                completionHandler: ^(BOOL done) { [order appendString: @"inner-done "]; }];
        [order appendString: @"outer "];
    } completionHandler: ^(BOOL done) { [order appendString: @"outer-done "]; }];
    runFor(1);
    EXPECT(order, @"inner outer outer-done inner-done ");
    [view performBatchUpdates: nil completionHandler: ^(BOOL done) { finished++; }];
    runFor(0.5);
    CHECK(finished == 2);
#endif

    // one change outside of a batch
    source->counts[1] = 4;
    [view insertItemsAtIndexPaths: [NSSet setWithObject: at(0, 1)]];
    CHECK([view numberOfItemsInSection: 1] == 4);
    runFor(0.5);
    CHECK([[view selectionIndexPaths] containsObject: at(2, 1)]);
    [view setDataSource: nil];
    [window release];
    [source release];
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
