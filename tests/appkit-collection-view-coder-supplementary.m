// CFLAGS: -framework Foundation -framework AppKit
//
// Regression test for NSCollectionView keyed unarchiving (initWithCoder:) and
// supplementary view registration, creation, rendering, reuse/recycling on
// scroll, layout switch, reloadData, and cleanup on dealloc.

#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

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

@interface CoderStandInLayout : NSCollectionViewLayout @end
@implementation CoderStandInLayout @end

@interface CollectionViewStandIn : NSObject <NSCoding> {
@public
    id layout;
    NSString *layoutKey;
    id backgroundColors;
    BOOL hasSelectable, selectable, hasMultiple, allowsMultiple, hasEmpty, allowsEmpty;
    NSSize minItemSize, maxItemSize;
    NSInteger maxRows, maxCols;
    id itemPrototype;
}
@end

@implementation CollectionViewStandIn
- (void) dealloc {
    [layout release];
    [layoutKey release];
    [backgroundColors release];
    [itemPrototype release];
    [super dealloc];
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeRect: NSMakeRect(0, 0, 200, 100) forKey: @"NSFrame"];
    if (layout != nil && layoutKey != nil)
        [coder encodeObject: layout forKey: layoutKey];
    if (backgroundColors != nil)
        [coder encodeObject: backgroundColors forKey: @"NSBackgroundColors"];
    if (hasSelectable)
        [coder encodeBool: selectable forKey: @"NSSelectable"];
    if (hasMultiple)
        [coder encodeBool: allowsMultiple forKey: @"NSAllowsMultipleSelection"];
    if (hasEmpty)
        [coder encodeBool: allowsEmpty forKey: @"NSAllowsEmptySelection"];
    if (!NSEqualSizes(minItemSize, NSZeroSize))
        [coder encodeSize: minItemSize forKey: @"NSMinItemSize"];
    if (!NSEqualSizes(maxItemSize, NSZeroSize))
        [coder encodeSize: maxItemSize forKey: @"NSMaxItemSize"];
    if (maxRows != 0)
        [coder encodeInteger: maxRows forKey: @"NSMaxNumberOfRows"];
    if (maxCols != 0)
        [coder encodeInteger: maxCols forKey: @"NSMaxNumberOfColumns"];
    if (itemPrototype != nil)
        [coder encodeObject: itemPrototype forKey: @"NSItemPrototype"];
}
- (instancetype) initWithCoder: (NSCoder *) coder { return [super init]; }
@end

static NSCollectionView *unarchiveStandIn(CollectionViewStandIn *standIn)
{
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver setClassName: @"NSCollectionView" forClass: [CollectionViewStandIn class]];
    [archiver encodeObject: standIn forKey: @"root"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    return [unarchiver decodeObjectForKey: @"root"];
}

