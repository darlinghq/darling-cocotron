// CFLAGS: -framework Foundation -framework AppKit
//
// NSCollectionView tells its delegate when an item is about to be shown
// (-collectionView:willDisplayItem:forRepresentedObjectAtIndexPath:) and when it is no longer shown
// (-collectionView:didEndDisplayingItem:forRepresentedObjectAtIndexPath:), once each. The delegate here does what
// Preview does with its thumbnails: registering an index path twice is a failure.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

@interface Item : NSCollectionViewItem {
@public
    BOOL shownBefore;
}
@end
@implementation Item
- (void) loadView {
    self.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
}
@end

@interface Source : NSObject <NSCollectionViewDataSource> {
@public
    NSInteger count;
    NSMutableDictionary *registered; // the delegate's
    NSUInteger tooEarly, beyond;
    BOOL reloadOnce, layOutOnce;
}
@end
@implementation Source
- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section {
    return count;
}
- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    if (path.item >= count)
        beyond++;
    NSCollectionViewItem *item = [view makeItemWithIdentifier: @"item" forIndexPath: path];
    // Handed out again only after its didEndDisplaying
    if ([[registered allKeysForObject: item] count] > 0)
        tooEarly++;
    if (reloadOnce) {
        reloadOnce = NO;
        [view reloadData];
    }
    if (layOutOnce) {
        layOutOnce = NO;
        [view setNeedsLayout: YES];
        [view layoutSubtreeIfNeeded];
    }
    return item;
}
@end

static Source *source; // of the view under test

typedef enum { Nothing, ReloadInWill, ReloadInDidEnd, LayOutInWill, LayOutInDidEnd } Reentry;

@interface Delegate : NSObject <NSCollectionViewDelegate> {
@public
    NSMutableDictionary *registered; // index path -> item
    NSUInteger wills, ends, twice, unknown, added;
    Reentry reentry;                 // done once, then reset
}
@end
@implementation Delegate
- (instancetype) init {
    if ((self = [super init]) != nil)
        registered = [[NSMutableDictionary alloc] init];
    return self;
}
- (void) dealloc {
    [registered release];
    [super dealloc];
}
- (void) reenter: (NSCollectionView *) view item: (NSCollectionViewItem *) item {
    Reentry what = reentry;
    reentry = Nothing;
    [view visibleItems];
    [view indexPathForItem: item];
    if (what == LayOutInWill || what == LayOutInDidEnd) {
        [view setNeedsLayout: YES];
        [view layoutSubtreeIfNeeded];
    } else
        [view reloadData];
}
- (void) collectionView: (NSCollectionView *) view willDisplayItem: (NSCollectionViewItem *) item
    forRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    wills++;
    // A new item's view is not in the content yet
    if (!((Item *) item)->shownBefore && [item.view superview] == view)
        added++;
    ((Item *) item)->shownBefore = YES;
    if ([registered objectForKey: path] != nil)
        twice++;
    [registered setObject: item forKey: path];
    if (reentry == ReloadInWill || reentry == LayOutInWill)
        [self reenter: view item: item];
}
- (void) collectionView: (NSCollectionView *) view didEndDisplayingItem: (NSCollectionViewItem *) item
    forRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    ends++;
    if ([registered objectForKey: path] != item)
        unknown++;
    [registered removeObjectForKey: path];
    if (reentry == ReloadInDidEnd || reentry == LayOutInDidEnd)
        [self reenter: view item: item];
}
@end

// Has neither method
@interface SilentDelegate : NSObject <NSCollectionViewDelegate>
@end
@implementation SilentDelegate
@end

static void layOut(NSCollectionView *view)
{
    for (int i = 0; i < 3; i++)
        [view layoutSubtreeIfNeeded];
}

static void scrollTo(NSCollectionView *view, NSInteger item)
{
    [view scrollToItemsAtIndexPaths: [NSSet setWithObject: [NSIndexPath indexPathForItem: item inSection: 0]]
                     scrollPosition: NSCollectionViewScrollPositionTop];
    layOut(view);
}

