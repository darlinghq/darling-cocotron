/* Copyright (c) 2009 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import <AppKit/NSCollectionView.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSCollectionViewFlowLayout.h>
#import <AppKit/NSCollectionViewLayoutAttributes.h>
#import <AppKit/NSCollectionViewLayoutInvalidationContext.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSController.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSNib.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSDraggingItem.h>
#import <AppKit/NSDraggingManager.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSBitmapImageRep.h>
#import <Foundation/NSNotification.h>
#import <objc/runtime.h>
#import "../NSViewDraggingImage-Private.h"
#import "../NSKeyValueBinding/NSKVOBinder.h"
#include <math.h>

// Exported by AppKit but not declared in the public headers.
APPKIT_EXPORT NSString *const NSCollectionElementKindSelectionRectIndicator;
NSString *const NSCollectionElementKindSelectionRectIndicator =
        @"NSCollectionElementKindSelectionRectIndicator";

// The private interface to UIFoundation's collection view layouts (UIFoundation's NSCollectionViewLayoutPrivate.h)
@interface NSCollectionViewGridLayout (NSCollectionViewPrivate)
- (void) _drawGridBackgroundInRect: (NSRect) rect;
@end

@interface NSCollectionViewLayout (NSCollectionViewPrivate)
- (void) _setCollectionView: (NSCollectionView *) collectionView;
@end

@interface NSCollectionViewLayoutInvalidationContext (NSCollectionViewPrivate)
- (void) _setInvalidateEverything: (BOOL) invalidate;
- (void) _setInvalidateDataSourceCounts: (BOOL) invalidate;
@end

@interface NSCollectionViewItem (NSCollectionViewPrivate)
- (void) _setCollectionView: (NSCollectionView *) collectionView;
- (void) _unbindView;
@end

// QUIRK: a collection view in a clip view grows along one axis only. A horizontal flow layout makes it as wide as its
// content and as high as the clip view; every other layout makes it as wide as the clip view, even when the content is
// wider, and as high as its content. Either way it is at least as large as the clip view.
// Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's
// tests/collection-view.md). Test: test_document_view_size and test_items_follow_custom_layout in
// tests/appkit-collection-view-layout.m.
static NSSize sizeInClipView(NSCollectionViewLayout *layout, NSSize content, NSSize clip)
{
    BOOL horizontal = [layout isKindOfClass: [NSCollectionViewFlowLayout class]] &&
                      [(NSCollectionViewFlowLayout *) layout scrollDirection] == NSCollectionViewScrollDirectionHorizontal;
    if (horizontal)
        return NSMakeSize(MAX(content.width, clip.width), clip.height);
    return NSMakeSize(clip.width, MAX(content.height, clip.height));
}

// The translucent rectangle a rubber band selection draws over the items
@interface _NSCollectionViewRubberBand : NSView
@end

@implementation _NSCollectionViewRubberBand
- (NSView *) hitTest: (NSPoint) point {
    return nil;
}
- (void) drawRect: (NSRect) dirtyRect {
    NSRect bounds = NSInsetRect([self bounds], 0.5, 0.5);
    [[[NSColor selectedControlColor] colorWithAlphaComponent: 0.3] setFill];
    NSRectFillUsingOperation([self bounds], NSCompositingOperationSourceOver);
    [[NSColor selectedControlColor] setStroke];
    [NSBezierPath strokeRect: bounds];
}
@end

// The bar a drop between items shows in the gap it goes to
@interface _NSCollectionViewDropGapIndicator : NSView
@end

@implementation _NSCollectionViewDropGapIndicator
- (NSView *) hitTest: (NSPoint) point {
    return nil;
}
- (void) drawRect: (NSRect) dirtyRect {
    NSRect bounds = [self bounds];
    BOOL vertical = NSHeight(bounds) >= NSWidth(bounds);
    CGFloat thickness = 2;
    NSRect bar = vertical ? NSMakeRect(NSMidX(bounds) - thickness / 2, NSMinY(bounds), thickness, NSHeight(bounds))
                          : NSMakeRect(NSMinX(bounds), NSMidY(bounds) - thickness / 2, NSWidth(bounds), thickness);
    [[NSColor alternateSelectedControlColor] setFill];
    NSRectFill(bar);
}
@end

// How far the mouse moves from where it was pressed on an item before a drag starts
static const CGFloat dragThreshold = 3;

// Marks the flow layout a nib without a layout is given, which content without a data source replaces with a grid
static char kCVDefaultLayoutKey;

// Lays out the content of a collection view without a data source: rows of equal cells, filled from the left. With a
// minimum item width the cells share the width, up to the maximum width; otherwise they keep the prototype's size.
// GUESS: only the meaning of the limits is documented, not the sizes chosen between them.
@interface _NSCollectionViewContentGridLayout : NSCollectionViewLayout {
@public
    NSSize naturalSize; // of the item view, as first made
    CGFloat preparedWidth;
    NSSize cell;
    NSUInteger columns, count;
}
@end

static CGFloat clampItemLength(CGFloat length, CGFloat minimum, CGFloat maximum) {
    if (maximum > 0)
        length = MIN(length, maximum);
    return MAX(length, minimum);
}

@implementation _NSCollectionViewContentGridLayout
- (void) prepareLayout {
    [super prepareLayout];
    NSCollectionView *view = [self collectionView];
    NSSize minimum = [view minItemSize], maximum = [view maxItemSize];
    count = [view numberOfSections] > 0 ? [view numberOfItemsInSection: 0] : 0;
    preparedWidth = NSWidth([view bounds]);

    cell.width = clampItemLength(minimum.width > 0 ? minimum.width : naturalSize.width, minimum.width, maximum.width);
    cell.height = clampItemLength(naturalSize.height, minimum.height, maximum.height);
    columns = cell.width > 0 ? MAX((NSUInteger) (preparedWidth / cell.width), 1) : 1;
    if ([view maxNumberOfColumns] > 0)
        columns = MIN(columns, [view maxNumberOfColumns]);
    if (minimum.width > 0)
        cell.width = clampItemLength(floor(preparedWidth / columns), minimum.width, maximum.width);
    // Objects beyond the maximum numbers of rows and columns are not displayed
    if ([view maxNumberOfRows] > 0)
        count = MIN(count, [view maxNumberOfRows] * columns);
}

- (NSSize) collectionViewContentSize {
    return NSMakeSize(preparedWidth, ((count + columns - 1) / MAX(columns, 1)) * cell.height);
}

- (NSCollectionViewLayoutAttributes *) layoutAttributesForItemAtIndexPath: (NSIndexPath *) path {
    if (path.section != 0 || path.item < 0 || (NSUInteger) path.item >= count)
        return nil;
    NSCollectionViewLayoutAttributes *attributes =
        [NSCollectionViewLayoutAttributes layoutAttributesForItemWithIndexPath: path];
    attributes.frame = NSMakeRect((path.item % columns) * cell.width, (path.item / columns) * cell.height,
                                  cell.width, cell.height);
    return attributes;
}

- (NSArray *) layoutAttributesForElementsInRect: (NSRect) rect {
    NSMutableArray *elements = [NSMutableArray array];
    if (cell.height <= 0 || NSMaxY(rect) <= 0)
        return elements;
    // Only the rows that meet the rect
    NSUInteger first = NSMinY(rect) > 0 ? (NSUInteger) (NSMinY(rect) / cell.height) : 0;
    CGFloat rows = ceil(NSMaxY(rect) / cell.height);
    NSUInteger end = rows < count ? MIN((NSUInteger) rows * columns, count) : count;
    for (NSUInteger i = first < count ? first * columns : count; i < end; i++) {
        NSCollectionViewLayoutAttributes *attributes =
            [self layoutAttributesForItemAtIndexPath: [NSIndexPath indexPathForItem: i inSection: 0]];
        if (NSIntersectsRect(attributes.frame, rect))
            [elements addObject: attributes];
    }
    return elements;
}

- (BOOL) shouldInvalidateLayoutForBoundsChange: (NSRect) bounds {
    return NSWidth(bounds) != preparedWidth;
}
@end

// An item represents one object, so an object replaced by an equal one is new content
@interface _NSCollectionViewContentBinder : _NSKVOBinder
@end

@implementation _NSCollectionViewContentBinder
- (BOOL) isCurrentValue: (id) currentValue equalTo: (id) value {
    if (![currentValue isKindOfClass: [NSArray class]] || ![value isKindOfClass: [NSArray class]])
        return [super isCurrentValue: currentValue equalTo: value];
    NSUInteger count = [value count];
    if ([currentValue count] != count)
        return NO;
    for (NSUInteger i = 0; i < count; i++)
        if ([currentValue objectAtIndex: i] != [value objectAtIndex: i])
            return NO;
    return YES;
}
@end

static char kCVSuppStateKey;
static char kCVSuppViewTokenKey;

@interface _NSCollectionViewSupplementaryToken : NSObject {
@public
    NSString *regKey;
}
@end

@implementation _NSCollectionViewSupplementaryToken
- (instancetype) initWithRegKey: (NSString *) key {
    if ((self = [super init]) != nil)
        regKey = [key copy];
    return self;
}
- (void) dealloc {
    [regKey release];
    [super dealloc];
}
@end

// Associated-object holder avoids changing i386 fragile-ABI ivar layout.
@interface _NSCollectionViewSupplementaryState : NSObject {
@public
    NSMutableDictionary *classes;
    NSMutableDictionary *nibs;
    NSMutableDictionary *shown;
    NSMutableDictionary *reuseQueues;
    NSMutableDictionary *tokens;
}
@end

@implementation _NSCollectionViewSupplementaryState
- (instancetype) init {
    if ((self = [super init]) != nil) {
        classes = [[NSMutableDictionary alloc] init];
        nibs = [[NSMutableDictionary alloc] init];
        shown = [[NSMutableDictionary alloc] init];
        reuseQueues = [[NSMutableDictionary alloc] init];
        tokens = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void) dealloc {
    [classes release];
    [nibs release];
    [shown release];
    [reuseQueues release];
    [tokens release];
    [super dealloc];
}
@end

static _NSCollectionViewSupplementaryState *cvSuppState(id obj, BOOL create) {
    _NSCollectionViewSupplementaryState *state = objc_getAssociatedObject(obj, &kCVSuppStateKey);
    if (state == nil && create) {
        state = [[[_NSCollectionViewSupplementaryState alloc] init] autorelease];
        objc_setAssociatedObject(obj, &kCVSuppStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static NSString *cvSuppRegKey(NSCollectionViewSupplementaryElementKind kind, NSUserInterfaceItemIdentifier identifier) {
    return [NSString stringWithFormat: @"%@\x1f%@", kind ?: @"", identifier ?: @""];
}

static NSString *cvSuppIndexKey(NSCollectionViewSupplementaryElementKind kind, NSIndexPath *path) {
    NSUInteger len = [path length];
    if (len == 2)
        return [NSString stringWithFormat: @"%@\x1f%ld:%ld", kind ?: @"", (long) path.section, (long) path.item];
    NSMutableString *s = [NSMutableString stringWithFormat: @"%@\x1f", kind ?: @""];
    for (NSUInteger i = 0; i < len; i++) {
        if (i > 0)
            [s appendString: @":"];
        [s appendFormat: @"%lu", (unsigned long) [path indexAtPosition: i]];
    }
    return s;
}

// Orders item views by their layout attributes' zIndex; views that aren't items (the background view) stay below
static NSInteger compareZIndex(id first, id second, void *context)
{
    NSDictionary *zIndexes = (NSDictionary *) context;
    NSNumber *a = [zIndexes objectForKey: [NSValue valueWithNonretainedObject: first]];
    NSNumber *b = [zIndexes objectForKey: [NSValue valueWithNonretainedObject: second]];
    NSInteger za = a ? [a integerValue] : NSIntegerMin, zb = b ? [b integerValue] : NSIntegerMin;
    return za < zb ? NSOrderedAscending : za > zb ? NSOrderedDescending : NSOrderedSame;
}

static char cvBatchKey;
static char cvPrefetchedKey;

// The updates of performBatchUpdates:completionHandler: until the outermost one commits them
@interface _NSCollectionViewBatch : NSObject {
    @public
    NSMutableArray *updates;
    NSMutableArray *completions;
}
@end

@implementation _NSCollectionViewBatch
- (instancetype) init {
    if ((self = [super init]) != nil) {
        updates = [NSMutableArray new];
        completions = [NSMutableArray new];
    }
    return self;
}

- (void) dealloc {
    [updates release];
    [completions release];
    [super dealloc];
}
@end

@interface NSCollectionViewUpdateItem (AppKitPrivate)
- (instancetype) _initWithAction: (NSCollectionUpdateAction) action
                          before: (NSIndexPath *) before after: (NSIndexPath *) after;
@end

@interface NSCollectionView (UpdatesPrivate)
- (void) _applyUpdateItems: (NSArray *) updates;
- (void) _applySnapshotUpdateItems: (NSArray *) updates mapping: (NSDictionary *) mapping
                       sectionMap: (NSDictionary *) sections reloadPaths: (NSSet *) paths
                   reloadSections: (NSIndexSet *) reloadedSections;
- (void) _prefetchOutsideVisibleRect;
- (NSClipView *) _clipView;
@end

// An untouched position has the same rank among the unclaimed slots on both
// sides of a batch. Find its destination without shifting a list per edit.
static NSUInteger cvUpdatedPosition(NSUInteger old, NSIndexSet *removed, NSIndexSet *inserted) {
    if ([removed containsIndex: old])
        return NSNotFound;
    if ([removed count] == 0 && [inserted count] == 0)
        return old;
    NSUInteger rank = old - [removed countOfIndexesInRange: NSMakeRange(0, old)];
    NSUInteger first = rank, end = rank + [inserted count];
    while (first < end) {
        NSUInteger middle = first + (end - first) / 2;
        NSUInteger available = middle + 1 - [inserted countOfIndexesInRange: NSMakeRange(0, middle + 1)];
        if (available <= rank)
            first = middle + 1;
        else
            end = middle;
    }
    return first;
}

static NSMutableIndexSet *cvUpdateIndexes(NSMutableDictionary *bySection, NSInteger section) {
    NSNumber *key = [NSNumber numberWithInteger: section];
    NSMutableIndexSet *indexes = [bySection objectForKey: key];
    if (indexes == nil) {
        indexes = [NSMutableIndexSet indexSet];
        [bySection setObject: indexes forKey: key];
    }
    return indexes;
}

static NSIndexPath *cvRemapPath(NSIndexPath *old, NSDictionary *itemMoves, NSDictionary *sectionMoves,
                                NSIndexSet *removedSections, NSIndexSet *insertedSections,
                                NSDictionary *removedItems, NSDictionary *insertedItems) {
    if ([old length] != 2)
        return nil;
    NSIndexPath *explicit = [itemMoves objectForKey: old];
    if (explicit != nil)
        return explicit;
    NSNumber *oldSection = [NSNumber numberWithInteger: [old section]];
    NSNumber *movedSection = [sectionMoves objectForKey: oldSection];
    NSUInteger section = movedSection != nil ? [movedSection unsignedIntegerValue] :
        cvUpdatedPosition([old section], removedSections, insertedSections);
    if (section == NSNotFound)
        return nil;
    NSUInteger item = cvUpdatedPosition([old item], [removedItems objectForKey: oldSection],
                                         [insertedItems objectForKey: [NSNumber numberWithUnsignedInteger: section]]);
    return item != NSNotFound ? [NSIndexPath indexPathForItem: item inSection: section] : nil;
}

static NSString *cvSupplementaryKindAndPath(NSString *key, NSIndexPath **path) {
    NSRange separator = [key rangeOfString: @"\x1f" options: NSBackwardsSearch];
    if (separator.location == NSNotFound)
        return nil;
    NSString *indexes = [key substringFromIndex: NSMaxRange(separator)];
    NSIndexPath *result = [NSIndexPath indexPathWithIndexes: NULL length: 0];
    for (NSString *part in [indexes componentsSeparatedByString: @":"])
        result = [result indexPathByAddingIndex: (NSUInteger) [part longLongValue]];
    *path = result;
    return [key substringToIndex: separator.location];
}

@implementation NSCollectionView

+ (Class) _binderClassForBinding: (id) binding {
    if ([binding isEqual: @"content"])
        return [_NSCollectionViewContentBinder class];
    return [super _binderClassForBinding: binding];
}

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}
- (id<NSCollectionViewDataSource>) dataSource {
    return _dataSource;
}

// A data source, if set, wins over the content
- (void) setDataSource: (id<NSCollectionViewDataSource>) dataSource {
    if (dataSource == _dataSource)
        return;
    _dataSource = dataSource;
    if (dataSource == nil) {
        [self _contentChanged];
        return;
    }
    if (_contentItems != nil)
        [self _discardContentItems];
    if ([_collectionViewLayout isKindOfClass: [_NSCollectionViewContentGridLayout class]])
        [self setCollectionViewLayout: [[[NSCollectionViewFlowLayout alloc] init] autorelease]];
}
@synthesize delegate = _delegate;

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) == nil)
        return nil;

    if ([coder allowsKeyedCoding]) {
        // The keys are those macOS writes when it archives a collection view (observed by archiving one with the
        // public API on macOS 26.7.3 and 10.14.4); the layout and the multiple selection flag are archived inside
        // a private core object, the other settings in the view itself.
        id layout = nil;
        if ([coder containsValueForKey: @"NSCollectionViewCore"]) {
            // _NSCollectionViewCore is UIFoundation's class (it has no such method where UIFoundation does not decode it)
            id core = [coder decodeObjectForKey: @"NSCollectionViewCore"];
            if ([core respondsToSelector: @selector(collectionViewLayout)])
                layout = [core performSelector: @selector(collectionViewLayout)];
        }
        if (![layout isKindOfClass: [NSCollectionViewLayout class]]) {
            layout = [[[NSCollectionViewFlowLayout alloc] init] autorelease];
            objc_setAssociatedObject(layout, &kCVDefaultLayoutKey, layout, OBJC_ASSOCIATION_ASSIGN);
        }
        [self setCollectionViewLayout: layout];

        if ([coder containsValueForKey: @"NSBackgroundColors"]) {
            id colors = [coder decodeObjectForKey: @"NSBackgroundColors"];
            if ([colors isKindOfClass: [NSArray class]]) {
                NSMutableArray *validColors = [NSMutableArray arrayWithCapacity: [colors count]];
                for (id c in colors)
                    if ([c isKindOfClass: [NSColor class]])
                        [validColors addObject: c];
                [self setBackgroundColors: validColors];
            }
        }
        if ([coder containsValueForKey: @"NSSelectable"])
            _isSelectable = [coder decodeBoolForKey: @"NSSelectable"];
        if ([coder containsValueForKey: @"NSAllowsMultipleSelection"])
            _allowsMultipleSelection = [coder decodeBoolForKey: @"NSAllowsMultipleSelection"];
        if ([coder containsValueForKey: @"NSAvoidsEmptySelection"])
            _disallowsEmptySelection = [coder decodeBoolForKey: @"NSAvoidsEmptySelection"];
        if ([coder containsValueForKey: @"NSMinGridSize"])
            _minItemSize = [coder decodeSizeForKey: @"NSMinGridSize"];
        if ([coder containsValueForKey: @"NSMaxGridSize"])
            _maxItemSize = [coder decodeSizeForKey: @"NSMaxGridSize"];
        if ([coder containsValueForKey: @"NSMaxNumberOfGridRows"]) {
            NSInteger rows = [coder decodeIntegerForKey: @"NSMaxNumberOfGridRows"];
            _maxNumberOfRows = rows > 0 ? (NSUInteger) rows : 0;
        }
        if ([coder containsValueForKey: @"NSMaxNumberOfGridColumns"]) {
            NSInteger cols = [coder decodeIntegerForKey: @"NSMaxNumberOfGridColumns"];
            _maxNumberOfColumns = cols > 0 ? (NSUInteger) cols : 0;
        }
        // The drag source masks of a view that never set them are archived as -1 (every operation, within the
        // application) and 0 (none, outside it); observed on macOS 26.1 with the public API.
        if ([coder containsValueForKey: @"NSDraggingSourceMaskForLocal"])
            [self setDraggingSourceOperationMask: (NSDragOperation) [coder decodeIntegerForKey: @"NSDraggingSourceMaskForLocal"]
                                        forLocal: YES];
        if ([coder containsValueForKey: @"NSDraggingSourceMaskForNonLocal"])
            [self setDraggingSourceOperationMask: (NSDragOperation) [coder decodeIntegerForKey: @"NSDraggingSourceMaskForNonLocal"]
                                        forLocal: NO];
        if ([coder containsValueForKey: @"NSItemPrototype"]) {
            id proto = [coder decodeObjectForKey: @"NSItemPrototype"];
            if ([proto isKindOfClass: [NSCollectionViewItem class]])
                [self setItemPrototype: proto];
        }
    } else {
        Class cls = [self class];
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            cls, sel_getName(_cmd), coder];
    }

    return self;
}

- (NSArray *) content {
    return _content;
}

- (NSCollectionViewItem *) itemPrototype {
    return _itemPrototype;
}

- (BOOL) isSelectable {
    return _isSelectable;
}

- (NSSize) minItemSize {
    return _minItemSize;
}

- (NSSize) maxItemSize {
    return _maxItemSize;
}

- (NSUInteger) maxNumberOfRows {
    return _maxNumberOfRows;
}

- (NSUInteger) maxNumberOfColumns {
    return _maxNumberOfColumns;
}

// QUIRK: until colors are set, the background colors are the control background color alone; the documentation
// names the alternating row colors instead. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
// Test: appkit-collection-view-layout.m test_default_background
- (NSArray *) backgroundColors {
    if (_backgroundColors == nil)
        return [NSArray arrayWithObject: [NSColor controlBackgroundColor]];
    return _backgroundColors;
}

- (BOOL) allowsMultipleSelection {
    return _allowsMultipleSelection;
}

// The legacy selection: the items of section 0 in selectionIndexPaths
- (NSIndexSet *) selectionIndexes {
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    for (NSIndexPath *path in [self selectionIndexPaths])
        if (path.section == 0 && path.item >= 0)
            [indexes addIndex: path.item];
    return indexes;
}

+ (NSSet *) keyPathsForValuesAffectingSelectionIndexes {
    return [NSSet setWithObject: @"selectionIndexPaths"];
}

// The items of the content, made when first asked for: a nib connects the prototype's view after setting the prototype
- (NSArray *) _contentItems {
    if (_dataSource != nil || _contentItems != nil || [_content count] == 0)
        return _contentItems;
    // Set before it is filled, so that a -newItemForRepresentedObject: asking for the items does not start over
    NSMutableArray *items = [[NSMutableArray alloc] init];
    _contentItems = items;
    for (id object in [[_content copy] autorelease]) {
        NSCollectionViewItem *item = [self newItemForRepresentedObject: object];
        if ([item view] == nil || _contentItems != items) {
            [item release];
            break;
        }
        [item _setCollectionView: self];
        [item setSelected: [_selectionIndexPaths containsObject: [NSIndexPath indexPathForItem: [items count] inSection: 0]]];
        [items addObject: item];
        [item release];
    }
    if (_contentItems == items && [items count] > 0 &&
        [_collectionViewLayout isKindOfClass: [_NSCollectionViewContentGridLayout class]]) {
        NSView *view = [_itemPrototype isViewLoaded] ? [_itemPrototype view] : [[items objectAtIndex: 0] view];
        ((_NSCollectionViewContentGridLayout *) _collectionViewLayout)->naturalSize = [view frame].size;
    }
    return _contentItems;
}

// Releases the array too
- (void) _releaseContentItems: (NSArray *) items {
    for (NSCollectionViewItem *item in items) {
        [[item view] removeFromSuperview];
        [item _unbindView];
        [item _setCollectionView: nil];
    }
    [items release];
}

- (void) _discardContentItems {
    NSArray *items = _contentItems;
    _contentItems = nil;
    [self _removeAllItems];
    [self _releaseContentItems: items];
}

- (void) _invalidateContentLayout {
    [_collectionViewLayout invalidateLayout];
    _needsPrepareLayout = YES;
    [self setNeedsLayout: YES];
}

// The size and number limits shape the content grid only, never a layout of the app's
- (void) _invalidateContentGrid {
    if ([_collectionViewLayout isKindOfClass: [_NSCollectionViewContentGridLayout class]])
        [self _invalidateContentLayout];
}

// The content or the prototype changed: new items are made on the next layout pass
- (void) _contentChanged {
    if (_dataSource != nil || (_contentItems == nil && [_content count] == 0))
        return;
    [self _discardContentItems];
    if ([_content count] > 0 && (_collectionViewLayout == nil ||
                                 objc_getAssociatedObject(_collectionViewLayout, &kCVDefaultLayoutKey) != nil))
        [self setCollectionViewLayout: [[[_NSCollectionViewContentGridLayout alloc] init] autorelease]];
    [self _invalidateContentLayout];
}

// The controller a binding reads from: what its key path leads to before the last key
- (NSController *) _controllerForBinding: (NSString *) binding {
    NSDictionary *info = [self infoForBinding: binding];
    id object = [info objectForKey: NSObservedObjectKey];
    NSString *path = [info objectForKey: NSObservedKeyPathKey];
    NSRange dot = [path rangeOfString: @"." options: NSBackwardsSearch];
    if (object != nil && dot.location != NSNotFound)
        object = [object valueForKeyPath: [path substringToIndex: dot.location]];
    return [object isKindOfClass: [NSController class]] ? object : nil;
}

// A copy: an array controller changes its arranged objects in place, and its binding sets the content only when what
// the view holds differs from them
- (void) setContent: (NSArray *) value {
    value = value != nil ? [[NSArray alloc] initWithArray: value] : nil;
    [_content release];
    _content = value;
    if (_dataSource != nil)
        return;
    [self _contentChanged];
    NSMutableSet *selection = [NSMutableSet set];
    for (NSIndexPath *path in _selectionIndexPaths)
        if (path.section == 0 && (NSUInteger) path.item < [_content count])
            [selection addObject: path];
    if ([selection count] == [_selectionIndexPaths count])
        return;
    // A controller that both come from brings its own selection next: writing the trimmed one back would replace it.
    // Any other object learns of the trim.
    id controller = [self _controllerForBinding: @"content"];
    if (controller != nil && controller == [self _controllerForBinding: @"selectionIndexes"])
        [self _setSelection: selection];
    else
        [self setSelectionIndexPaths: selection];
}

- (void) setItemPrototype: (NSCollectionViewItem *) value {
    value = [value retain];
    [_itemPrototype release];
    _itemPrototype = value;
    [self _contentChanged];
}

- (NSCollectionViewItem *) itemAtIndex: (NSUInteger) index {
    if (_dataSource != nil)
        return [self itemAtIndexPath: [NSIndexPath indexPathForItem: index inSection: 0]];
    NSArray *items = [self _contentItems];
    return index < [items count] ? [items objectAtIndex: index] : nil;
}

- (void) setSelectable: (BOOL) value {
    _isSelectable = value;
}

- (void) setMinItemSize: (NSSize) value {
    _minItemSize = value;
    [self _invalidateContentGrid];
}

- (void) setMaxItemSize: (NSSize) value {
    _maxItemSize = value;
    [self _invalidateContentGrid];
}

- (void) setMaxNumberOfRows: (NSUInteger) value {
    _maxNumberOfRows = value;
    [self _invalidateContentGrid];
}

- (void) setMaxNumberOfColumns: (NSUInteger) value {
    _maxNumberOfColumns = value;
    [self _invalidateContentGrid];
}

- (void) setBackgroundColors: (NSArray *) value {
    value = [value copy];
    [_backgroundColors release];
    _backgroundColors = value;
    [self setNeedsDisplay: YES];
}

- (void) setAllowsMultipleSelection: (BOOL) value {
    _allowsMultipleSelection = value;
}

- (void) setSelectionIndexes: (NSIndexSet *) value {
    NSMutableSet *paths = [NSMutableSet set];
    // A binding may set nil, which answers 0 to -firstIndex
    for (NSUInteger index = value != nil ? [value firstIndex] : NSNotFound; index != NSNotFound;
         index = [value indexGreaterThanIndex: index])
        [paths addObject: [NSIndexPath indexPathForItem: index inSection: 0]];
    [self setSelectionIndexPaths: paths];
}

- (BOOL) allowsEmptySelection {
    return !_disallowsEmptySelection;
}

- (void) setAllowsEmptySelection: (BOOL) value {
    _disallowsEmptySelection = !value;
}

// Stubs: only the two setters' names were seen at run time. They store the value, effect unknown. The getters are ours,
// named by convention.
- (BOOL) allowsSectionDrop {
    return _allowsSectionDrop;
}

- (void) setAllowsSectionDrop: (BOOL) value {
    _allowsSectionDrop = value;
}

- (BOOL) _opensDropInsertionGaps {
    return _opensDropInsertionGaps;
}

- (void) _setOpensDropInsertionGaps: (BOOL) value {
    _opensDropInsertionGaps = value;
}

- (BOOL) isFirstResponder {
    return ([[self window] firstResponder] == self) ? YES : NO;
}

// The caller owns the result, as the name says
- (NSCollectionViewItem *) newItemForRepresentedObject: object {
    NSCollectionViewItem *item = [_itemPrototype copy];
    [item setRepresentedObject: object];
    return item;
}

- (void) _enqueueSupplementaryViews: (NSDictionary *) views {
    _NSCollectionViewSupplementaryState *suppState = cvSuppState(self, NO);
    BOOL tellsDelegate = [_delegate respondsToSelector: @selector(collectionView:didEndDisplayingSupplementaryView:forElementOfKind:atIndexPath:)];
    for (NSString *skey in [[views allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        NSView *view = [views objectForKey: skey];
        [view removeFromSuperview];
        if (tellsDelegate) {
            NSIndexPath *path = nil;
            NSString *kind = cvSupplementaryKindAndPath(skey, &path);
            if (path != nil)
                [_delegate collectionView: self didEndDisplayingSupplementaryView: view forElementOfKind: kind atIndexPath: path];
        }
        _NSCollectionViewSupplementaryToken *token = objc_getAssociatedObject(view, &kCVSuppViewTokenKey);
        if (token == nil || suppState == nil || [suppState->tokens objectForKey: token->regKey] != token)
            continue;
        NSMutableArray *queue = [suppState->reuseQueues objectForKey: token->regKey];
        if (queue == nil) {
            queue = [NSMutableArray array];
            [suppState->reuseQueues setObject: queue forKey: token->regKey];
        }
        if (![queue containsObject: view])
            [queue addObject: view];
    }
}

- (void) dealloc {
    [self _releaseContentItems: _contentItems];
    _contentItems = nil;
    [_content release];
    [_itemPrototype release];
    [_backgroundColors release];
    [_selectionIndexes release];
    [_collectionViewLayout _setCollectionView: nil];
    [_collectionViewLayout release];
    [_selectionIndexPaths release];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    for (NSCollectionViewItem *item in [_loadedItems allValues])
        [item _setCollectionView: nil];
    for (NSArray *queue in [_reuseQueues allValues])
        for (NSCollectionViewItem *item in queue)
            [item _setCollectionView: nil];
    [_itemClasses release];
    [_loadedItems release];
    [_reuseQueues release];
    [_itemNibs release];
    [_itemIdentifiers release];
    [_backgroundView release];
    [_selectionAnchor release];
    [_selectionLead release];
    [_draggedIndexPaths release];
    [_dropIndexPath release];
    [_dropTargetItem release];
    [_dropGapIndicator release];
    _NSCollectionViewSupplementaryState *suppState = cvSuppState(self, NO);
    if (suppState != nil) {
        [suppState->shown removeAllObjects];
        [suppState->reuseQueues removeAllObjects];
        [suppState->tokens removeAllObjects];
        objc_setAssociatedObject(self, &kCVSuppStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_storeWeak((id *) &_prefetchDataSource, nil);
    [super dealloc];
}

- (NSCollectionViewLayout *) collectionViewLayout {
    return _collectionViewLayout;
}

// The layout learns which collection view it lays out; the one it replaces no longer has one
- (void) setCollectionViewLayout: (NSCollectionViewLayout *) layout {
    if (layout == _collectionViewLayout)
        return;
    [_collectionViewLayout _setCollectionView: nil];
    [layout retain];
    [_collectionViewLayout release];
    _collectionViewLayout = layout;
    [_collectionViewLayout _setCollectionView: self];
    _needsPrepareLayout = YES;
    [self setNeedsLayout: YES];
    [self _removeAllItems];
    _NSCollectionViewSupplementaryState *suppState = cvSuppState(self, NO);
    if (suppState != nil && [suppState->shown count] > 0) {
        [self _enqueueSupplementaryViews: [[suppState->shown copy] autorelease]];
        [suppState->shown removeAllObjects];
    }
}

- (BOOL)isFlipped { return YES; }

- (NSInteger)numberOfSections {
    if (_dataSource == nil) return _content != nil ? 1 : 0;
    NSInteger count = [_dataSource respondsToSelector:@selector(numberOfSectionsInCollectionView:)]
        ? [_dataSource numberOfSectionsInCollectionView:self] : 1;
    if (count < 0)
        [NSException raise:NSInvalidArgumentException format:@"negative collection section count"];
    return count;
}

- (NSInteger)numberOfItemsInSection:(NSInteger)section {
    if (section < 0 || section >= [self numberOfSections])
        [NSException raise:NSInvalidArgumentException format:@"invalid collection section"];
    NSInteger count = _dataSource != nil ? [_dataSource collectionView:self numberOfItemsInSection:section]
        : (NSInteger) [[self _contentItems] count];
    if (count < 0)
        [NSException raise:NSInvalidArgumentException format:@"negative collection item count"];
    return count;
}

- (NSCollectionViewItem *)itemAtIndexPath:(NSIndexPath *)path {
    return [_loadedItems objectForKey:path];
}

// QUIRK: items no longer shown keep their views as hidden subviews, ready for reuse, and a reload hands the first
// of them to the first index paths. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
// Test: appkit-collection-view-layout.m test_scroll_reuses_items, test_reload_after_count_change
// They are queued in index path order and handed out from the front.
// The caller has taken them out of _loadedItems, so a delegate that reloads here doesn't see them again.
- (void) _enqueueItems: (NSDictionary *) items {
    NSArray *paths = [[items allKeys] sortedArrayUsingSelector: @selector(compare:)];
    // All at once, so that an exception from the delegate leaves none of them on screen
    for (NSIndexPath *path in paths) {
        NSCollectionViewItem *item = [items objectForKey: path];
        if ([_itemIdentifiers objectForKey: [NSValue valueWithNonretainedObject: item]] == nil)
            [[item view] removeFromSuperview];
        else
            [[item view] setHidden: YES];
    }
    BOOL wasBusy = _busyWithItems;
    _busyWithItems = YES;
    @try {
        for (NSIndexPath *path in paths) {
            NSCollectionViewItem *item = [items objectForKey: path];
            // Sent before the item can be handed out again
            if ([_delegate respondsToSelector: @selector(collectionView:didEndDisplayingItem:forRepresentedObjectAtIndexPath:)])
                [_delegate collectionView: self didEndDisplayingItem: item forRepresentedObjectAtIndexPath: path];
            [self _queueItem: item];
        }
    } @finally {
        _busyWithItems = wasBusy;
    }
}

- (void) _queueItem: (NSCollectionViewItem *) item {
    NSString *identifier = [_itemIdentifiers objectForKey: [NSValue valueWithNonretainedObject: item]];
    if (identifier == nil) {
        // Not made by makeItemWithIdentifier:forIndexPath:, so only an item of the content is shown again
        if (_contentItems == nil || [_contentItems indexOfObjectIdenticalTo: item] == NSNotFound)
            [item _setCollectionView: nil];
        return;
    }
    if (_reuseQueues == nil)
        _reuseQueues = [[NSMutableDictionary alloc] init];
    NSMutableArray *queue = [_reuseQueues objectForKey: identifier];
    if (queue == nil) {
        queue = [NSMutableArray array];
        [_reuseQueues setObject: queue forKey: identifier];
    }
    [queue addObject: item];
}

// A new dictionary, not an emptied one: a layout pass under way sees that it is out of date
- (void) _removeAllItems {
    NSDictionary *items = [_loadedItems autorelease];
    _loadedItems = [[NSMutableDictionary alloc] init];
    [self _enqueueItems: items];
}

- (void) _collectionViewLayout: (NSCollectionViewLayout *) layout
      didInvalidateWithContext: (NSCollectionViewLayoutInvalidationContext *) context
{
    if (layout != _collectionViewLayout)
        return;
    // Elements that are invalidated one by one keep their items and views; only their attributes are asked for again. Observed on
    // macOS 10.14.4 and 26.7.3. Test: tests/appkit-collection-view-updates.m
    NSPoint adjustment = [context contentOffsetAdjustment];
    if (!NSEqualPoints(adjustment, NSZeroPoint)) {
        NSClipView *clip = [self _clipView];
        NSPoint origin = [clip bounds].origin;
        [clip scrollToPoint: [clip constrainScrollPoint: NSMakePoint(origin.x + adjustment.x, origin.y + adjustment.y)]];
    }
    _needsPrepareLayout = YES;
    [self setNeedsLayout: YES];
}

- (void) _prepareLayoutIfNeeded {
    if (_needsPrepareLayout && _collectionViewLayout != nil) {
        _needsPrepareLayout = NO;
        [_collectionViewLayout prepareLayout];
    }
}

- (NSClipView *) _clipView {
    NSView *superview = [self superview];
    return [superview isKindOfClass: [NSClipView class]] ? (NSClipView *) superview : nil;
}

// A new size may invalidate the layout; the layout decides
- (void) _willChangeToSize: (NSSize) size {
    if (_collectionViewLayout == nil || NSEqualSizes(size, [self frame].size))
        return;
    NSRect bounds = [self bounds];
    bounds.size = size;
    if ([_collectionViewLayout shouldInvalidateLayoutForBoundsChange: bounds])
        [_collectionViewLayout
            invalidateLayoutWithContext: [_collectionViewLayout invalidationContextForBoundsChange: bounds]];
}

- (void) setFrame: (NSRect) frame {
    [self _willChangeToSize: frame.size];
    [super setFrame: frame];
}

- (void) setFrameSize: (NSSize) size {
    [self _willChangeToSize: size];
    [super setFrameSize: size];
}

// Sizes the view for its content, then shows an item for each element of the layout in the visible rect: the items
// already shown keep their views, the others come from the data source, and the rest go back for reuse.
- (void) _layoutItems {
    // A nested pass would ask for items that this one, or the didEndDisplaying calls, are still dealing with
    if (_busyWithItems) {
        [self setNeedsLayout: YES];
        return;
    }
    _busyWithItems = YES;
    @try {
        [self _placeItems];
    } @finally {
        _busyWithItems = NO;
    }
}

- (void) _placeItems {
    if (_collectionViewLayout == nil)
        return;
    for (int pass = 0; pass < 3; pass++) {
        [self _prepareLayoutIfNeeded];
        NSClipView *clip = [self _clipView];
        // outside a clip view, constraints own the frame of a view laid out with them; sizing
        // it to the content would fight every layout pass and never settle.
        // Test: tests/appkit-collection-view-constrained-frame.m
        if (clip == nil && ![self translatesAutoresizingMaskIntoConstraints])
            break;
        NSSize content = [_collectionViewLayout collectionViewContentSize];
        NSSize size = clip != nil ? sizeInClipView(_collectionViewLayout, content, [clip bounds].size) : content;
        if (NSEqualSizes(size, [self frame].size))
            break;
        [self setFrameSize: size];
    }
    [self _prepareLayoutIfNeeded];

    NSArray *elements = [_collectionViewLayout layoutAttributesForElementsInRect: [self visibleRect]];
    // The data source, the delegate and the item views may reload or change the layout from inside this pass. Either
    // replaces _loadedItems, and this pass then stops and leaves the rest to the next one.
    if (_loadedItems == nil)
        _loadedItems = [[NSMutableDictionary alloc] init];
    NSMutableDictionary *loaded = [[_loadedItems retain] autorelease];
    // The items that leave go back for reuse first, so the data source gets them for the paths that come in
    NSMutableDictionary *leaving = [[loaded mutableCopy] autorelease];
    for (NSCollectionViewLayoutAttributes *attributes in elements)
        if (attributes.representedElementCategory == NSCollectionElementCategoryItem && attributes.indexPath != nil)
            [leaving removeObjectForKey: attributes.indexPath];
    [loaded removeObjectsForKeys: [leaving allKeys]];
    [self _enqueueItems: leaving];
    if (_loadedItems != loaded)
        return;
    NSMutableDictionary *shown = [NSMutableDictionary dictionary];
    NSMutableDictionary *zIndexes = [NSMutableDictionary dictionary];
    BOOL ordered = NO;
    for (NSCollectionViewLayoutAttributes *attributes in elements) {
        if (attributes.representedElementCategory != NSCollectionElementCategoryItem)
            continue;
        NSIndexPath *path = attributes.indexPath;
        if (path == nil || [shown objectForKey: path] != nil)
            continue;
        NSCollectionViewItem *item = [loaded objectForKey: path];
        if (item == nil) {
            item = _dataSource != nil ? [_dataSource collectionView: self itemForRepresentedObjectAtIndexPath: path]
                                      : [self itemAtIndex: path.item];
            if (![item isKindOfClass: [NSCollectionViewItem class]] || [item view] == nil)
                [NSException raise: NSInvalidArgumentException format: @"collection data source returned an invalid item"];
            if (_loadedItems != loaded) {
                // Never shown, so the delegate hears nothing about it
                [[item view] setHidden: YES];
                [self _queueItem: item];
                return;
            }
            [item _setCollectionView: self];
            // Recorded first, so that whatever removes it from here on also ends its display
            [loaded setObject: item forKey: path];
            // Sent before the item is added to the content:
            // developer.apple.com/documentation/appkit/nscollectionviewdelegate
            if ([_delegate respondsToSelector: @selector(collectionView:willDisplayItem:forRepresentedObjectAtIndexPath:)])
                [_delegate collectionView: self willDisplayItem: item forRepresentedObjectAtIndexPath: path];
            if (_loadedItems != loaded)
                return;
        }
        [shown setObject: item forKey: path];

        [item setSelected: [_selectionIndexPaths containsObject: path]];
        NSView *view = [item view];
        if ([view superview] != self)
            [self addSubview: view];
        [view setFrame: attributes.frame];
        [view setAlphaValue: attributes.alpha];
        [view setHidden: attributes.hidden];
        if ([item respondsToSelector: @selector(applyLayoutAttributes:)])
            [item applyLayoutAttributes: attributes];
        [zIndexes setObject: [NSNumber numberWithInteger: attributes.zIndex]
                     forKey: [NSValue valueWithNonretainedObject: view]];
        if (attributes.zIndex != 0)
            ordered = YES;
        // A view call above reloaded: the item is queued, keep it off screen
        if (_loadedItems != loaded) {
            [view setHidden: YES];
            return;
        }
    }

    _NSCollectionViewSupplementaryState *suppState = cvSuppState(self, NO);
    BOOL handlesSupp = [_dataSource respondsToSelector: @selector(collectionView:viewForSupplementaryElementOfKind:atIndexPath:)];
    if (suppState != nil && [suppState->shown count] > 0) {
        NSMutableDictionary *leavingSupp = [[suppState->shown mutableCopy] autorelease];
        if (handlesSupp) {
            for (NSCollectionViewLayoutAttributes *attributes in elements) {
                if (attributes.representedElementCategory != NSCollectionElementCategorySupplementaryView)
                    continue;
                if (attributes.indexPath != nil && attributes.representedElementKind != nil)
                    [leavingSupp removeObjectForKey: cvSuppIndexKey(attributes.representedElementKind, attributes.indexPath)];
            }
        }
        if ([leavingSupp count] > 0) {
            [suppState->shown removeObjectsForKeys: [leavingSupp allKeys]];
            [self _enqueueSupplementaryViews: leavingSupp];
        }
    }
    if (handlesSupp) {
        NSMutableDictionary *prevSupp = suppState != nil ? [[suppState->shown mutableCopy] autorelease] : nil;
        NSMutableDictionary *nextSupp = [NSMutableDictionary dictionary];
        for (NSCollectionViewLayoutAttributes *attributes in elements) {
            if (attributes.representedElementCategory != NSCollectionElementCategorySupplementaryView)
                continue;
            NSIndexPath *path = attributes.indexPath;
            NSString *kind = attributes.representedElementKind;
            if (path == nil || kind == nil)
                continue;
            NSString *skey = cvSuppIndexKey(kind, path);
            if ([nextSupp objectForKey: skey] != nil)
                continue;
            NSView *sview = prevSupp != nil ? [prevSupp objectForKey: skey] : nil;
            if (sview != nil) {
                [prevSupp removeObjectForKey: skey];
            } else {
                sview = [_dataSource collectionView: self
                    viewForSupplementaryElementOfKind: kind
                                          atIndexPath: path];
                if (_loadedItems != loaded)
                    return;
            }
            if (sview == nil)
                continue;
            [nextSupp setObject: sview forKey: skey];
            // Recorded first, so that whatever removes the element from here on also ends its display
            if (suppState == nil)
                suppState = cvSuppState(self, YES);
            [suppState->shown setObject: sview forKey: skey];
            if ([sview superview] != self) {
                if ([_delegate respondsToSelector: @selector(collectionView:willDisplaySupplementaryView:forElementKind:atIndexPath:)])
                    [_delegate collectionView: self willDisplaySupplementaryView: sview forElementKind: kind atIndexPath: path];
                if (_loadedItems != loaded)
                    return;
                [self addSubview: sview];
            }
            [sview setFrame: attributes.frame];
            [sview setAlphaValue: attributes.alpha];
            [sview setHidden: attributes.hidden];
            if ([sview respondsToSelector: @selector(applyLayoutAttributes:)])
                [(id) sview applyLayoutAttributes: attributes];
            [zIndexes setObject: [NSNumber numberWithInteger: attributes.zIndex]
                         forKey: [NSValue valueWithNonretainedObject: sview]];
            if (attributes.zIndex != 0)
                ordered = YES;
        }
        if (suppState != nil) // none was ever shown
            [suppState->shown setDictionary: nextSupp];
    }

    if (ordered)
        [self sortSubviewsUsingFunction: compareZIndex context: zIndexes];
    [self _placeBackgroundView];
    if (_prefetchDataSource != nil)
        [self _prefetchOutsideVisibleRect];
}

- (void) layout {
    [super layout];
    [self _layoutItems];
}

// Scrolling shows other elements, and a new clip view size may change the view's own
- (void) _clipViewDidChange: (NSNotification *) notification {
    [self setNeedsLayout: YES];
}

- (void) viewWillMoveToSuperview: (NSView *) superview {
    NSClipView *clip = [self _clipView];
    if (clip != nil) {
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center removeObserver: self name: NSViewBoundsDidChangeNotification object: clip];
        [center removeObserver: self name: NSViewFrameDidChangeNotification object: clip];
    }
    [super viewWillMoveToSuperview: superview];
}

- (void) viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    NSClipView *clip = [self _clipView];
    if (clip != nil) {
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [clip setPostsBoundsChangedNotifications: YES];
        [clip setPostsFrameChangedNotifications: YES];
        [center addObserver: self selector: @selector(_clipViewDidChange:) name: NSViewBoundsDidChangeNotification object: clip];
        [center addObserver: self selector: @selector(_clipViewDidChange:) name: NSViewFrameDidChangeNotification object: clip];
    }
    [self setNeedsLayout: YES];
}

// The items go back for reuse at once; the data source is asked again on the next layout pass
- (void)reloadData {
    if (_dataSource != nil && (![_dataSource respondsToSelector:@selector(collectionView:numberOfItemsInSection:)]
        || ![_dataSource respondsToSelector:@selector(collectionView:itemForRepresentedObjectAtIndexPath:)]))
        [NSException raise:NSInvalidArgumentException format:@"collection data source lacks required methods"];
    if (_collectionViewLayout != nil) {
        NSCollectionViewLayoutInvalidationContext *context =
            [[[[_collectionViewLayout class] invalidationContextClass] alloc] init];
        [context _setInvalidateEverything: YES];
        [context _setInvalidateDataSourceCounts: YES];
        [_collectionViewLayout invalidateLayoutWithContext: context];
        [context release];
    }
    _needsPrepareLayout = YES;
    [self setNeedsLayout: YES];
    [self _removeAllItems];
    _NSCollectionViewSupplementaryState *suppState = cvSuppState(self, NO);
    if (suppState != nil && [suppState->shown count] > 0) {
        [self _enqueueSupplementaryViews: [[suppState->shown copy] autorelease]];
        [suppState->shown removeAllObjects];
    }
    // QUIRK: any reload empties the selection. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
    // Test: appkit-collection-view-selection.m test_reload_drops_selection
    [self _setSelection: [NSSet set]];
    [self _setAnchor: nil lead: nil];
}

- (NSArray *) visibleItems {
    return [_loadedItems allValues];
}

- (NSSet *) indexPathsForVisibleItems {
    return [NSSet setWithArray: [_loadedItems allKeys]];
}

- (NSIndexPath *) indexPathForItem: (NSCollectionViewItem *) item {
    for (NSIndexPath *path in _loadedItems)
        if ([_loadedItems objectForKey: path] == item)
            return path;
    return nil;
}

- (NSIndexPath *) indexPathForItemAtPoint: (NSPoint) point {
    [self _prepareLayoutIfNeeded];
    NSArray *elements = [_collectionViewLayout layoutAttributesForElementsInRect: NSMakeRect(point.x, point.y, 1, 1)];
    for (NSCollectionViewLayoutAttributes *attributes in elements)
        if (attributes.representedElementCategory == NSCollectionElementCategoryItem &&
            NSPointInRect(point, attributes.frame))
            return attributes.indexPath;
    return nil;
}

- (NSCollectionViewLayoutAttributes *) layoutAttributesForItemAtIndexPath: (NSIndexPath *) indexPath {
    [self _prepareLayoutIfNeeded];
    return [_collectionViewLayout layoutAttributesForItemAtIndexPath: indexPath];
}

- (NSRect) frameForItemAtIndex: (NSUInteger) index {
    NSCollectionViewLayoutAttributes *attributes =
        [self layoutAttributesForItemAtIndexPath: [NSIndexPath indexPathForItem: index inSection: 0]];
    return attributes != nil ? attributes.frame : NSZeroRect;
}

// Scrolls the enclosing clip view so the items' frames are where the position asks; with no position, just visible
- (void) scrollToItemsAtIndexPaths: (NSSet *) indexPaths scrollPosition: (NSCollectionViewScrollPosition) position {
    NSRect target = NSZeroRect;
    for (NSIndexPath *path in indexPaths) {
        NSRect frame = [[self layoutAttributesForItemAtIndexPath: path] frame];
        target = NSIsEmptyRect(target) ? frame : NSUnionRect(target, frame);
    }
    if (NSIsEmptyRect(target))
        return;
    NSCollectionViewScrollPosition vertical = NSCollectionViewScrollPositionTop | NSCollectionViewScrollPositionBottom |
        NSCollectionViewScrollPositionCenteredVertically | NSCollectionViewScrollPositionNearestHorizontalEdge;
    NSCollectionViewScrollPosition horizontal = NSCollectionViewScrollPositionLeft | NSCollectionViewScrollPositionRight |
        NSCollectionViewScrollPositionCenteredHorizontally | NSCollectionViewScrollPositionLeadingEdge |
        NSCollectionViewScrollPositionTrailingEdge | NSCollectionViewScrollPositionNearestVerticalEdge;
    // NSCollectionViewScrollPositionNone names no edge to scroll to: nothing scrolls, even for an item out of view
    // (macOS 10.14.4 and 26.7.3; tests/appkit-collection-view-scroll-position-none.m)
    if ((position & (vertical | horizontal)) == 0)
        return;
    NSRect visible = [self visibleRect];
    NSPoint origin = visible.origin;
    if (position & NSCollectionViewScrollPositionTop)
        origin.y = NSMinY(target);
    else if (position & NSCollectionViewScrollPositionBottom)
        origin.y = NSMaxY(target) - NSHeight(visible);
    else if (position & NSCollectionViewScrollPositionCenteredVertically)
        origin.y = NSMidY(target) - NSHeight(visible) / 2;
    else if (position & NSCollectionViewScrollPositionNearestHorizontalEdge) {
        if (NSMinY(target) < NSMinY(visible))
            origin.y = NSMinY(target);
        else if (NSMaxY(target) > NSMaxY(visible))
            origin.y = NSMaxY(target) - NSHeight(visible);
    }
    if (position & (NSCollectionViewScrollPositionLeft | NSCollectionViewScrollPositionLeadingEdge))
        origin.x = NSMinX(target);
    else if (position & (NSCollectionViewScrollPositionRight | NSCollectionViewScrollPositionTrailingEdge))
        origin.x = NSMaxX(target) - NSWidth(visible);
    else if (position & NSCollectionViewScrollPositionCenteredHorizontally)
        origin.x = NSMidX(target) - NSWidth(visible) / 2;
    else if (position & NSCollectionViewScrollPositionNearestVerticalEdge) {
        if (NSMinX(target) < NSMinX(visible))
            origin.x = NSMinX(target);
        else if (NSMaxX(target) > NSMaxX(visible))
            origin.x = NSMaxX(target) - NSWidth(visible);
    }
    [self scrollPoint: origin];
}

- (NSView *) backgroundView {
    return _backgroundView;
}

- (void) setBackgroundView: (NSView *) view {
    if (view == _backgroundView)
        return;
    [_backgroundView removeFromSuperview];
    [view retain];
    [_backgroundView release];
    _backgroundView = view;
    [self _placeBackgroundView];
}

- (BOOL) backgroundViewScrollsWithContent {
    return _backgroundViewScrollsWithContent;
}

- (void) setBackgroundViewScrollsWithContent: (BOOL) flag {
    _backgroundViewScrollsWithContent = flag;
    [self _placeBackgroundView];
}

// Behind the items: over the whole content when it scrolls with it, otherwise over the visible part
- (void) _placeBackgroundView {
    if (_backgroundView == nil)
        return;
    if ([_backgroundView superview] != self)
        [self addSubview: _backgroundView positioned: NSWindowBelow relativeTo: nil];
    [_backgroundView setFrame: _backgroundViewScrollsWithContent ? [self bounds] : [self visibleRect]];
}

// The first background color fills the view when there is no background view
- (void) drawRect: (NSRect) dirtyRect {
    if (_backgroundView != nil)
        return;
    if ([_collectionViewLayout isKindOfClass: [NSCollectionViewGridLayout class]] &&
        [[(NSCollectionViewGridLayout *) _collectionViewLayout backgroundColors] count] != 0) {
        [(NSCollectionViewGridLayout *) _collectionViewLayout _drawGridBackgroundInRect: dirtyRect];
        return;
    }
    NSArray *colors = [self backgroundColors];
    if ([colors count] == 0)
        return;
    [[colors objectAtIndex: 0] setFill];
    NSRectFillUsingOperation(dirtyRect, NSCompositeSourceOver);
}

- (NSSet *) selectionIndexPaths {
    return _selectionIndexPaths ? [[_selectionIndexPaths retain] autorelease] : [NSSet set];
}

// Changes the selection and shows it on the visible items.
// QUIRK: the key-value notification for selectionIndexPaths comes from its setter only: selecting and deselecting
// by index path sends none. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
// Test: appkit-collection-view-selection.m test_kvo_notifies_selection
- (void) _setSelection: (NSSet *) selection {
    selection = [selection copy];
    [_selectionIndexPaths release];
    _selectionIndexPaths = selection;
    for (NSUInteger i = 0; i < [_contentItems count]; i++)
        [[_contentItems objectAtIndex: i] setSelected: [selection containsObject: [NSIndexPath indexPathForItem: i inSection: 0]]];
    for (NSIndexPath *path in _loadedItems)
        [[_loadedItems objectForKey: path] setSelected: [_selectionIndexPaths containsObject: path]];
}

- (void) setSelectionIndexPaths: (NSSet *) value {
    [self _setSelection: value != nil ? value : [NSSet set]];
}

// Documented not to consult the delegate; it works whether or not the view is selectable
- (void) selectItemsAtIndexPaths: (NSSet *) indexPaths scrollPosition: (NSCollectionViewScrollPosition) scrollPosition {
    [self _setSelection: [[self selectionIndexPaths] setByAddingObjectsFromSet: indexPaths]];
    if (scrollPosition != NSCollectionViewScrollPositionNone)
        [self scrollToItemsAtIndexPaths: indexPaths scrollPosition: scrollPosition];
}

- (void) deselectItemsAtIndexPaths: (NSSet *) indexPaths {
    NSMutableSet *selection = [[[self selectionIndexPaths] mutableCopy] autorelease];
    [selection minusSet: indexPaths];
    [self _setSelection: selection];
}

- (NSSet *) _allIndexPaths {
    NSMutableSet *paths = [NSMutableSet set];
    NSInteger sections = [self numberOfSections];
    for (NSInteger section = 0; section < sections; section++) {
        NSInteger count = [self numberOfItemsInSection: section];
        for (NSInteger item = 0; item < count; item++)
            [paths addObject: [NSIndexPath indexPathForItem: item inSection: section]];
    }
    return paths;
}

// A selection made by the user: the delegate may narrow it and is told what changed. Without `extend` the paths
// replace the selection; without multiple selection only one path is kept.
- (void) _userSelectIndexPaths: (NSSet *) paths byExtending: (BOOL) extend {
    if (!_isSelectable || [paths count] == 0)
        return;
    if (!_allowsMultipleSelection) {
        paths = [NSSet setWithObject: [paths anyObject]];
        extend = NO;
    }
    NSMutableSet *selecting = [[paths mutableCopy] autorelease];
    [selecting minusSet: [self selectionIndexPaths]];
    if ([selecting count] > 0 && [_delegate respondsToSelector: @selector(collectionView:shouldSelectItemsAtIndexPaths:)])
        selecting = [[[_delegate collectionView: self shouldSelectItemsAtIndexPaths: selecting] mutableCopy] autorelease];

    NSMutableSet *deselecting = [NSMutableSet set];
    if (!extend) {
        [deselecting unionSet: [self selectionIndexPaths]];
        [deselecting minusSet: paths];
        if ([deselecting count] > 0 &&
            [_delegate respondsToSelector: @selector(collectionView:shouldDeselectItemsAtIndexPaths:)])
            deselecting = [[[_delegate collectionView: self shouldDeselectItemsAtIndexPaths: deselecting] mutableCopy]
                autorelease];
    }
    if ([selecting count] == 0 && [deselecting count] == 0)
        return;

    NSMutableSet *selection = [[[self selectionIndexPaths] mutableCopy] autorelease];
    [selection minusSet: deselecting];
    [selection unionSet: selecting];
    if (!_allowsMultipleSelection && [selection count] > 1)
        return;
    if (!self.allowsEmptySelection && [selection count] == 0)
        return;
    [self setSelectionIndexPaths: selection];
    if ([deselecting count] > 0 && [_delegate respondsToSelector: @selector(collectionView:didDeselectItemsAtIndexPaths:)])
        [_delegate collectionView: self didDeselectItemsAtIndexPaths: deselecting];
    if ([selecting count] > 0 && [_delegate respondsToSelector: @selector(collectionView:didSelectItemsAtIndexPaths:)])
        [_delegate collectionView: self didSelectItemsAtIndexPaths: selecting];
}

- (void) _userDeselectIndexPaths: (NSSet *) paths {
    NSMutableSet *deselecting = [[paths mutableCopy] autorelease];
    [deselecting intersectSet: [self selectionIndexPaths]];
    if ([deselecting count] > 0 && [_delegate respondsToSelector: @selector(collectionView:shouldDeselectItemsAtIndexPaths:)])
        deselecting = [[[_delegate collectionView: self shouldDeselectItemsAtIndexPaths: deselecting] mutableCopy]
            autorelease];
    if ([deselecting count] == 0)
        return;
    NSMutableSet *selection = [[[self selectionIndexPaths] mutableCopy] autorelease];
    [selection minusSet: deselecting];
    if (!self.allowsEmptySelection && [selection count] == 0)
        return;
    [self setSelectionIndexPaths: selection];
    if ([_delegate respondsToSelector: @selector(collectionView:didDeselectItemsAtIndexPaths:)])
        [_delegate collectionView: self didDeselectItemsAtIndexPaths: deselecting];
}

- (void) _setAnchor: (NSIndexPath *) anchor lead: (NSIndexPath *) lead {
    [anchor retain];
    [_selectionAnchor release];
    _selectionAnchor = anchor;
    [lead retain];
    [_selectionLead release];
    _selectionLead = lead;
}

// The delegate's part in a selection the user makes. These return what the delegate allows.
- (NSSet *) _askSelect: (NSSet *) paths {
    if ([paths count] > 0 && [_delegate respondsToSelector: @selector(collectionView:shouldSelectItemsAtIndexPaths:)])
        return [_delegate collectionView: self shouldSelectItemsAtIndexPaths: paths];
    return paths;
}

- (void) _tellSelected: (NSSet *) paths {
    if ([paths count] > 0 && [_delegate respondsToSelector: @selector(collectionView:didSelectItemsAtIndexPaths:)])
        [_delegate collectionView: self didSelectItemsAtIndexPaths: paths];
}

- (NSSet *) _askDeselect: (NSSet *) paths {
    if ([paths count] > 0 && [_delegate respondsToSelector: @selector(collectionView:shouldDeselectItemsAtIndexPaths:)])
        return [_delegate collectionView: self shouldDeselectItemsAtIndexPaths: paths];
    return paths;
}

- (void) _tellDeselected: (NSSet *) paths {
    if ([paths count] > 0 && [_delegate respondsToSelector: @selector(collectionView:didDeselectItemsAtIndexPaths:)])
        [_delegate collectionView: self didDeselectItemsAtIndexPaths: paths];
}

// Asks, changes the selection and tells. Returns what was selected or deselected.
- (NSSet *) _userAdd: (NSSet *) paths {
    NSMutableSet *adding = [[paths mutableCopy] autorelease];
    [adding minusSet: [self selectionIndexPaths]];
    NSSet *allowed = [self _askSelect: adding];
    if ([allowed count] > 0) {
        [self setSelectionIndexPaths: [[self selectionIndexPaths] setByAddingObjectsFromSet: allowed]];
        [self _tellSelected: allowed];
    }
    return allowed;
}

- (NSSet *) _userRemove: (NSSet *) paths {
    NSSet *allowed = [self _askDeselect: paths];
    if ([allowed count] > 0) {
        NSMutableSet *selection = [[[self selectionIndexPaths] mutableCopy] autorelease];
        [selection minusSet: allowed];
        [self setSelectionIndexPaths: selection];
        [self _tellDeselected: allowed];
    }
    return allowed;
}

// The delegate may narrow the paths; the visible items among the rest take the state
- (NSSet *) _highlightIndexPaths: (NSSet *) paths state: (NSCollectionViewItemHighlightState) state {
    if ([paths count] == 0)
        return paths;
    if ([_delegate respondsToSelector: @selector(collectionView:shouldChangeItemsAtIndexPaths:toHighlightState:)])
        paths = [_delegate collectionView: self shouldChangeItemsAtIndexPaths: paths toHighlightState: state];
    for (NSIndexPath *path in paths)
        [[_loadedItems objectForKey: path] setHighlightState: state];
    if ([paths count] > 0 &&
        [_delegate respondsToSelector: @selector(collectionView:didChangeItemsAtIndexPaths:toHighlightState:)])
        [_delegate collectionView: self didChangeItemsAtIndexPaths: paths toHighlightState: state];
    return paths;
}

- (NSEvent *) _nextTrackingEvent {
    return [NSApp nextEventMatchingMask: NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged
                              untilDate: [NSDate distantFuture]
                                 inMode: NSEventTrackingRunLoopMode
                                dequeue: YES];
}

- (NSSet *) _itemIndexPathsInRect: (NSRect) rect {
    NSMutableSet *paths = [NSMutableSet set];
    for (NSCollectionViewLayoutAttributes *attributes in [_collectionViewLayout layoutAttributesForElementsInRect: rect])
        if (attributes.representedElementCategory == NSCollectionElementCategoryItem && attributes.indexPath != nil &&
            NSIntersectsRect(attributes.frame, rect))
            [paths addObject: attributes.indexPath];
    return paths;
}

- (BOOL) acceptsFirstResponder {
    return _isSelectable;
}

// A click on an item highlights it until the mouse goes up, then changes the selection in the order (and with the
// delegate calls) both Macs use (darling's tests/collection-view.md): ⌘ toggles the item, shift adds it, a plain click
// selects only it. When the delegate can provide the items' data, moving the mouse far enough drags the selection,
// after making the change the click would.
// QUIRK: a plain click on an item that is already selected changes nothing and calls no delegate method, even when
// other items are selected too. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
// Test: appkit-collection-view-mouse.m test_click_selected_item_changes_nothing
- (void) _clickItemAtIndexPath: (NSIndexPath *) path
                        toggle: (BOOL) toggle
                        extend: (BOOL) extend
                         event: (NSEvent *) down
{
    BOOL wasSelected = [[self selectionIndexPaths] containsObject: path];
    BOOL changes = toggle || extend || !wasSelected;
    BOOL deselect = toggle && wasSelected;
    if (changes)
        [self _highlightIndexPaths: [NSSet setWithObject: path]
                             state: deselect ? NSCollectionViewItemHighlightForDeselection
                                             : NSCollectionViewItemHighlightForSelection];

    BOOL draggable = !deselect && [self _delegateProvidesDragData];
    NSPoint start = [down locationInWindow];
    for (;;) {
        NSEvent *event = [self _nextTrackingEvent];
        if ([event type] == NSEventTypeLeftMouseUp)
            break;
        NSPoint point = [event locationInWindow];
        if (!draggable || MAX(fabs(point.x - start.x), fabs(point.y - start.y)) < dragThreshold)
            continue;
        if (changes) {
            [self _changeSelectionForClickAtIndexPath: path toggle: toggle extend: extend wasSelected: wasSelected];
            changes = NO;
        }
        if ([self _dragSelectionWithEvent: down])
            return;
    }
    if (changes)
        [self _changeSelectionForClickAtIndexPath: path toggle: toggle extend: extend wasSelected: wasSelected];
}

- (void) _changeSelectionForClickAtIndexPath: (NSIndexPath *) path
                                      toggle: (BOOL) toggle
                                      extend: (BOOL) extend
                                 wasSelected: (BOOL) wasSelected
{
    NSSet *clicked = [NSSet setWithObject: path];
    BOOL unhighlighted = NO;
    if (toggle && wasSelected) {
        if (self.allowsEmptySelection || [[self selectionIndexPaths] count] > 1)
            [self _userRemove: clicked];
    } else if (_allowsMultipleSelection && (toggle || extend))
        [self _userAdd: clicked];
    else if (_allowsMultipleSelection) {
        NSMutableSet *others = [[[self selectionIndexPaths] mutableCopy] autorelease];
        [others removeObject: path];
        if ([others count] > 0) {
            [self _highlightIndexPaths: others state: NSCollectionViewItemHighlightForDeselection];
            [self _userRemove: others];
            [self _highlightIndexPaths: others state: NSCollectionViewItemHighlightNone];
        }
        [self _userAdd: clicked];
    } else if (!wasSelected) {
        // One item at most: the new one is selected first, then the old one deselected
        NSMutableSet *others = [[[self selectionIndexPaths] mutableCopy] autorelease];
        [others removeObject: path];
        NSSet *allowed = [self _askSelect: clicked];
        if ([allowed count] > 0) {
            [self setSelectionIndexPaths: clicked];
            [self _tellSelected: clicked];
            [self _highlightIndexPaths: clicked state: NSCollectionViewItemHighlightNone];
            unhighlighted = YES;
            if ([others count] > 0) {
                [self _tellDeselected: [self _askDeselect: others]];
                [self _highlightIndexPaths: others state: NSCollectionViewItemHighlightNone];
            }
        }
    }
    if (!unhighlighted)
        [self _highlightIndexPaths: clicked state: NSCollectionViewItemHighlightNone];
    if ([[self selectionIndexPaths] containsObject: path])
        [self _setAnchor: path lead: path];
}

// A drag from the background selects the items a rectangle covers. Without modifiers the selection is emptied first,
// as a click on the background does. With ⌘, a band that first reaches a selected item deselects what it covers.
- (void) _rubberBandFrom: (NSPoint) start toggle: (BOOL) toggle extend: (BOOL) extend {
    if (!toggle && !extend && self.allowsEmptySelection) {
        NSSet *selected = [self selectionIndexPaths];
        if ([selected count] > 0) {
            [self _userRemove: selected];
            [self _highlightIndexPaths: selected state: NSCollectionViewItemHighlightNone];
        }
    }
    if (!_allowsMultipleSelection) {
        while ([[self _nextTrackingEvent] type] != NSEventTypeLeftMouseUp)
            ;
        return;
    }

    _NSCollectionViewRubberBand *band = [[[_NSCollectionViewRubberBand alloc] initWithFrame: NSZeroRect] autorelease];
    [self addSubview: band positioned: NSWindowAbove relativeTo: nil];
    NSMutableSet *covered = [NSMutableSet set];
    NSCollectionViewItemHighlightState state = NSCollectionViewItemHighlightNone;
    for (;;) {
        NSEvent *event = [self _nextTrackingEvent];
        NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
        NSRect rect = NSMakeRect(MIN(start.x, point.x), MIN(start.y, point.y), fabs(point.x - start.x),
                                 fabs(point.y - start.y));
        if ([event type] == NSEventTypeLeftMouseDragged)
            [self autoscroll: event];
        [band setFrame: rect];
        [self setNeedsDisplayInRect: NSInsetRect(NSUnionRect(rect, [band frame]), -2, -2)];

        NSSet *inside = [self _itemIndexPathsInRect: rect];
        if (state == NSCollectionViewItemHighlightNone && [inside count] > 0)
            state = toggle && [inside intersectsSet: [self selectionIndexPaths]]
                        ? NSCollectionViewItemHighlightForDeselection
                        : NSCollectionViewItemHighlightForSelection;
        NSMutableSet *added = [[inside mutableCopy] autorelease];
        [added minusSet: covered];
        NSMutableSet *removed = [[covered mutableCopy] autorelease];
        [removed minusSet: inside];
        if ([removed count] > 0) {
            [self _highlightIndexPaths: removed state: NSCollectionViewItemHighlightNone];
            [covered minusSet: removed];
        }
        if ([added count] > 0) {
            [self _highlightIndexPaths: added state: state];
            [covered unionSet: added];
        }
        if ([event type] == NSEventTypeLeftMouseUp)
            break;
    }
    [band removeFromSuperview];

    if ([covered count] == 0)
        return;
    if (state == NSCollectionViewItemHighlightForDeselection)
        [self _userRemove: covered];
    else {
        NSSet *allowed = [self _askSelect: covered];
        if ([allowed count] > 0) {
            [self setSelectionIndexPaths: [[self selectionIndexPaths] setByAddingObjectsFromSet: allowed]];
            [self _tellSelected: allowed];
        }
    }
    [self _highlightIndexPaths: covered state: NSCollectionViewItemHighlightNone];
}

- (void) mouseDown: (NSEvent *) event {
    if (!_isSelectable) {
        [super mouseDown: event];
        return;
    }
    if ([[self window] firstResponder] != self)
        [[self window] makeFirstResponder: self];
    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    NSEventModifierFlags flags = [event modifierFlags];
    BOOL toggle = (flags & NSEventModifierFlagCommand) != 0, extend = (flags & NSEventModifierFlagShift) != 0;
    NSIndexPath *path = [self indexPathForItemAtPoint: point];
    if (path != nil) {
        // The first click selected the item; a double click is the item's (or its view's) to handle
        if ([event clickCount] > 1)
            return;
        [self _clickItemAtIndexPath: path toggle: toggle extend: extend event: event];
    } else
        [self _rubberBandFrom: point toggle: toggle extend: extend];
}

- (void) keyDown: (NSEvent *) event {
    if (_isSelectable)
        [self interpretKeyEvents: [NSArray arrayWithObject: event]];
    else
        [super keyDown: event];
}

typedef enum { MoveLeft, MoveRight, MoveUp, MoveDown } MoveDirection;

// The item next to the given one on screen: within its row for left and right, in the nearest row above or below
// (the item whose middle is closest) for up and down
- (NSIndexPath *) _indexPathFrom: (NSIndexPath *) from direction: (MoveDirection) direction {
    NSRect current = [[self layoutAttributesForItemAtIndexPath: from] frame];
    if (NSIsEmptyRect(current))
        return nil;
    NSRect bounds = [self bounds];
    NSRect search;
    switch (direction) {
    case MoveLeft:
        search = NSMakeRect(NSMinX(bounds), NSMinY(current), NSMinX(current) - NSMinX(bounds), NSHeight(current));
        break;
    case MoveRight:
        search = NSMakeRect(NSMaxX(current), NSMinY(current), NSMaxX(bounds) - NSMaxX(current), NSHeight(current));
        break;
    case MoveUp:
        search = NSMakeRect(NSMinX(bounds), NSMinY(bounds), NSWidth(bounds), NSMinY(current) - NSMinY(bounds));
        break;
    default:
        search = NSMakeRect(NSMinX(bounds), NSMaxY(current), NSWidth(bounds), NSMaxY(bounds) - NSMaxY(current));
        break;
    }
    NSArray *elements = [_collectionViewLayout layoutAttributesForElementsInRect: search];
    NSCollectionViewLayoutAttributes *best = nil;
    for (NSCollectionViewLayoutAttributes *a in elements) {
        if (a.representedElementCategory != NSCollectionElementCategoryItem || [a.indexPath isEqual: from])
            continue;
        NSRect frame = a.frame;
        switch (direction) {
        case MoveLeft:
            if (NSMaxX(frame) <= NSMinX(current) && NSMaxY(frame) > NSMinY(current) && NSMinY(frame) < NSMaxY(current) &&
                (best == nil || NSMaxX(frame) > NSMaxX(best.frame)))
                best = a;
            break;
        case MoveRight:
            if (NSMinX(frame) >= NSMaxX(current) && NSMaxY(frame) > NSMinY(current) && NSMinY(frame) < NSMaxY(current) &&
                (best == nil || NSMinX(frame) < NSMinX(best.frame)))
                best = a;
            break;
        case MoveUp:
            if (NSMaxY(frame) <= NSMinY(current) &&
                (best == nil || NSMaxY(frame) > NSMaxY(best.frame) ||
                 (NSMaxY(frame) == NSMaxY(best.frame) &&
                  fabs(NSMidX(frame) - NSMidX(current)) < fabs(NSMidX(best.frame) - NSMidX(current)))))
                best = a;
            break;
        default:
            if (NSMinY(frame) >= NSMaxY(current) &&
                (best == nil || NSMinY(frame) < NSMinY(best.frame) ||
                 (NSMinY(frame) == NSMinY(best.frame) &&
                  fabs(NSMidX(frame) - NSMidX(current)) < fabs(NSMidX(best.frame) - NSMidX(current)))))
                best = a;
            break;
        }
    }
    return best.indexPath;
}

// Every index path from one to the other, both included, in index order
- (NSSet *) _indexPathsFrom: (NSIndexPath *) first to: (NSIndexPath *) last {
    if ([first compare: last] == NSOrderedDescending) {
        NSIndexPath *swap = first;
        first = last;
        last = swap;
    }
    NSMutableSet *paths = [NSMutableSet set];
    for (NSInteger section = first.section; section <= last.section; section++) {
        NSInteger count = [self numberOfItemsInSection: section];
        NSInteger start = section == first.section ? first.item : 0;
        NSInteger end = section == last.section ? last.item : count - 1;
        for (NSInteger item = start; item <= end && item < count; item++)
            [paths addObject: [NSIndexPath indexPathForItem: item inSection: section]];
    }
    return paths;
}

// An arrow key: the selection moves to the next item, deselecting first; with shift it becomes the range from where
// it started to the new item (both Macs, darling's tests/collection-view.md)
- (void) _moveSelection: (MoveDirection) direction extend: (BOOL) extend {
    NSSet *selection = [self selectionIndexPaths];
    if (!_isSelectable || [selection count] == 0)
        return;
    NSIndexPath *lead = _selectionLead;
    if (lead == nil || ![selection containsObject: lead])
        lead = [[[selection allObjects] sortedArrayUsingSelector: @selector(compare:)] lastObject];
    NSIndexPath *target = [self _indexPathFrom: lead direction: direction];
    if (target == nil)
        return;

    if (extend && _allowsMultipleSelection) {
        NSIndexPath *anchor = _selectionAnchor;
        if (anchor == nil || ![selection containsObject: anchor])
            anchor = lead;
        NSSet *range = [self _indexPathsFrom: anchor to: target];
        NSMutableSet *leaving = [[[self _indexPathsFrom: anchor to: lead] mutableCopy] autorelease];
        [leaving minusSet: range];
        [leaving intersectSet: selection];
        [self _userRemove: leaving];
        [self _userAdd: range];
        [self _setAnchor: anchor lead: target];
    } else {
        NSMutableSet *others = [[selection mutableCopy] autorelease];
        [others removeObject: target];
        [self _userRemove: others];
        [self _userAdd: [NSSet setWithObject: target]];
        [self _setAnchor: target lead: target];
    }
    [self scrollToItemsAtIndexPaths: [NSSet setWithObject: target]
                     scrollPosition: NSCollectionViewScrollPositionNearestHorizontalEdge];
}

- (void) moveLeft: (id) sender {
    [self _moveSelection: MoveLeft extend: NO];
}
- (void) moveRight: (id) sender {
    [self _moveSelection: MoveRight extend: NO];
}
- (void) moveUp: (id) sender {
    [self _moveSelection: MoveUp extend: NO];
}
- (void) moveDown: (id) sender {
    [self _moveSelection: MoveDown extend: NO];
}
- (void) moveLeftAndModifySelection: (id) sender {
    [self _moveSelection: MoveLeft extend: YES];
}
- (void) moveRightAndModifySelection: (id) sender {
    [self _moveSelection: MoveRight extend: YES];
}
- (void) moveUpAndModifySelection: (id) sender {
    [self _moveSelection: MoveUp extend: YES];
}
- (void) moveDownAndModifySelection: (id) sender {
    [self _moveSelection: MoveDown extend: YES];
}

// Only when the view is selectable and allows multiple selection (the documented contract; both Macs agree)
- (IBAction) selectAll: (id) sender {
    if (!_allowsMultipleSelection)
        return;
    [self _userSelectIndexPaths: [self _allIndexPaths] byExtending: YES];
}

- (IBAction) deselectAll: (id) sender {
    [self _userDeselectIndexPaths: [self selectionIndexPaths]];
}

#pragma mark - Dragging source

- (BOOL) _delegateProvidesDragData {
    return [_delegate respondsToSelector: @selector(collectionView:pasteboardWriterForItemAtIndexPath:)] ||
           [_delegate respondsToSelector: @selector(collectionView:writeItemsAtIndexPaths:toPasteboard:)];
}

static NSInteger compareIndexPaths(id first, id second, void *context)
{
    return [(NSIndexPath *) first compare: (NSIndexPath *) second];
}

// Where an item is dragged from: its view where it shows, or where the layout puts it
- (NSRect) _draggingFrameForItemAtIndexPath: (NSIndexPath *) path {
    NSCollectionViewItem *item = [_loadedItems objectForKey: path];
    if ([item view] != nil && [[item view] superview] == self)
        return [[item view] frame];
    return [self layoutAttributesForItemAtIndexPath: path].frame;
}

// A picture of an item's view, or nil when it isn't shown
- (NSImage *) _draggingImageForItemAtIndexPath: (NSIndexPath *) path {
    NSView *view = [[_loadedItems objectForKey: path] view];
    NSRect bounds = [view bounds];
    if (view == nil || NSIsEmptyRect(bounds))
        return nil;
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: bounds];
    if (rep == nil)
        return nil;
    [view cacheDisplayInRect: bounds toBitmapImageRep: rep];
    NSImage *image = [[[NSImage alloc] initWithSize: bounds.size] autorelease];
    [image addRepresentation: rep];
    return image;
}

// Starts dragging the selected items if the delegate lets them be dragged and provides their data: one dragging
// item per item with a pasteboard writer, in index path order, framed where the item is. Returns whether it did.
- (BOOL) _dragSelectionWithEvent: (NSEvent *) down {
    NSSet *selection = [self selectionIndexPaths];
    if ([selection count] == 0)
        return NO;
    if ([_delegate respondsToSelector: @selector(collectionView:canDragItemsAtIndexPaths:withEvent:)] &&
        ![_delegate collectionView: self canDragItemsAtIndexPaths: selection withEvent: down])
        return NO;
    NSArray *paths = [[selection allObjects] sortedArrayUsingFunction: compareIndexPaths context: NULL];

    NSMutableArray *items = [NSMutableArray array];
    NSMutableSet *dragged = [NSMutableSet set];
    BOOL writers = [_delegate respondsToSelector: @selector(collectionView:pasteboardWriterForItemAtIndexPath:)];
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSPasteboardNameDrag];
    if (!writers && ![_delegate collectionView: self writeItemsAtIndexPaths: selection toPasteboard: pasteboard])
        return NO;
    if (!writers && [_delegate respondsToSelector: @selector(collectionView:draggingImageForItemsAtIndexPaths:withEvent:offset:)]) {
        NSPoint offset = NSZeroPoint;
        NSImage *image = [_delegate collectionView: self draggingImageForItemsAtIndexPaths: selection withEvent: down offset: &offset];
        if (image != nil) {
            NSPoint location = [self convertPoint: [down locationInWindow] fromView: nil];
            [_draggedIndexPaths release];
            _draggedIndexPaths = [selection copy];
            [self dragImage: image
                         at: NSDraggingImageOriginInFlippedView(location, [image size], offset)
                     offset: NSZeroSize
                      event: down
                 pasteboard: pasteboard
                     source: self
                  slideBack: YES];
            return YES;
        }
    }
    for (NSIndexPath *path in paths) {
        id<NSPasteboardWriting> writer = nil;
        if (writers && (writer = [_delegate collectionView: self pasteboardWriterForItemAtIndexPath: path]) == nil)
            continue;
        NSRect frame = [self _draggingFrameForItemAtIndexPath: path];
        if (NSIsEmptyRect(frame))
            continue;
        NSDraggingItem *item = [[[NSDraggingItem alloc] initWithPasteboardWriter: writer] autorelease];
        [item setDraggingFrame: frame contents: [self _draggingImageForItemAtIndexPath: path]];
        [items addObject: item];
        [dragged addObject: path];
    }
    if ([items count] == 0)
        return NO;

    [_draggedIndexPaths release];
    _draggedIndexPaths = [dragged copy];
    if (writers)
        [self beginDraggingSessionWithItems: items event: down source: self];
    else {
        // The delegate wrote the data itself: the items only show what is dragged
        NSDraggingSession *session = [[[NSDraggingSession alloc] _initWithItems: items
                                                                           view: self
                                                                          event: down
                                                                         source: self
                                                                     pasteboard: pasteboard] autorelease];
        [session _scheduleStart];
    }
    return YES;
}

- (void) setDraggingSourceOperationMask: (NSDragOperation) mask forLocal: (BOOL) localDestination {
    if (localDestination)
        _localDragMaskInverted = ~mask;
    else
        _outsideDragMask = mask;
}

// Every operation within the application and none outside it until set (the documented default; both Macs agree)
- (NSDragOperation) draggingSession: (NSDraggingSession *) session
    sourceOperationMaskForDraggingContext: (NSDraggingContext) context
{
    return context == NSDraggingContextWithinApplication ? ~_localDragMaskInverted : _outsideDragMask;
}

- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL) local {
    return local ? ~_localDragMaskInverted : _outsideDragMask;
}

- (void) draggingSession: (NSDraggingSession *) session willBeginAtPoint: (NSPoint) screenPoint {
    if ([_delegate respondsToSelector: @selector(collectionView:draggingSession:willBeginAtPoint:forItemsAtIndexPaths:)])
        [_delegate collectionView: self
                  draggingSession: session
                 willBeginAtPoint: screenPoint
             forItemsAtIndexPaths: _draggedIndexPaths];
}

- (void) draggingSession: (NSDraggingSession *) session
            endedAtPoint: (NSPoint) screenPoint
               operation: (NSDragOperation) operation
{
    if ([_delegate respondsToSelector: @selector(collectionView:draggingSession:endedAtPoint:dragOperation:)])
        [_delegate collectionView: self draggingSession: session endedAtPoint: screenPoint dragOperation: operation];
    [_draggedIndexPaths release];
    _draggedIndexPaths = nil;
}

#pragma mark - Drop target

// Shows where a drop would go: the item it would go on as the drop target, or a bar in the gap it would go to
- (void) _showDropAtIndexPath: (NSIndexPath *) path operation: (NSCollectionViewDropOperation) operation {
    NSCollectionViewItem *target =
        path != nil && operation == NSCollectionViewDropOn ? [_loadedItems objectForKey: path] : nil;
    if (target != _dropTargetItem) {
        if (_dropTargetItem.highlightState == NSCollectionViewItemHighlightAsDropTarget)
            _dropTargetItem.highlightState = NSCollectionViewItemHighlightNone;
        [_dropTargetItem release];
        _dropTargetItem = [target retain];
        _dropTargetItem.highlightState = NSCollectionViewItemHighlightAsDropTarget;
    }

    NSCollectionViewLayoutAttributes *gap = nil;
    if (path != nil && operation == NSCollectionViewDropBefore)
        gap = [_collectionViewLayout layoutAttributesForInterItemGapBeforeIndexPath: path];
    if (gap == nil || NSIsEmptyRect(gap.frame)) {
        [_dropGapIndicator removeFromSuperview];
        [_dropGapIndicator release];
        _dropGapIndicator = nil;
        return;
    }
    if (_dropGapIndicator == nil)
        _dropGapIndicator = [[_NSCollectionViewDropGapIndicator alloc] initWithFrame: gap.frame];
    else
        [_dropGapIndicator setFrame: gap.frame];
    if ([_dropGapIndicator superview] != self)
        [self addSubview: _dropGapIndicator positioned: NSWindowAbove relativeTo: nil];
    [_dropGapIndicator setNeedsDisplay: YES];
}

- (void) _setDropIndexPath: (NSIndexPath *) path
                 operation: (NSCollectionViewDropOperation) operation
             dragOperation: (NSDragOperation) dragOperation
{
    [path retain];
    [_dropIndexPath release];
    _dropIndexPath = path;
    _dropOperation = operation;
    _dropDragOperation = dragOperation;
    [self _showDropAtIndexPath: dragOperation != NSDragOperationNone ? path : nil operation: operation];
}

// Proposes the drop the layout finds at the drag's location (on an item, or before the item after a gap) and lets
// the delegate validate or change it
- (NSDragOperation) _validateDrop: (id<NSDraggingInfo>) info {
    NSIndexPath *path = nil;
    NSCollectionViewDropOperation operation = NSCollectionViewDropOn;
    NSDragOperation result = NSDragOperationNone;
    if ([_delegate respondsToSelector: @selector(collectionView:validateDrop:proposedIndexPath:dropOperation:)]) {
        [self _prepareLayoutIfNeeded];
        NSPoint point = [self convertPoint: [info draggingLocation] fromView: nil];
        NSCollectionViewLayoutAttributes *target = [_collectionViewLayout layoutAttributesForDropTargetAtPoint: point];
        if (target.indexPath != nil) {
            path = target.indexPath;
            operation = target.representedElementCategory == NSCollectionElementCategoryItem ? NSCollectionViewDropOn
                                                                                              : NSCollectionViewDropBefore;
            result = [_delegate collectionView: self
                                  validateDrop: info
                             proposedIndexPath: &path
                                 dropOperation: &operation];
        }
    }
    [self _setDropIndexPath: path operation: operation dragOperation: result];
    return result;
}

- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) info {
    return [self _validateDrop: info];
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) info {
    return [self _validateDrop: info];
}

- (void) draggingExited: (id<NSDraggingInfo>) info {
    [self _setDropIndexPath: nil operation: NSCollectionViewDropOn dragOperation: NSDragOperationNone];
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>) info {
    return YES;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) info {
    if (_dropDragOperation == NSDragOperationNone || _dropIndexPath == nil ||
        ![_delegate respondsToSelector: @selector(collectionView:acceptDrop:indexPath:dropOperation:)])
        return NO;
    return [_delegate collectionView: self
                          acceptDrop: info
                           indexPath: _dropIndexPath
                       dropOperation: (NSCollectionViewDropOperation) _dropOperation];
}

// QUIRK: the drop target stays shown through performDragOperation: and concludeDragOperation: and goes at
// draggingEnded:. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
// Test: appkit-collection-view-drag.m test_drop_target_highlight
- (void) concludeDragOperation: (id<NSDraggingInfo>) info {
}

- (void) draggingEnded: (id<NSDraggingInfo>) info {
    [self _setDropIndexPath: nil operation: NSCollectionViewDropOn dragOperation: NSDragOperationNone];
}

- (void) registerClass: (Class) itemClass forItemWithIdentifier: (NSString *) identifier {
    if (_itemClasses == nil)
        _itemClasses = [[NSMutableDictionary alloc] init];
    if (itemClass != Nil) {
        [_itemClasses setObject: itemClass forKey: identifier];
        [_itemNibs removeObjectForKey: identifier];
    } else
        [_itemClasses removeObjectForKey: identifier];
}

- (void) registerNib: (NSNib *) nib forItemWithIdentifier: (NSString *) identifier {
    if (_itemNibs == nil)
        _itemNibs = [[NSMutableDictionary alloc] init];
    if (nib != nil) {
        [_itemNibs setObject: nib forKey: identifier];
        [_itemClasses removeObjectForKey: identifier];
    } else
        [_itemNibs removeObjectForKey: identifier];
}

// A hidden item made for the same identifier is reused (after -prepareForReuse); otherwise a new one comes from the
// class or nib registered for the identifier
- (NSCollectionViewItem *) makeItemWithIdentifier: (NSString *) identifier
                                     forIndexPath: (NSIndexPath *) indexPath
{
    NSMutableArray *queue = [_reuseQueues objectForKey: identifier];
    if ([queue count] > 0) {
        NSCollectionViewItem *item = [[[queue objectAtIndex: 0] retain] autorelease];
        [queue removeObjectAtIndex: 0];
        [item prepareForReuse];
        return item;
    }

    NSCollectionViewItem *item = nil;
    Class itemClass = [_itemClasses objectForKey: identifier];
    NSNib *nib = [_itemNibs objectForKey: identifier];
    if (itemClass != Nil)
        item = [[[itemClass alloc] init] autorelease];
    else if (nib != nil) {
        NSArray *objects = nil;
        if ([nib instantiateWithOwner: nil topLevelObjects: &objects])
            for (id object in objects)
                if ([object isKindOfClass: [NSCollectionViewItem class]]) {
                    item = object;
                    break;
                }
        if (item == nil)
            [NSException raise: NSInternalInconsistencyException
                        format: @"-[%@ %s]: the nib registered for identifier %@ has no collection view item",
                                [self class], sel_getName(_cmd), identifier];
    } else
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[%@ %s]: no item class or nib registered for identifier %@",
                            [self class], sel_getName(_cmd), identifier];

    if (_itemIdentifiers == nil)
        _itemIdentifiers = [[NSMutableDictionary alloc] init];
    [_itemIdentifiers setObject: identifier forKey: [NSValue valueWithNonretainedObject: item]];
    return item;
}

// The frame an item has in a view without a data source, whose items have the size of the prototype unless the program gives one.
// Observed on macOS 10.14.4 and 26.7.3: the number of items makes no difference.
- (NSRect) frameForItemAtIndex: (NSUInteger) index withNumberOfItems: (NSUInteger) count {
    if ([self dataSource] != nil)
        return [self frameForItemAtIndex: index];
    NSSize size = [self minItemSize];
    NSSize maximum = [self maxItemSize];
    NSSize prototype = [[[self itemPrototype] view] frame].size;
    CGFloat width = NSWidth([self bounds]);
    if (size.width <= 0)
        size.width = prototype.width;
    if (size.height <= 0)
        size.height = prototype.height;
    if (size.width <= 0 || size.height <= 0 || width <= 0)
        return NSZeroRect;
    NSUInteger columns = MAX(1, (NSUInteger) floor(width / size.width));
    if ([self maxNumberOfColumns] != 0)
        columns = MIN(columns, [self maxNumberOfColumns]);
    if (maximum.width > 0)
        size.width = MAX(size.width, MIN(maximum.width, width / columns));
    return NSMakeRect(index % columns * size.width, index / columns * size.height, size.width, size.height);
}

- (NSCollectionViewLayoutAttributes *) layoutAttributesForSupplementaryElementOfKind: (NSCollectionViewSupplementaryElementKind) kind
                                                                                   atIndexPath: (NSIndexPath *) path {
    [self _prepareLayoutIfNeeded];
    return [_collectionViewLayout layoutAttributesForSupplementaryViewOfKind: kind atIndexPath: path];
}

- (NSView *) supplementaryViewForElementKind: (NSCollectionViewSupplementaryElementKind) kind atIndexPath: (NSIndexPath *) path {
    _NSCollectionViewSupplementaryState *state = cvSuppState(self, NO);
    return state != nil && kind != nil && path != nil ? [state->shown objectForKey: cvSuppIndexKey(kind, path)] : nil;
}

- (NSSet *) indexPathsForVisibleSupplementaryElementsOfKind: (NSCollectionViewSupplementaryElementKind) kind {
    _NSCollectionViewSupplementaryState *state = cvSuppState(self, NO);
    NSMutableSet *paths = [NSMutableSet set];
    if (state != nil && kind != nil) {
        for (NSString *key in state->shown) {
            NSIndexPath *path = nil;
            if ([cvSupplementaryKindAndPath(key, &path) isEqualToString: kind])
                [paths addObject: path];
        }
    }
    return paths;
}

- (NSArray *) visibleSupplementaryViewsOfKind: (NSCollectionViewSupplementaryElementKind) kind {
    NSMutableArray *views = [NSMutableArray array];
    for (NSIndexPath *path in [self indexPathsForVisibleSupplementaryElementsOfKind: kind]) {
        NSView *view = [self supplementaryViewForElementKind: kind atIndexPath: path];
        if (view != nil)
            [views addObject: view];
    }
    return views;
}

- (id<NSCollectionViewPrefetching>) prefetchDataSource {
    return objc_loadWeak((id *) &_prefetchDataSource);
}

- (void) setPrefetchDataSource: (id<NSCollectionViewPrefetching>) source {
    id<NSCollectionViewPrefetching> old = [self prefetchDataSource];
    if (old == source)
        return;
    NSSet *previous = [[objc_getAssociatedObject(self, &cvPrefetchedKey) retain] autorelease];
    objc_setAssociatedObject(self, &cvPrefetchedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_storeWeak((id *) &_prefetchDataSource, source);
    if ([previous count] != 0 &&
        [old respondsToSelector: @selector(collectionView:cancelPrefetchingForItemsAtIndexPaths:)])
        [old collectionView: self cancelPrefetchingForItemsAtIndexPaths: [previous allObjects]];
    [self setNeedsLayout: YES];
}

- (void) _prefetchOutsideVisibleRect {
    id<NSCollectionViewPrefetching> source = [self prefetchDataSource];
    if (source == nil)
        return;
    NSRect visible = [self visibleRect];
    NSRect expanded = NSInsetRect(visible, -NSWidth(visible) / 2, -NSHeight(visible) / 2);
    NSMutableSet *next = [NSMutableSet set];
    for (NSCollectionViewLayoutAttributes *attributes in [_collectionViewLayout layoutAttributesForElementsInRect: expanded]) {
        NSIndexPath *path = [attributes indexPath];
        if ([attributes representedElementCategory] == NSCollectionElementCategoryItem && path != nil &&
            !NSIntersectsRect(visible, [attributes frame]))
            [next addObject: path];
    }
    NSSet *previous = [[objc_getAssociatedObject(self, &cvPrefetchedKey) retain] autorelease];
    NSMutableSet *added = [[next mutableCopy] autorelease];
    if (previous != nil)
        [added minusSet: previous];
    objc_setAssociatedObject(self, &cvPrefetchedKey, next, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([previous count] != 0 && [source respondsToSelector: @selector(collectionView:cancelPrefetchingForItemsAtIndexPaths:)]) {
        NSMutableSet *cancelled = [[previous mutableCopy] autorelease];
        [cancelled minusSet: next];
        [cancelled minusSet: [self indexPathsForVisibleItems]];
        if ([cancelled count] != 0)
            [source collectionView: self cancelPrefetchingForItemsAtIndexPaths: [cancelled allObjects]];
    }
    if ([added count] != 0 && source == [self prefetchDataSource])
        [source collectionView: self prefetchItemsAtIndexPaths: [added allObjects]];
}

// The sender is a control in the header of the section.
- (IBAction) toggleSectionCollapse: (id) sender {
    _NSCollectionViewSupplementaryState *state = cvSuppState(self, NO);
    if (state == nil || ![sender isKindOfClass: [NSView class]] ||
        ![_collectionViewLayout isKindOfClass: [NSCollectionViewFlowLayout class]])
        return;
    for (NSString *key in state->shown) {
        NSIndexPath *path = nil;
        NSString *kind = cvSupplementaryKindAndPath(key, &path);
        if (![kind isEqualToString: NSCollectionElementKindSectionHeader] || ![sender isDescendantOf: [state->shown objectForKey: key]])
            continue;
        NSCollectionViewFlowLayout *layout = (NSCollectionViewFlowLayout *) _collectionViewLayout;
        if ([layout sectionAtIndexIsCollapsed: [path section]])
            [layout expandSectionAtIndex: [path section]];
        else
            [layout collapseSectionAtIndex: [path section]];
        return;
    }
}

- (NSImage *) draggingImageForItemsAtIndexPaths: (NSSet *) paths withEvent: (NSEvent *) event offset: (NSPoint *) offset {
    // The offset stays as the caller set it, and the delegate can ask for this image.
    NSMutableArray *images = [NSMutableArray array];
    NSMutableArray *frames = [NSMutableArray array];
    NSRect bounds = NSZeroRect;
    for (NSIndexPath *path in paths) {
        NSImage *image = [self _draggingImageForItemAtIndexPath: path];
        if (image == nil)
            continue;
        NSRect frame = [self _draggingFrameForItemAtIndexPath: path];
        [images addObject: image];
        [frames addObject: [NSValue valueWithRect: frame]];
        bounds = NSUnionRect(bounds, frame);
    }
    if (NSIsEmptyRect(bounds))
        return [[[NSImage alloc] initWithSize: NSZeroSize] autorelease]; // never nil
    NSImage *result = [[[NSImage alloc] initWithSize: bounds.size] autorelease];
    [result lockFocus];
    for (NSUInteger i = 0; i < [images count]; i++) {
        NSRect frame = [[frames objectAtIndex: i] rectValue];
        frame.origin.x -= NSMinX(bounds);
        frame.origin.y = [self isFlipped] ? NSMaxY(bounds) - NSMaxY(frame) : NSMinY(frame) - NSMinY(bounds);
        [[images objectAtIndex: i] drawInRect: frame fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1];
    }
    [result unlockFocus];
    return result;
}

- (NSImage *) draggingImageForItemsAtIndexes: (NSIndexSet *) indexes withEvent: (NSEvent *) event offset: (NSPoint *) offset {
    NSMutableSet *paths = [NSMutableSet set];
    for (NSUInteger i = [indexes firstIndex]; i != NSNotFound; i = [indexes indexGreaterThanIndex: i])
        [paths addObject: [NSIndexPath indexPathForItem: i inSection: 0]];
    return [self draggingImageForItemsAtIndexPaths: paths withEvent: event offset: offset];
}

- (void) _applyUpdateItems: (NSArray *) updates {
    if ([updates count] == 0)
        return;
    NSMutableIndexSet *removedSections = [NSMutableIndexSet indexSet];
    NSMutableIndexSet *insertedSections = [NSMutableIndexSet indexSet];
    NSMutableDictionary *removedItems = [NSMutableDictionary dictionary];
    NSMutableDictionary *insertedItems = [NSMutableDictionary dictionary];
    NSMutableDictionary *itemMoves = [NSMutableDictionary dictionary];
    NSMutableDictionary *sectionMoves = [NSMutableDictionary dictionary];
    NSMutableSet *reloadedItems = [NSMutableSet set];
    NSMutableIndexSet *reloadedSections = [NSMutableIndexSet indexSet];

    for (NSCollectionViewUpdateItem *update in updates) {
        NSIndexPath *before = [update indexPathBeforeUpdate];
        NSIndexPath *after = [update indexPathAfterUpdate];
        BOOL section = [(before ?: after) length] == 1;
        // A reload names an element as it was before the updates and moves nothing.
        if ([update updateAction] == NSCollectionUpdateActionReload) {
            if (section)
                [reloadedSections addIndex: [before indexAtPosition: 0]];
            else
                [reloadedItems addObject: before];
        } else if (section) {
            if (before != nil)
                [removedSections addIndex: [before indexAtPosition: 0]];
            if (after != nil)
                [insertedSections addIndex: [after indexAtPosition: 0]];
            if ([update updateAction] == NSCollectionUpdateActionMove)
                [sectionMoves setObject: [NSNumber numberWithUnsignedInteger: [after indexAtPosition: 0]]
                                 forKey: [NSNumber numberWithUnsignedInteger: [before indexAtPosition: 0]]];
        } else {
            if (before != nil)
                [cvUpdateIndexes(removedItems, [before section]) addIndex: [before item]];
            if (after != nil)
                [cvUpdateIndexes(insertedItems, [after section]) addIndex: [after item]];
            if ([update updateAction] == NSCollectionUpdateActionMove)
                [itemMoves setObject: after forKey: before];
        }
    }

    NSMutableDictionary *itemMap = [NSMutableDictionary dictionary];
    NSMutableSet *tracked = [NSMutableSet setWithSet: [self selectionIndexPaths]];
    [tracked addObjectsFromArray: [_loadedItems allKeys] ?: [NSArray array]];
    for (NSIndexPath *old in tracked) {
        NSIndexPath *new = cvRemapPath(old, itemMoves, sectionMoves, removedSections, insertedSections, removedItems, insertedItems);
        if (new != nil)
            [itemMap setObject: new forKey: old];
    }
    NSMutableDictionary *sectionMap = [NSMutableDictionary dictionary];
    _NSCollectionViewSupplementaryState *state = cvSuppState(self, NO);
    if (state != nil)
        for (NSString *key in state->shown) {
            NSIndexPath *path = nil;
            cvSupplementaryKindAndPath(key, &path);
            NSNumber *old = [NSNumber numberWithInteger: [path section]];
            NSNumber *new = [sectionMoves objectForKey: old];
            if (new == nil) {
                NSUInteger index = cvUpdatedPosition([old unsignedIntegerValue], removedSections, insertedSections);
                if (index != NSNotFound)
                    new = [NSNumber numberWithUnsignedInteger: index];
            }
            if (new != nil)
                [sectionMap setObject: new forKey: old];
        }

    NSMutableSet *reloadedPaths = [NSMutableSet set];
    for (NSIndexPath *old in reloadedItems) {
        NSIndexPath *new = cvRemapPath(old, itemMoves, sectionMoves, removedSections, insertedSections, removedItems, insertedItems);
        if (new != nil)
            [reloadedPaths addObject: new];
    }
    NSMutableIndexSet *reloadedAfter = [NSMutableIndexSet indexSet];
    for (NSUInteger old = [reloadedSections firstIndex]; old != NSNotFound; old = [reloadedSections indexGreaterThanIndex: old]) {
        NSNumber *moved = [sectionMoves objectForKey: [NSNumber numberWithUnsignedInteger: old]];
        NSUInteger new = moved != nil ? [moved unsignedIntegerValue] : cvUpdatedPosition(old, removedSections, insertedSections);
        if (new != NSNotFound)
            [reloadedAfter addIndex: new];
    }
    [self _applySnapshotUpdateItems: updates mapping: itemMap sectionMap: sectionMap
                        reloadPaths: reloadedPaths reloadSections: reloadedAfter];
}

- (void) _applySnapshotUpdateItems: (NSArray *) updates mapping: (NSDictionary *) mapping
                       sectionMap: (NSDictionary *) sections reloadPaths: (NSSet *) paths
                   reloadSections: (NSIndexSet *) reloadedSections {
    if ([updates count] == 0 && [paths count] == 0 && [reloadedSections count] == 0)
        return;

    NSCollectionViewLayout *layout = [[_collectionViewLayout retain] autorelease];
    [layout prepareForCollectionViewUpdates: updates];
    @try {
        NSMutableDictionary *kept = [NSMutableDictionary dictionary];
        NSMutableDictionary *discarded = [NSMutableDictionary dictionary];
        for (NSIndexPath *path in _loadedItems) {
            NSIndexPath *destination = [mapping objectForKey: path];
            NSCollectionViewItem *item = [_loadedItems objectForKey: path];
            if (destination != nil && ![paths containsObject: destination] && ![reloadedSections containsIndex: [destination section]])
                [kept setObject: item forKey: destination];
            else
                [discarded setObject: item forKey: path];
        }
        [_loadedItems release];
        _loadedItems = [kept retain];
        [self _enqueueItems: discarded];

        NSMutableSet *selection = [NSMutableSet set];
        for (NSIndexPath *path in [self selectionIndexPaths]) {
            NSIndexPath *destination = [mapping objectForKey: path];
            // Observed on macOS 10.14.4 and 26.7.3: an item that is reloaded is not selected any more.
            if (destination != nil && ![paths containsObject: destination] && ![reloadedSections containsIndex: [destination section]])
                [selection addObject: destination];
        }
        [self _setSelection: selection];
        [self _setAnchor: nil lead: nil];

        _NSCollectionViewSupplementaryState *state = cvSuppState(self, NO);
        if (state != nil && [state->shown count] != 0) {
            NSMutableDictionary *remaining = [NSMutableDictionary dictionary];
            NSMutableDictionary *leaving = [NSMutableDictionary dictionary];
            for (NSString *key in state->shown) {
                NSIndexPath *path = nil;
                NSString *kind = cvSupplementaryKindAndPath(key, &path);
                NSNumber *newSection = [sections objectForKey: [NSNumber numberWithInteger: [path section]]];
                NSView *view = [state->shown objectForKey: key];
                if (newSection != nil && ![reloadedSections containsIndex: [newSection unsignedIntegerValue]])
                    [remaining setObject: view forKey: cvSuppIndexKey(kind,
                        [NSIndexPath indexPathForItem: [path item] inSection: [newSection unsignedIntegerValue]])];
                else
                    [leaving setObject: view forKey: key];
            }
            [state->shown setDictionary: remaining];
            [self _enqueueSupplementaryViews: leaving];
        }
        NSCollectionViewLayoutInvalidationContext *context = [[[[layout class] invalidationContextClass] alloc] init];
        [context _setInvalidateDataSourceCounts: [updates count] != 0];
        [layout invalidateLayoutWithContext: context];
        [context release];
        [self setNeedsLayout: YES];
        [self layoutSubtreeIfNeeded];
    } @finally {
        [layout finalizeCollectionViewUpdates];
    }
}

- (void) _recordUpdates: (NSArray *) changes {
    _NSCollectionViewBatch *batch = objc_getAssociatedObject(self, &cvBatchKey);
    if (batch != nil)
        [batch->updates addObjectsFromArray: changes];
    else
        [self _applyUpdateItems: changes];
}

- (void) _updatePaths: (NSSet *) paths action: (NSCollectionUpdateAction) action {
    NSMutableArray *changes = [NSMutableArray arrayWithCapacity: [paths count]];
    for (NSIndexPath *path in paths) {
        if ([path length] != 1 && [path length] != 2)
            [NSException raise: NSInvalidArgumentException format: @"Invalid collection update path"];
        NSCollectionViewUpdateItem *update = [[NSCollectionViewUpdateItem alloc] _initWithAction: action
            before: action == NSCollectionUpdateActionInsert ? nil : path
             after: action == NSCollectionUpdateActionDelete ? nil : path];
        [changes addObject: update];
        [update release];
    }
    [self _recordUpdates: changes];
}

- (void) _updateSections: (NSIndexSet *) sections action: (NSCollectionUpdateAction) action {
    NSMutableSet *paths = [NSMutableSet set];
    for (NSUInteger section = [sections firstIndex]; section != NSNotFound; section = [sections indexGreaterThanIndex: section])
        [paths addObject: [NSIndexPath indexPathWithIndex: section]];
    [self _updatePaths: paths action: action];
}

- (void) insertItemsAtIndexPaths: (NSSet *) paths {
    [self _updatePaths: paths action: NSCollectionUpdateActionInsert];
}

- (void) deleteItemsAtIndexPaths: (NSSet *) paths {
    [self _updatePaths: paths action: NSCollectionUpdateActionDelete];
}

- (void) reloadItemsAtIndexPaths: (NSSet *) paths {
    [self _updatePaths: paths action: NSCollectionUpdateActionReload];
}

- (void) insertSections: (NSIndexSet *) sections {
    [self _updateSections: sections action: NSCollectionUpdateActionInsert];
}

- (void) deleteSections: (NSIndexSet *) sections {
    [self _updateSections: sections action: NSCollectionUpdateActionDelete];
}

- (void) reloadSections: (NSIndexSet *) sections {
    [self _updateSections: sections action: NSCollectionUpdateActionReload];
}

- (void) moveItemAtIndexPath: (NSIndexPath *) from toIndexPath: (NSIndexPath *) to {
    if (from != nil && to != nil) {
        NSCollectionViewUpdateItem *update = [[[NSCollectionViewUpdateItem alloc]
            _initWithAction: NSCollectionUpdateActionMove before: from after: to] autorelease];
        [self _recordUpdates: [NSArray arrayWithObject: update]];
    }
}

- (void) moveSection: (NSInteger) from toSection: (NSInteger) to {
    if (from >= 0 && to >= 0)
        [self moveItemAtIndexPath: [NSIndexPath indexPathWithIndex: from] toIndexPath: [NSIndexPath indexPathWithIndex: to]];
}

#if __BLOCKS__
// QUIRK: a batch inside another one is committed with it, and the completion handlers run after that, in the order in which the batches
// started, before the outermost call returns. Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/appkit-collection-view-updates.m
- (void) performBatchUpdates: (void (NS_NOESCAPE ^)(void)) updates
           completionHandler: (void (^)(BOOL)) completionHandler {
    _NSCollectionViewBatch *batch = [[objc_getAssociatedObject(self, &cvBatchKey) retain] autorelease];
    BOOL outermost = batch == nil;
    if (outermost) {
        batch = [[_NSCollectionViewBatch new] autorelease];
        objc_setAssociatedObject(self, &cvBatchKey, batch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (completionHandler != nil)
        [batch->completions addObject: [[completionHandler copy] autorelease]];
    @try {
        if (updates != nil)
            updates();
    } @finally {
        if (outermost)
            objc_setAssociatedObject(self, &cvBatchKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!outermost)
        return;
    [[self retain] autorelease];
    [self _applyUpdateItems: batch->updates];
    for (void (^completion)(BOOL) in batch->completions)
        completion(YES);
}
#endif

- (void) _registerSupplementarySource: (id) source
                                isClass: (BOOL) isClass
                                forKind: (NSCollectionViewSupplementaryElementKind) kind
                         withIdentifier: (NSUserInterfaceItemIdentifier) identifier
{
    if (kind == nil || identifier == nil)
        return;
    NSString *key = cvSuppRegKey(kind, identifier);
    _NSCollectionViewSupplementaryState *state = cvSuppState(self, source != nil);
    if (state == nil)
        return;
    NSMutableDictionary *primary = isClass ? state->classes : state->nibs;
    NSMutableDictionary *secondary = isClass ? state->nibs : state->classes;
    if (source != nil) {
        [state->reuseQueues removeObjectForKey: key];
        [primary setObject: source forKey: key];
        [secondary removeObjectForKey: key];
        _NSCollectionViewSupplementaryToken *token = [[[_NSCollectionViewSupplementaryToken alloc] initWithRegKey: key] autorelease];
        [state->tokens setObject: token forKey: key];
    } else if ([primary objectForKey: key] != nil) {
        [state->reuseQueues removeObjectForKey: key];
        [primary removeObjectForKey: key];
        [state->tokens removeObjectForKey: key];
    }
}

- (void) registerClass: (Class) viewClass
    forSupplementaryViewOfKind: (NSCollectionViewSupplementaryElementKind) kind
                withIdentifier: (NSUserInterfaceItemIdentifier) identifier
{
    [self _registerSupplementarySource: viewClass isClass: YES forKind: kind withIdentifier: identifier];
}

- (void) registerNib: (NSNib *) nib
    forSupplementaryViewOfKind: (NSCollectionViewSupplementaryElementKind) kind
                withIdentifier: (NSUserInterfaceItemIdentifier) identifier
{
    [self _registerSupplementarySource: nib isClass: NO forKind: kind withIdentifier: identifier];
}

// A supplementary view that is made for an index path starts at the frame the layout gives it (macOS does the same)
- (void) _placeSupplementaryView: (NSView *) view
                          ofKind: (NSCollectionViewSupplementaryElementKind) kind
                     atIndexPath: (NSIndexPath *) indexPath
{
    NSCollectionViewLayoutAttributes *attributes = indexPath != nil ?
        [_collectionViewLayout layoutAttributesForSupplementaryViewOfKind: kind atIndexPath: indexPath] : nil;

    if (attributes != nil)
        [view setFrame: attributes.frame];
}

- (NSView *) makeSupplementaryViewOfKind: (NSCollectionViewSupplementaryElementKind) elementKind
                          withIdentifier: (NSUserInterfaceItemIdentifier) identifier
                            forIndexPath: (NSIndexPath *) indexPath
{
    if (elementKind == nil || identifier == nil)
        return nil;
    NSString *key = cvSuppRegKey(elementKind, identifier);
    _NSCollectionViewSupplementaryState *state = cvSuppState(self, NO);
    // QUIRK: asking for a supplementary view whose kind and identifier were not registered raises
    // NSInternalInconsistencyException (registered views give nil only when the layout has none to make).
    // Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2; request made with a layout that
    // supplies a header for the section).
    // Test: appkit-collection-view-coder-supplementary.m test_supplementary_views_and_recycling
    if (state == nil || ([state->classes objectForKey: key] == nil && [state->nibs objectForKey: key] == nil))
        [NSException raise: NSInternalInconsistencyException
                    format: @"could not dequeue a view of kind: %@ with identifier %@ - must register a nib or a class for the identifier",
                            elementKind, identifier];

    NSMutableArray *queue = [state->reuseQueues objectForKey: key];
    if ([queue count] > 0) {
        NSView *view = [[[queue objectAtIndex: 0] retain] autorelease];
        [queue removeObjectAtIndex: 0];
        [view prepareForReuse];
        [view setHidden: NO];
        [self _placeSupplementaryView: view ofKind: elementKind atIndexPath: indexPath];
        return view;
    }

    Class viewClass = [state->classes objectForKey: key];
    NSNib *nib = [state->nibs objectForKey: key];
    NSView *view = nil;
    if (viewClass != Nil) {
        view = [[[viewClass alloc] initWithFrame: NSZeroRect] autorelease];
    } else if (nib != nil) {
        NSArray *objects = nil;
        if ([nib instantiateWithOwner: nil topLevelObjects: &objects]) {
            for (id object in objects) {
                if ([object isKindOfClass: [NSView class]]) {
                    view = object;
                    break;
                }
            }
        }
    }
    if (view != nil) {
        if ([view identifier] == nil)
            [view setIdentifier: identifier];
        _NSCollectionViewSupplementaryToken *token = [state->tokens objectForKey: key];
        if (token != nil)
            objc_setAssociatedObject(view, &kCVSuppViewTokenKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self _placeSupplementaryView: view ofKind: elementKind atIndexPath: indexPath];
    }
    return view;
}

@end

@implementation NSSet (NSCollectionViewAdditions)

+ (NSSet *) setWithCollectionViewIndexPath: (NSIndexPath *) indexPath {
    return [self setWithObject: indexPath];
}

+ (NSSet *) setWithCollectionViewIndexPaths: (NSArray *) indexPaths {
    return [self setWithArray: indexPaths];
}

#if __BLOCKS__
- (void) enumerateIndexPathsWithOptions: (NSEnumerationOptions) options
                             usingBlock: (void (^)(NSIndexPath *, BOOL *)) block {
    [self enumerateObjectsWithOptions: options usingBlock: ^(id indexPath, BOOL *stop) {
        block(indexPath, stop);
    }];
}
#endif

@end