static void test_keyed_unarchiving(void)
{
    CoderStandInLayout *customLayout = [[[CoderStandInLayout alloc] init] autorelease];
    NSCollectionViewItem *proto = [[[NSCollectionViewItem alloc] init] autorelease];
    NSArray *colors = [NSArray arrayWithObject: [NSColor redColor]];

    CollectionViewStandIn *s1 = [[[CollectionViewStandIn alloc] init] autorelease];
    s1->layout = [customLayout retain]; s1->layoutKey = [@"NSCollectionViewLayout" retain];
    s1->backgroundColors = [colors retain];
    s1->hasSelectable = YES; s1->selectable = YES;
    s1->hasMultiple = YES; s1->allowsMultiple = YES;
    s1->hasEmpty = YES; s1->allowsEmpty = NO;
    s1->minItemSize = NSMakeSize(20, 30); s1->maxItemSize = NSMakeSize(80, 90);
    s1->maxRows = 4; s1->maxCols = 5; s1->itemPrototype = [proto retain];
    NSCollectionView *cv1 = unarchiveStandIn(s1);
    expect([cv1 isKindOfClass: [NSCollectionView class]], "unarchived NSCollectionView instance");
    expect([cv1.collectionViewLayout isKindOfClass: [CoderStandInLayout class]] && [cv1.collectionViewLayout collectionView] == cv1,
           "initWithCoder: decodes NSCollectionViewLayout and attaches collectionView");
    expect([[cv1 backgroundColors] isEqual: colors], "initWithCoder: decodes NSBackgroundColors");
    expect([cv1 isSelectable] == YES && [cv1 allowsMultipleSelection] == YES && [cv1 allowsEmptySelection] == NO,
           "initWithCoder: decodes selection flags");
    expect(NSEqualSizes([cv1 minItemSize], NSMakeSize(20, 30)) && NSEqualSizes([cv1 maxItemSize], NSMakeSize(80, 90)),
           "initWithCoder: decodes min/max item sizes");
    expect([cv1 maxNumberOfRows] == 4 && [cv1 maxNumberOfColumns] == 5 && [cv1 itemPrototype] != nil,
           "initWithCoder: decodes max rows/cols and NSItemPrototype");

    CollectionViewStandIn *s2 = [[[CollectionViewStandIn alloc] init] autorelease];
    NSCollectionView *cv2 = unarchiveStandIn(s2);
    expect([cv2.collectionViewLayout isKindOfClass: [NSCollectionViewFlowLayout class]] &&
           [cv2 allowsEmptySelection] == YES && [cv2 isSelectable] == NO,
           "initWithCoder: defaults layout to FlowLayout, allowsEmptySelection=YES, selectable=NO");

    CollectionViewStandIn *s3 = [[[CollectionViewStandIn alloc] init] autorelease];
    s3->layout = [customLayout retain]; s3->layoutKey = [@"UICollectionViewLayout" retain];
    s3->hasEmpty = YES; s3->allowsEmpty = YES;
    NSCollectionView *cv3 = unarchiveStandIn(s3);
    expect([cv3.collectionViewLayout isKindOfClass: [CoderStandInLayout class]] && [cv3 allowsEmptySelection] == YES,
           "initWithCoder: decodes fallback layout key and explicit NSAllowsEmptySelection=YES");

    CollectionViewStandIn *sBad = [[[CollectionViewStandIn alloc] init] autorelease];
    sBad->layout = [@"not-a-layout" retain]; sBad->layoutKey = [@"NSCollectionViewLayout" retain];
    sBad->backgroundColors = [@"not-an-array" retain]; sBad->itemPrototype = [@"not-an-item" retain];
    sBad->maxRows = -3; sBad->maxCols = -7;
    NSCollectionView *cvBad = unarchiveStandIn(sBad);
    expect([cvBad.collectionViewLayout isKindOfClass: [NSCollectionViewFlowLayout class]] &&
           [cvBad maxNumberOfRows] == 0 && [cvBad maxNumberOfColumns] == 0 &&
           [cvBad itemPrototype] == nil && [[cvBad backgroundColors] count] == 1,
           "initWithCoder: clamps negative counts and ignores wrong-type layout/colors/prototype");
}

static NSUInteger suppViewsMade, suppViewsReused, suppViewsDeallocated;

@interface TestSuppView : NSView {
@public
    NSInteger sectionTag;
    NSUInteger appliedAttributesCount;
}
@end
@implementation TestSuppView
- (void) applyLayoutAttributes: (NSCollectionViewLayoutAttributes *) attrs {
    appliedAttributesCount++;
}
- (void) prepareForReuse {
    suppViewsReused++;
    sectionTag = -1;
    [super prepareForReuse];
}
- (void) dealloc {
    suppViewsDeallocated++;
    [super dealloc];
}
@end

@interface AltSuppView : NSView @end
@implementation AltSuppView @end

@interface MockSuppNib : NSNib @end
@implementation MockSuppNib
- (BOOL) instantiateWithOwner: (id) owner topLevelObjects: (NSArray **) objects {
    if (objects != NULL)
        *objects = [NSArray arrayWithObject: [[[AltSuppView alloc] initWithFrame: NSZeroRect] autorelease]];
    return YES;
}
@end

@interface TestItem : NSCollectionViewItem @end
@implementation TestItem
- (void) loadView { self.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease]; }
@end

@interface SuppTestLayout : NSCollectionViewLayout {
@public
    BOOL includeSupplementary;
}
@end
@implementation SuppTestLayout
- (NSSize) collectionViewContentSize { return NSMakeSize(200, 420); }
- (NSCollectionViewLayoutAttributes *) layoutAttributesForItemAtIndexPath: (NSIndexPath *) path {
    NSCollectionViewLayoutAttributes *a = [NSCollectionViewLayoutAttributes layoutAttributesForItemWithIndexPath: path];
    a.frame = NSMakeRect(0, path.section == 0 ? 40 : 260, 200, 120);
    return a;
}
- (NSCollectionViewLayoutAttributes *) layoutAttributesForSupplementaryViewOfKind: (NSCollectionViewSupplementaryElementKind) kind
                                                                      atIndexPath: (NSIndexPath *) path
{
    if (!includeSupplementary)
        return nil;
    NSCollectionViewLayoutAttributes *a =
        [NSCollectionViewLayoutAttributes layoutAttributesForSupplementaryViewOfKind: kind withIndexPath: path];
    CGFloat base = path.section == 0 ? 0 : 220;
    if ([kind isEqualToString: NSCollectionElementKindSectionHeader]) {
        a.frame = NSMakeRect(0, base, 200, 30);
        a.zIndex = 5;
    } else {
        a.frame = NSMakeRect(0, base + 170, 200, 25);
        a.zIndex = 2;
    }
    return a;
}
- (NSArray *) layoutAttributesForElementsInRect: (NSRect) rect {
    NSMutableArray *result = [NSMutableArray array];
    NSInteger sections = [self.collectionView numberOfSections];
    for (NSInteger s = 0; s < sections; s++) {
        NSIndexPath *sPath = [NSIndexPath indexPathForItem: 0 inSection: s];
        NSCollectionViewLayoutAttributes *h =
            [self layoutAttributesForSupplementaryViewOfKind: NSCollectionElementKindSectionHeader atIndexPath: sPath];
        if (h != nil && NSIntersectsRect(h.frame, rect))
            [result addObject: h];
        if ([self.collectionView numberOfItemsInSection: s] > 0) {
            NSCollectionViewLayoutAttributes *item = [self layoutAttributesForItemAtIndexPath: sPath];
            if (NSIntersectsRect(item.frame, rect))
                [result addObject: item];
        }
        NSCollectionViewLayoutAttributes *f =
            [self layoutAttributesForSupplementaryViewOfKind: NSCollectionElementKindSectionFooter atIndexPath: sPath];
        if (f != nil && NSIntersectsRect(f.frame, rect))
            [result addObject: f];
    }
    return result;
}
@end