// What the delegate has registered is what the view shows
static void checkShown(NSCollectionView *view, Delegate *delegate, const char *when)
{
    NSSet *shown = [view indexPathsForVisibleItems];
    NSUInteger wanted = [[view.collectionViewLayout layoutAttributesForElementsInRect: [view visibleRect]] count];
    BOOL same = [shown count] > 0 && [shown count] == wanted && [shown isEqualToSet: [NSSet setWithArray: [delegate->registered allKeys]]];
    for (NSIndexPath *path in delegate->registered)
        same = same && [delegate->registered objectForKey: path] == [view itemAtIndexPath: path];
    expect(same, "%s: registered paths match the shown items (%lu and %lu of %lu)", when,
           (unsigned long) [delegate->registered count], (unsigned long) [shown count], (unsigned long) wanted);
    expect(source->tooEarly == 0 && source->beyond == 0 && delegate->added == 0,
           "%s: %lu handed out early, %lu beyond the count, %lu added before willDisplay", when,
           (unsigned long) source->tooEarly, (unsigned long) source->beyond, (unsigned long) delegate->added);
    expect(delegate->twice == 0 && delegate->unknown == 0, "%s: %lu registered twice, %lu unknown ends", when,
           (unsigned long) delegate->twice, (unsigned long) delegate->unknown);
    expect(delegate->wills - delegate->ends == [shown count], "%s: %lu willDisplay, %lu didEndDisplaying", when,
           (unsigned long) delegate->wills, (unsigned long) delegate->ends);
}

static NSCollectionView *makeView(id<NSCollectionViewDelegate> delegate)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 250)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 250)] autorelease];
    NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 200, 250)] autorelease];
    NSCollectionViewFlowLayout *layout = [[[NSCollectionViewFlowLayout alloc] init] autorelease];
    layout.itemSize = NSMakeSize(200, 100);
    layout.minimumLineSpacing = 0;
    view.collectionViewLayout = layout;
    [view registerClass: [Item class] forItemWithIdentifier: @"item"];
    source = [[Source alloc] init];
    source->count = 40;
    if ([delegate isKindOfClass: [Delegate class]])
        source->registered = ((Delegate *) delegate)->registered;
    view.dataSource = source;
    view.delegate = delegate;
    scroll.documentView = view;
    [window.contentView addSubview: scroll];
    [view reloadData];
    layOut(view);
    return view;
}

int main(void)
{
    alarm(60);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    Delegate *delegate = [[Delegate alloc] init];
    NSCollectionView *view = makeView(delegate);
    checkShown(view, delegate, "first layout");

    NSUInteger wills = delegate->wills, ends = delegate->ends;
    [view setNeedsLayout: YES];
    layOut(view);
    expect(delegate->wills == wills && delegate->ends == ends, "items that stay get neither call");

    scrollTo(view, 30);
    checkShown(view, delegate, "scrolled down");
    expect(delegate->ends > ends, "items that left were told");
    scrollTo(view, 0);
    checkShown(view, delegate, "scrolled back");

    [view reloadData];
    expect([delegate->registered count] == 0, "reloadData ends every item at once");
    layOut(view);
    checkShown(view, delegate, "reloaded");

    NSCollectionViewFlowLayout *other = [[[NSCollectionViewFlowLayout alloc] init] autorelease];
    other.itemSize = NSMakeSize(200, 50);
    other.minimumLineSpacing = 0;
    view.collectionViewLayout = other;
    layOut(view);
    checkShown(view, delegate, "new layout");

    delegate->reentry = ReloadInDidEnd;
    scrollTo(view, 30);
    expect(delegate->reentry == Nothing, "reloaded from didEndDisplaying");
    checkShown(view, delegate, "reload in didEndDisplaying");

    delegate->reentry = ReloadInWill;
    scrollTo(view, 0);
    expect(delegate->reentry == Nothing, "reloaded from willDisplay");
    checkShown(view, delegate, "reload in willDisplay");

    delegate->reentry = LayOutInWill;
    scrollTo(view, 30);
    checkShown(view, delegate, "layout in willDisplay");

    scrollTo(view, 0);
    source->reloadOnce = YES;
    scrollTo(view, 30);
    expect(!source->reloadOnce, "reloaded from the data source");
    checkShown(view, delegate, "reload in the data source");

    scrollTo(view, 0);
    source->layOutOnce = YES;
    scrollTo(view, 30);
    expect(!source->layOutOnce, "laid out from the data source");
    checkShown(view, delegate, "layout in the data source");

    scrollTo(view, 0);
    source->count = 2;
    delegate->reentry = LayOutInDidEnd;
    [view reloadData];
    expect(delegate->reentry == Nothing, "laid out from didEndDisplaying");
    layOut(view);
    checkShown(view, delegate, "layout in didEndDisplaying with a smaller count");

    NSCollectionView *silent = makeView([[SilentDelegate alloc] init]);
    scrollTo(silent, 30);
    [silent reloadData];
    layOut(silent);
    expect([[silent visibleItems] count] > 0, "a delegate without the methods");

    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    [pool release];
    return failures != 0;
}
