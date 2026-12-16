/*
 * Guest test: -[NSCollectionViewItem prepareForReuse] resets selected,
 * highlightState, and representedObject (firing KVO), both directly and when
 * NSCollectionView dequeues a reused item.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
static int g_checks;

#define CHECK(cond, fmt, ...) do { \
    g_checks++; \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: " fmt "\n", __LINE__, ##__VA_ARGS__); \
        g_failures++; \
    } \
} while (0)

@interface ReuseTestItem : NSCollectionViewItem
@end

@implementation ReuseTestItem

- (void)loadView {
    [self setView:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease]];
}

@end

@interface RepObserver : NSObject {
@public
    int kvoCount;
    int selectedKvoCount;
    int highlightKvoCount;
    id lastNew;
}
@end

@implementation RepObserver

- (void)dealloc {
    [lastNew release];
    [super dealloc];
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context {
    if ([keyPath isEqualToString:@"representedObject"]) {
        kvoCount++;
        [lastNew release];
        lastNew = [[change objectForKey:NSKeyValueChangeNewKey] retain];
    } else if ([keyPath isEqualToString:@"selected"]) {
        selectedKvoCount++;
    } else if ([keyPath isEqualToString:@"highlightState"]) {
        highlightKvoCount++;
    }
}

@end

@interface ReuseSource : NSObject <NSCollectionViewDataSource> {
@public
    NSCollectionViewItem *watchPtr;
    BOOL reusedWatchPtr;
    BOOL reusedWasSelected;
    NSCollectionViewItemHighlightState reusedHighlight;
    id reusedRepObj;
}
@end

@implementation ReuseSource

- (void)dealloc {
    [reusedRepObj release];
    [super dealloc];
}

- (NSInteger)collectionView:(NSCollectionView *)collectionView
     numberOfItemsInSection:(NSInteger)section {
    return 40;
}

- (NSCollectionViewItem *)collectionView:(NSCollectionView *)collectionView
     itemForRepresentedObjectAtIndexPath:(NSIndexPath *)indexPath {
    NSCollectionViewItem *item = [collectionView makeItemWithIdentifier:@"item" forIndexPath:indexPath];
    if (watchPtr != nil && item == watchPtr) {
        reusedWatchPtr = YES;
        reusedWasSelected = [item isSelected];
        reusedHighlight = [item highlightState];
        [reusedRepObj release];
        reusedRepObj = [[item representedObject] retain];
    }
    return item;
}

@end

static void testDirectPrepareForReuse(void) {
    ReuseTestItem *item = [[ReuseTestItem alloc] init];
    RepObserver *obs = [[RepObserver alloc] init];

    [item addObserver:obs
           forKeyPath:@"representedObject"
              options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
              context:NULL];
    [item addObserver:obs
           forKeyPath:@"selected"
              options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
              context:NULL];
    [item addObserver:obs
           forKeyPath:@"highlightState"
              options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
              context:NULL];

    [item setSelected:YES];
    [item setHighlightState:NSCollectionViewItemHighlightForSelection];
    [item setRepresentedObject:@"alpha"];
    obs->kvoCount = 0;
    obs->selectedKvoCount = 0;
    obs->highlightKvoCount = 0;

    [item prepareForReuse];

    CHECK(![item isSelected], "direct: selected stayed YES");
    CHECK([item highlightState] == NSCollectionViewItemHighlightNone,
          "direct: highlightState=%ld want 0", (long)[item highlightState]);
    CHECK([item representedObject] == nil, "direct: representedObject not cleared");
    CHECK(obs->kvoCount >= 1, "direct: KVO did not fire for representedObject (count=%d)", obs->kvoCount);
    CHECK(obs->selectedKvoCount >= 1, "direct: KVO did not fire for selected (count=%d)", obs->selectedKvoCount);
    CHECK(obs->highlightKvoCount >= 1, "direct: KVO did not fire for highlightState (count=%d)", obs->highlightKvoCount);
    CHECK(obs->lastNew == nil || obs->lastNew == [NSNull null],
          "direct: KVO new value not nil/NSNull");

    [item removeObserver:obs forKeyPath:@"representedObject"];
    [item removeObserver:obs forKeyPath:@"selected"];
    [item removeObserver:obs forKeyPath:@"highlightState"];
    [obs release];
    [item release];
}

static void testCollectionViewReusePath(void) {
    NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 220, 120)
                                                styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    [win setReleasedWhenClosed:NO];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 120)];
    NSCollectionView *cv = [[NSCollectionView alloc] initWithFrame:[scroll bounds]];
    NSCollectionViewFlowLayout *layout = [[NSCollectionViewFlowLayout alloc] init];
    [layout setItemSize:NSMakeSize(200, 100)];
    [layout setMinimumLineSpacing:0];
    [cv setCollectionViewLayout:layout];
    [cv registerClass:[ReuseTestItem class] forItemWithIdentifier:@"item"];

    ReuseSource *src = [[ReuseSource alloc] init];
    [cv setDataSource:src];
    [scroll setDocumentView:cv];
    [[win contentView] addSubview:scroll];

    [cv reloadData];
    [cv layoutSubtreeIfNeeded];

    NSCollectionViewItem *first = [cv itemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    CHECK(first != nil, "reuse: missing initial item 0");
    if (first != nil) {
        [first setSelected:YES];
        [first setHighlightState:NSCollectionViewItemHighlightForSelection];
        [first setRepresentedObject:@"stale"];
        src->watchPtr = first;

        NSIndexPath *far = [NSIndexPath indexPathForItem:30 inSection:0];
        [cv scrollToItemsAtIndexPaths:[NSSet setWithObject:far]
                       scrollPosition:NSCollectionViewScrollPositionTop];
        [cv layoutSubtreeIfNeeded];

        CHECK(src->reusedWatchPtr, "reuse: initial item 0 was not dequeued for reuse");
        if (src->reusedWatchPtr) {
            CHECK(!src->reusedWasSelected, "reuse: dequeued item remained selected");
            CHECK(src->reusedHighlight == NSCollectionViewItemHighlightNone,
                  "reuse: dequeued highlightState=%ld want 0", (long)src->reusedHighlight);
            CHECK(src->reusedRepObj == nil, "reuse: dequeued representedObject not nil");
        }
    }

    [win close];
    [win release];
    [scroll release];
    [cv release];
    [layout release];
    [src release];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    testDirectPrepareForReuse();
    testCollectionViewReusePath();

    if (g_failures == 0) {
        printf("ALL PASSED (%d checks)\n", g_checks);
    } else {
        printf("FAILED %d of %d checks\n", g_failures, g_checks);
    }
    [pool release];
    return g_failures ? 1 : 0;
}