@interface SuppDataSource : NSObject <NSCollectionViewDataSource> {
@public
    NSInteger sections;
    NSUInteger suppCallbacks;
    NSMutableArray *createdHeaders, *createdFooters;
}
@end
@implementation SuppDataSource
- (instancetype) init {
    if ((self = [super init]) != nil) {
        sections = 2;
        createdHeaders = [[NSMutableArray alloc] init];
        createdFooters = [[NSMutableArray alloc] init];
    }
    return self;
}
- (void) dealloc {
    [createdHeaders release];
    [createdFooters release];
    [super dealloc];
}
- (NSInteger) numberOfSectionsInCollectionView: (NSCollectionView *) view { return sections; }
- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section { return 1; }
- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view
      itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path
{
    return [view makeItemWithIdentifier: @"item" forIndexPath: path];
}
- (NSView *) collectionView: (NSCollectionView *) view
    viewForSupplementaryElementOfKind: (NSCollectionViewSupplementaryElementKind) kind
                          atIndexPath: (NSIndexPath *) path
{
    suppCallbacks++;
    NSString *ident = [kind isEqualToString: NSCollectionElementKindSectionHeader] ? @"hdr" : @"ftr";
    TestSuppView *v = (TestSuppView *) [view makeSupplementaryViewOfKind: kind withIdentifier: ident forIndexPath: path];
    if (v != nil) {
        suppViewsMade++;
        if ([v isKindOfClass: [TestSuppView class]])
            v->sectionTag = path.section;
        if ([kind isEqualToString: NSCollectionElementKindSectionHeader])
            [createdHeaders addObject: v];
        else
            [createdFooters addObject: v];
    }
    return v;
}
@end

static void test_supplementary_views_and_recycling(void)
{
    NSIndexPath *p00 = [NSIndexPath indexPathForItem: 0 inSection: 0];
    @autoreleasepool {
        NSCollectionView *regCV = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        expect([regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"missing" forIndexPath: p00] == nil,
               "makeSupplementaryViewOfKind: returns nil for unregistered identifier");
        [regCV registerClass: [TestSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"temp"];
        NSView *tempView = [regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"temp" forIndexPath: p00];
        expect([tempView isKindOfClass: [TestSuppView class]] && [tempView.identifier isEqualToString: @"temp"],
               "makeSupplementaryViewOfKind: instantiates registered class and sets identifier");
        [regCV registerClass: Nil forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"temp"];
        expect([regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"temp" forIndexPath: p00] == nil,
               "registerClass:Nil removes supplementary class registration");

        MockSuppNib *nib = [[[MockSuppNib alloc] init] autorelease];
        [regCV registerNib: nib forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr"];
        NSView *nibView = [regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr" forIndexPath: p00];
        expect([nibView isKindOfClass: [AltSuppView class]] && [nibView.identifier isEqualToString: @"nibhdr"],
               "registerNib: instantiates view from registered nib");
        [regCV registerClass: Nil forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr"];
        expect([regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr" forIndexPath: p00] != nil,
               "registerClass:Nil preserves existing nib registration");
        [regCV registerNib: nil forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr"];
        expect([regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr" forIndexPath: p00] == nil,
               "registerNib:nil removes supplementary nib registration");
    }

    suppViewsMade = 0; suppViewsReused = 0; suppViewsDeallocated = 0;
    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];

    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                    styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSCollectionView *cv = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    SuppTestLayout *layout = [[[SuppTestLayout alloc] init] autorelease];
    layout->includeSupplementary = YES;
    SuppDataSource *ds = [[[SuppDataSource alloc] init] autorelease];

    cv.collectionViewLayout = layout;
    [cv registerClass: [TestItem class] forItemWithIdentifier: @"item"];
    [cv registerClass: [TestSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"hdr"];
    [cv registerClass: [TestSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionFooter withIdentifier: @"ftr"];

    cv.dataSource = ds;
    scroll.documentView = cv;
    [window.contentView addSubview: scroll];
    [cv reloadData];
    [cv layoutSubtreeIfNeeded];

    expect([ds->createdHeaders count] == 1 && [ds->createdFooters count] == 1 && suppViewsMade == 2,
           "initial visible rect creates only section 0 header and footer (%lu, %lu, made=%lu)",
           (unsigned long) [ds->createdHeaders count], (unsigned long) [ds->createdFooters count], (unsigned long) suppViewsMade);
    TestSuppView *hdr0 = [ds->createdHeaders objectAtIndex: 0];
    TestSuppView *ftr0 = [ds->createdFooters objectAtIndex: 0];
    expect([hdr0 superview] == cv && NSEqualRects(hdr0.frame, NSMakeRect(0, 0, 200, 30)) && hdr0->appliedAttributesCount >= 1,
           "header 0 attached at expected frame %s with applyLayoutAttributes:", [NSStringFromRect(hdr0.frame) UTF8String]);
    expect([ftr0 superview] == cv && NSEqualRects(ftr0.frame, NSMakeRect(0, 170, 200, 25)),
           "footer 0 attached at expected frame %s", [NSStringFromRect(ftr0.frame) UTF8String]);
    NSView *item0View = [[cv itemAtIndexPath: p00] view];
    NSArray *subs = [cv subviews];
    expect([subs indexOfObjectIdenticalTo: hdr0] > [subs indexOfObjectIdenticalTo: item0View],
           "higher zIndex supplementary view is sorted above item view");

    NSClipView *clip = (NSClipView *) [cv superview];
    [clip scrollToPoint: NSMakePoint(0, 220)];
    [scroll reflectScrolledClipView: clip];
    [cv layoutSubtreeIfNeeded];

    expect([hdr0 superview] == cv && NSEqualRects(hdr0.frame, NSMakeRect(0, 220, 200, 30)),
           "scrolled section 0 header recycled to section 1 at %s", [NSStringFromRect(hdr0.frame) UTF8String]);
    expect([ftr0 superview] == cv && NSEqualRects(ftr0.frame, NSMakeRect(0, 390, 200, 25)),
           "scrolled section 0 footer recycled to section 1 at %s", [NSStringFromRect(ftr0.frame) UTF8String]);
    expect(suppViewsReused >= 2 && [ds->createdHeaders count] == 2 && [ds->createdHeaders objectAtIndex: 1] == hdr0,
           "prepareForReuse called and same header instance reused across scroll");

    NSUInteger callbacksBeforeReload = ds->suppCallbacks, reusedBeforeReload = suppViewsReused;
    [cv reloadData];
    expect([hdr0 superview] == nil && [ftr0 superview] == nil,
           "reloadData detaches shown supplementary views immediately");
    [cv layoutSubtreeIfNeeded];
    expect(ds->suppCallbacks > callbacksBeforeReload && suppViewsReused > reusedBeforeReload && [ds->createdHeaders lastObject] == hdr0,
           "reloadData recycles queued header instance");

    // Replacing class registration while hdr0 is shown must discard old instance instead of poisoning reuse queue
    [cv registerClass: [AltSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"hdr"];
    [cv reloadData];
    [cv layoutSubtreeIfNeeded];
    expect([[ds->createdHeaders lastObject] isKindOfClass: [AltSuppView class]] && [hdr0 superview] == nil,
           "re-registering class discards shown view of old class on reload");
    [cv registerClass: [TestSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"hdr"];

    // setCollectionViewLayout: detaches shown supplementary views
    SuppTestLayout *layout2 = [[[SuppTestLayout alloc] init] autorelease];
    layout2->includeSupplementary = NO;
    cv.collectionViewLayout = layout2;
    [cv layoutSubtreeIfNeeded];
    expect([ftr0 superview] == nil && [[ds->createdHeaders lastObject] superview] == nil,
           "setCollectionViewLayout: detaches stale supplementary views");

    [ds->createdHeaders removeAllObjects];
    [ds->createdFooters removeAllObjects];
    [scroll removeFromSuperview];
    [window close];
    [inner drain];
    expect(suppViewsDeallocated == 2, "both supplementary views deallocated when collection view tears down (%lu)",
           (unsigned long) suppViewsDeallocated);
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    test_keyed_unarchiving();
    test_supplementary_views_and_recycling();
    [pool drain];
    if (failures) { printf("FAILED %d\n", failures); return 1; }
    printf("ALL PASSED\n");
    return 0;
}
