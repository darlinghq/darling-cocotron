/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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

#import <AppKit/NSButtonCell.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSImageCell.h>
#import <AppKit/NSInterfaceStyle.h>
#import <AppKit/NSOutlineView.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTableColumn.h>
#import <AppKit/NSTextFieldCell.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSTreeController.h>
#import <AppKit/NSTreeNode.h>
#import "NSKeyValueBinding/NSBinder.h"
#import <Foundation/NSKeyedArchiver.h>
#import "NSWeakOwner.h"

NSString *const NSOutlineViewItemWillExpandNotification =
        @"NSOutlineViewItemWillExpandNotification";
NSString *const NSOutlineViewItemDidExpandNotification =
        @"NSOutlineViewItemDidExpandNotification";
NSString *const NSOutlineViewItemWillCollapseNotification =
        @"NSOutlineViewItemWillCollapseNotification";
NSString *const NSOutlineViewItemDidCollapseNotification =
        @"NSOutlineViewItemDidCollapseNotification";

NSString *const NSOutlineViewColumnDidMoveNotification =
        @"NSOutlineViewColumnDidMoveNotification";
NSString *const NSOutlineViewColumnDidResizeNotification =
        @"NSOutlineViewColumnDidResizeNotification";

NSString *const NSOutlineViewSelectionDidChangeNotification =
        @"NSOutlineViewSelectionDidChangeNotification";
NSString *const NSOutlineViewSelectionIsChangingNotification =
        @"NSOutlineViewSelectionIsChangingNotification";

NSString *const NSOutlineViewDisclosureButtonKey =
        @"NSOutlineViewDisclosureButtonKey";
NSString *const NSOutlineViewShowHideButtonKey =
        @"NSOutlineViewShowHideButtonKey";

// We probably don't want this public, but NSOutlineView needs it, and it would
// prove invaluable to other subclasses of NSTableView.
@interface NSTableView (NSTableView_notifications)

- (BOOL) delegateShouldSelectTableColumn: (NSTableColumn *) tableColumn;
- (BOOL) _isGroupRow: (NSInteger) row;
- (BOOL) _delegateMakesCellViews;
- (NSCell *) _dataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row fromDelegate: (BOOL *) fromDelegate;
- (BOOL) _drawGroupDataCellAtRow: (NSInteger) row;
- (CGFloat) _effectiveRowHeight;
- (void) _recycleAllCellViews;
- (BOOL) delegateShouldSelectRow: (NSInteger) row;
- (NSString *) _typeSelectStringForColumn: (NSTableColumn *) column row: (NSInteger) row;
- (BOOL) _shouldTypeSelectForEvent: (NSEvent *) event withCurrentSearchString: (NSString *) search;
- (NSInteger) _typeSelectMatchFromRow: (NSInteger) startRow toRow: (NSInteger) endRow forString: (NSString *) search;
- (BOOL) _userSelectRowIndexes: (NSIndexSet *) indexes byExtendingSelection: (BOOL) extend;
- (BOOL) delegateShouldEditTableColumn: (NSTableColumn *) tableColumn
                                   row: (NSInteger) row;
- (BOOL) delegateSelectionShouldChange;
- (void) noteSelectionIsChanging;
- (void) noteSelectionDidChange;
- (void) noteColumnDidResizeWithOldWidth: (CGFloat) oldWidth;
- (id) dataSourceObjectValueForTableColumn: (NSTableColumn *) tableColumn
                                       row: (NSInteger) row;
- (BOOL) dataSourceCanSetObjectValue;
- (void) dataSourceSetObjectValue: (id) object
                   forTableColumn: (NSTableColumn *) tableColumn
                              row: (NSInteger) row;
- (void) _proposeDropForPoint: (NSPoint) point;
- (NSInteger) _dropIndicatorRow;
- (NSRect) _drawingFrameOfCellAtColumn: (NSInteger) column row: (NSInteger) row;

@end

@interface NSTableView (NSOutlineViewBindings)
- (void) _setSelectedRowIndexes: (NSIndexSet *) value;
- (void) _setSelectedRowIndexes: (NSIndexSet *) value announce: (BOOL) announce;
- (void) _setLastSelectedRow: (NSInteger) row;
- (void) _establishBindingsWithDestinationIfUnbound: (id) destination;
- (void) _boundValuesChanged;
@end

@interface NSTableView (NSOutlineViewColumnWidth)
- (void) _resizeColumn: (NSTableColumn *) column toWidth: (CGFloat) width;
- (void) _announceRestoredSortDescriptors;
- (void) _handSavedSortDescriptorsTo: (id) controller;
@end

@interface NSOutlineView ()
- (void) loadRootItem;
- (NSArray *) _itemsAtRows: (NSIndexSet *) rows;
@end

@implementation NSOutlineView

+ (void) initialize {
    [self setKeys: [NSArray arrayWithObject: @"selectedRowIndexes"]
            triggerChangeNotificationsForDependentKey: @"selectedIndexPaths"];
}

// Items come from the data source when it provides content, else from the tree
// controller's arrangedObjects that "content" is bound to.
static inline BOOL usesDataSourceContent(NSOutlineView *self) {
    id dataSource = objc_loadWeak(&self->_dataSource);

    return [dataSource respondsToSelector: @selector(outlineView:child:ofItem:)] &&
           [dataSource respondsToSelector: @selector(outlineView:isItemExpandable:)] &&
           [dataSource respondsToSelector: @selector(outlineView:numberOfChildrenOfItem:)];
}

// The tree node for an item, nil when "content" is not bound (an item then is no tree node).
static inline NSTreeNode *boundNode(NSOutlineView *self, id item) {
    id binder = [self _binderForBinding: @"content"];
    if (binder == nil)
        return nil;
    if (item != nil)
        return item;
    return [[binder destination] valueForKeyPath: [binder keyPath]];
}

static inline BOOL isItemExpanded(NSOutlineView *self, id item) {
    // A nil key is not portable in a map table that compares objects, and nil is never expanded.
    if (item == nil)
        return NO;
    return (BOOL)((unsigned) NSMapGet(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState, item));
}

// The tables that give an item its row, parent, level, expansion state and child count. The tables retain nothing:
// retainItem() holds the items.
// QUIRK: while stronglyReferencesItems is YES an item is identified by -isEqual: and -hash, not by address, so a data
// source that returns a new object for the same item on every call (a Swift value bridged to an object is one) keeps
// its expansion state and rows. Not documented. Evidence: a write-up by an AppKit engineer that the expansion state
// survives a reload for items that are equal and have the same hash (https://www.corbinstreehouse.com/blog/?p=13, 2005,
// tier 1). It predates stronglyReferencesItems and says nothing about NO: with NO the items stay identified by address,
// because the application owns them then and a key may be gone, and equality would send it messages (an inference,
// the weakest tier: needs maintainer approval).
// Test: tests/appkit-outline-view-equal-items.m
static NSMapTable *createItemKeyedTable(NSOutlineView *self, NSMapTableValueCallBacks valueCallBacks) {
    return NSCreateMapTable(NS_EXTRA(NSOutlineView, self)->_doesNotRetainItems ? NSNonOwnedPointerOrNullMapKeyCallBacks
                                                                               : NSNonRetainedObjectMapKeyCallBacks,
                            valueCallBacks, 0);
}

static void createItemMapTables(NSOutlineView *self) {
    NS_EXTRA(NSOutlineView, self)->_rowToItem = NSCreateMapTable(NSIntegerMapKeyCallBacks,
                                                                 NSNonOwnedPointerMapValueCallBacks, 0);
    NS_EXTRA(NSOutlineView, self)->_itemToRow = createItemKeyedTable(self, NSIntegerMapValueCallBacks);
    NS_EXTRA(NSOutlineView, self)->_itemToParent = createItemKeyedTable(self, NSNonOwnedPointerMapValueCallBacks);
    NS_EXTRA(NSOutlineView, self)->_itemToLevel = createItemKeyedTable(self, NSIntegerMapValueCallBacks);
    NS_EXTRA(NSOutlineView, self)->_itemToExpansionState = createItemKeyedTable(self, NSIntegerMapValueCallBacks);
    NS_EXTRA(NSOutlineView, self)->_itemToNumberOfChildren = createItemKeyedTable(self, NSIntegerMapValueCallBacks);
}

static void freeItemMapTables(NSOutlineView *self) {
    NSFreeMapTable(NS_EXTRA(NSOutlineView, self)->_rowToItem);
    NSFreeMapTable(NS_EXTRA(NSOutlineView, self)->_itemToRow);
    NSFreeMapTable(NS_EXTRA(NSOutlineView, self)->_itemToParent);
    NSFreeMapTable(NS_EXTRA(NSOutlineView, self)->_itemToLevel);
    NSFreeMapTable(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState);
    NSFreeMapTable(NS_EXTRA(NSOutlineView, self)->_itemToNumberOfChildren);
}

// The outline view retains and releases the objects its data source returns while stronglyReferencesItems is YES (the
// documented default for applications linked on macOS 10.12 or later). The map tables retain nothing, so this
// array is what keeps them alive: the last load's items, replaced by loadRootItem once the new tables are built, plus the
// items expandItem: / collapseItem: were given.
static inline void retainItem(NSOutlineView *self, id item) {
    if (item == nil || NS_EXTRA(NSOutlineView, self)->_doesNotRetainItems)
        return;
    if (NS_EXTRA(NSOutlineView, self)->_retainedItems == nil)
        NS_EXTRA(NSOutlineView, self)->_retainedItems = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSOutlineView, self)->_retainedItems addObject: item];
}

// The root item is nil, and a nil key in a map table is not portable: Apple's
// Foundation crashes on it. Key the root's child count by a placeholder object.
static id rootItemKey(void) {
    static id key;
    if (key == nil)
        key = [[NSObject alloc] init];
    return key;
}

static inline NSInteger numberOfChildrenOfItemAndReload(NSOutlineView *self,
                                                        id item, BOOL reload)
{
    NSInteger result;
    id key = item != nil ? item : rootItemKey();

    if (!reload)
        result = (NSInteger) NSMapGet(NS_EXTRA(NSOutlineView, self)->_itemToNumberOfChildren, key);
    else {
        retainItem(self, item);
        result = usesDataSourceContent(self)
                         ? [objc_loadWeak(&self->_dataSource) outlineView: self
                                   numberOfChildrenOfItem: item]
                         : [[boundNode(self, item) childNodes] count];

        NSMapInsert(NS_EXTRA(NSOutlineView, self)->_itemToNumberOfChildren, key, (void *) result);
    }

    return result;
}

static inline id childOfItemAtIndex(NSOutlineView *self, id item,
                                    NSInteger index)
{
#if 1
    // NSLog(@"%s %d",__FILE__,__LINE__);
    id result = usesDataSourceContent(self)
                        ? [objc_loadWeak(&self->_dataSource) outlineView: self
                                                   child: index
                                                  ofItem: item]
                        : [[boundNode(self, item) childNodes]
                                  objectAtIndex: index];

    // NSLog(@"item %@ child %d = %@",item,index,result);

    return result;
#else // broken
    if (item == nil)
        return [objc_loadWeak(&self->_dataSource) outlineView: self child: index ofItem: item];
    else {
        NSInteger row = (NSInteger) NSMapGet(self->_itemToRow, item);

        return (id) NSMapGet(self->_rowToItem, (void *) (row + 1 + index));
    }
#endif
}

// The keys -initWithCoder: reads; there is no unkeyed form
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    [super encodeWithCoder: coder];
    [coder encodeFloat: NS_EXTRA(NSOutlineView, self)->_indentationPerLevel
                forKey: @"NSOutlineViewIndentationPerLevelKey"];

    // Our keys, written for what is not the default: how an Apple archive holds these is not known.
    // The levels the outline column's width already includes:
    if (NS_EXTRA(NSOutlineView, self)->_outlineColumnLevels != 0)
        [coder encodeInteger: NS_EXTRA(NSOutlineView, self)->_outlineColumnLevels forKey: @"DarlingOutlineColumnLevels"];
    NSUInteger column = [_tableColumns indexOfObjectIdenticalTo: _outlineTableColumn];
    if (column != NSNotFound && column != 0)
        [coder encodeInteger: column forKey: @"DarlingOutlineColumnIndex"];
}

- (void) invalidateRowCache {
    NS_EXTRA(NSOutlineView, self)->_rowCacheValid = NO;
    NS_EXTRA(NSOutlineView, self)->_numberOfCachedRows = 0;
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        createItemMapTables(self);

        _markerCell = [[NSButtonCell alloc] initImageCell: nil];
        [_markerCell setBezelStyle: NSDisclosureBezelStyle];

        // The documented default indentation is 16.
        [self setIndentationPerLevel: [keyed containsValueForKey: @"NSOutlineViewIndentationPerLevelKey"]
                                             ? [keyed decodeFloatForKey: @"NSOutlineViewIndentationPerLevelKey"]
                                             : 16.0];

        [self setIndentationMarkerFollowsCell: YES];
        [self setAutoresizesOutlineColumn: YES];
        [self setAutosaveExpandedItems: NO];

        NS_EXTRA(NSOutlineView, self)->_editingCellPadding = 10.0;

        [self invalidateRowCache];

        NS_EXTRA(NSOutlineView, self)->_outlineColumnLevels = [keyed decodeIntegerForKey: @"DarlingOutlineColumnLevels"];
        NSUInteger column = [keyed decodeIntegerForKey: @"DarlingOutlineColumnIndex"];
        if (column < [[self tableColumns] count])
            _outlineTableColumn = [[[self tableColumns] objectAtIndex: column] retain];
    } else {
        createItemMapTables(self);

        _markerCell = [[NSButtonCell alloc] initImageCell: nil];
        [_markerCell setBezelStyle: NSDisclosureBezelStyle];

        NS_EXTRA(NSOutlineView, self)->_editingCellPadding = 10.0;
        [self invalidateRowCache];

        // Nothing follows the table view layout in Mac archives: the indentation and
        // marker settings keep their defaults and the outline column is the first one.
        [self setIndentationPerLevel: _standardRowHeight > 0 ? _standardRowHeight : 16.0];
        [self setIndentationMarkerFollowsCell: YES];
        [self setAutoresizesOutlineColumn: YES];
        [self setAutosaveExpandedItems: NO];
        if ([[self tableColumns] count] > 0) {
            _outlineTableColumn = [[[self tableColumns] objectAtIndex: 0] retain];
        }
    }
    return self;
}

- (id) initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    createItemMapTables(self);

    _markerCell = [[NSButtonCell alloc] initImageCell: nil];
    [_markerCell setBezelStyle: NSDisclosureBezelStyle];

    // 16 points, one less than the default row height (macOS 10.14.4)
    [self setIndentationPerLevel: 16];

    [self setIndentationMarkerFollowsCell: YES];
    [self setAutoresizesOutlineColumn: YES];
    [self setAutosaveExpandedItems: NO];

    NS_EXTRA(NSOutlineView, self)->_editingCellPadding = 10.0;

    [self invalidateRowCache];

    return self;
}

- (void) dealloc {
    freeItemMapTables(self);

    [_markerCell release];
    [_outlineTableColumn release];
    [NS_EXTRA(NSOutlineView, self)->_dropItem release];
    [NS_EXTRA(NSOutlineView, self)->_retainedItems release];

    NS_EXTRA_FREE(NSOutlineView, self);
    [super dealloc];
}

- (NSTableColumn *) outlineTableColumn {
    return _outlineTableColumn;
}

- itemAtRow: (NSInteger) row {
    if (!NS_EXTRA(NSOutlineView, self)->_rowCacheValid)
        [self loadRootItem];
    return (id) NSMapGet(NS_EXTRA(NSOutlineView, self)->_rowToItem, (void *) row);
}

- (NSInteger) rowForItem: (id) item {
    if (!NS_EXTRA(NSOutlineView, self)->_rowCacheValid)
        [self loadRootItem];

    void *row = NULL;
    if (item != nil && NSMapMember(NS_EXTRA(NSOutlineView, self)->_itemToRow, item, NULL, &row))
        return (NSInteger) row;
    return -1;
}

- parentForItem: item {
    if (!NS_EXTRA(NSOutlineView, self)->_rowCacheValid)
        [self loadRootItem];
    // The root item (nil) has no parent.
    if (item == nil)
        return nil;
    return NSMapGet(NS_EXTRA(NSOutlineView, self)->_itemToParent, item);
}

- (BOOL) isExpandable: (id) item {
    LOAD_DATA_SOURCE;
    if (!usesDataSourceContent(self)) {
        // QUIRK: with neither a data source that provides content nor "content" bound the outline view has no
        // items: nothing is expandable and no item has children, so an item left from an earlier data source (the
        // data source was set to nil) raises no exception. Not documented. Evidence: black-box observation on macOS
        // 26.7.3 and 10.14.4 (x86_64 and i386) with the test below (tier 2).
        // Test: tests/appkit-outline-view-nil-data-source.m
        if ([self _binderForBinding: @"content"] == nil)
            return NO;
        return ![boundNode(self, item) isLeaf];
    }
    return [_dataSource outlineView: self isItemExpandable: item];
}

// Public API: the item's child count and children, nil being the root. They come from the data source when it provides content,
// else from the tree controller that "content" is bound to; with neither the outline view has no items (0 children, nil child).
// Unlike the internal row building these do not cache or retain what they ask for.
// The answers are live data source (or tree node) queries; Apple documents them as reflecting the loaded state, which differs
// only before -reloadData.
- (NSInteger) numberOfChildrenOfItem: (id) item {
    LOAD_DATA_SOURCE;
    if (usesDataSourceContent(self))
        return [_dataSource outlineView: self numberOfChildrenOfItem: item];
    return [[boundNode(self, item) childNodes] count];
}

- (id) child: (NSInteger) index ofItem: (id) item {
    // Observed on macOS 10.14.4 and 26.7.3: an index without a child is refused before the data source sees it. Without a data
    // source or a bound tree the answer is nil.
    if (!usesDataSourceContent(self) && [self _binderForBinding: @"content"] == nil)
        return nil;
    NSInteger count = [self numberOfChildrenOfItem: item];
    if (index < 0 || index >= count)
        [NSException raise: NSRangeException format: @"child %ld of an item with %ld children", (long) index, (long) count];
    return childOfItemAtIndex(self, item, index);
}

- (NSInteger) childIndexForItem: (id) item {
    if (item == nil || [self rowForItem: item] < 0)
        return -1;
    id parent = [self parentForItem: item];
    NSInteger count = [self numberOfChildrenOfItem: parent];
    for (NSInteger index = 0; index < count; index++)
        if (childOfItemAtIndex(self, parent, index) == item)
            return index;
    return -1;
}

- (NSInteger) levelForItem: (id) item {
    if (!NS_EXTRA(NSOutlineView, self)->_rowCacheValid)
        [self loadRootItem];
    // The root item (nil) is above the first level.
    if (item == nil)
        return -1;
    NSInteger level = (NSInteger) NSMapGet(NS_EXTRA(NSOutlineView, self)->_itemToLevel, item);
    return level;
}

- (NSInteger) levelForRow: (NSInteger) row {
    return [self levelForItem: [self itemAtRow: row]];
}

- (BOOL) isItemExpanded: (id) item {
    // The root (nil) is always expanded, as on macOS.
    if (item == nil)
        return YES;
    return isItemExpanded(self, item);
}

- (CGFloat) indentationPerLevel {
    return NS_EXTRA(NSOutlineView, self)->_indentationPerLevel;
}

- (BOOL) autoresizesOutlineColumn {
    return NS_EXTRA(NSOutlineView, self)->_autoresizesOutlineColumn;
}

- (BOOL) indentationMarkerFollowsCell {
    return NS_EXTRA(NSOutlineView, self)->_indentationMarkerFollowsCell;
}

- (BOOL) stronglyReferencesItems {
    return !NS_EXTRA(NSOutlineView, self)->_doesNotRetainItems;
}

- (void) setStronglyReferencesItems: (BOOL) flag {
    if (flag == !NS_EXTRA(NSOutlineView, self)->_doesNotRetainItems)
        return;
    if (NS_EXTRA(NSOutlineView, self)->_isBuildingCache)
        [NSException raise: NSInternalInconsistencyException
                    format: @"stronglyReferencesItems cannot change while the outline view loads its items"];
    // The items already in the tables are only retained by loads made while the property is YES: with NO they stay held
    // until the next load (they may be the only reference), and with YES the next load retains them.
    // The tables identify items by equality with YES and by address with NO, so they are made again. Going to NO keeps
    // the expansion state (an address needs no message to the item). Going to YES drops it: its keys were held by the
    // application and may be gone, and equality sends them messages.
    NSMutableArray *expandedKeys = [NSMutableArray array];
    NSMutableArray *expansionStates = [NSMutableArray array];

    if (!flag) {
        NSMapEnumerator state = NSEnumerateMapTable(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState);
        void *key, *value;

        while (NSNextMapEnumeratorPair(&state, &key, &value)) {
            [expandedKeys addObject: (id) key];
            [expansionStates addObject: [NSNumber numberWithInteger: (NSInteger) value]];
        }
        NSEndMapTableEnumeration(&state);
    }

    freeItemMapTables(self);
    NS_EXTRA(NSOutlineView, self)->_doesNotRetainItems = !flag;
    createItemMapTables(self);
    for (NSUInteger i = 0; i < [expandedKeys count]; i++)
        NSMapInsert(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState, [expandedKeys objectAtIndex: i],
                    (void *) [[expansionStates objectAtIndex: i] integerValue]);
    [self invalidateRowCache];
}

- (BOOL) autosaveExpandedItems {
    return NS_EXTRA(NSOutlineView, self)->_autosaveExpandedItems;
}

- (CGFloat) _indentationInWidthOfColumn: (NSTableColumn *) column {
    return column == _outlineTableColumn ? NS_EXTRA(NSOutlineView, self)->_outlineColumnIndentation : 0;
}

- (void) setOutlineTableColumn: (NSTableColumn *) tableColumn {
    if (tableColumn != _outlineTableColumn)
        NS_EXTRA(NSOutlineView, self)->_outlineColumnIndentation = 0;
    [_outlineTableColumn release];
    _outlineTableColumn = [tableColumn retain];
}

- (void) setIndentationPerLevel: (CGFloat) value {
    NS_EXTRA(NSOutlineView, self)->_indentationPerLevel = value;
}

- (void) setAutoresizesOutlineColumn: (BOOL) flag {
    NS_EXTRA(NSOutlineView, self)->_autoresizesOutlineColumn = flag;
}

- (void) setIndentationMarkerFollowsCell: (BOOL) flag {
    NS_EXTRA(NSOutlineView, self)->_indentationMarkerFollowsCell = flag;
}

- (void) setAutosaveExpandedItems: (BOOL) flag {
    NS_EXTRA(NSOutlineView, self)->_autosaveExpandedItems = flag;
}

- (BOOL) _delayResizeButExpandItem: (id) item
                    expandChildren: (BOOL) expandChildren
{
    LOAD_DELEGATE;
    BOOL noteNumberOfRowsChanged = NO;
    // The nil root is always expanded; only its children can be expanded.
    BOOL expandThisItem = item != nil && !isItemExpanded(self, item);

    if (item != nil && ![self isExpandable: item])
        return NO;

    if (expandThisItem &&
        [_delegate respondsToSelector: @selector(outlineView:
                                               shouldExpandItem:)])
        if ([_delegate outlineView: self shouldExpandItem: item] == NO)
            return NO;

    if (expandThisItem) {
        NSDictionary *userInfo = [NSDictionary
                dictionaryWithObjectsAndKeys: item, @"NSObject", nil];
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSOutlineViewItemWillExpandNotification
                              object: self
                            userInfo: userInfo];

        retainItem(self, item);
        NSMapInsert(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState, item, (void *) YES);

        [self invalidateRowCache];
        noteNumberOfRowsChanged = YES;

        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSOutlineViewItemDidExpandNotification
                              object: self
                            userInfo: userInfo];
    }

    if (expandChildren) {
        int i, numberOfChildren =
                       numberOfChildrenOfItemAndReload(self, item, YES);

        for (i = 0; i < numberOfChildren; ++i) {
            id child = childOfItemAtIndex(self, item, i);

            if ([self _delayResizeButExpandItem: child expandChildren: YES])
                noteNumberOfRowsChanged = YES;
        }
    }

    return noteNumberOfRowsChanged;
}

- _objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item {
    LOAD_DATA_SOURCE;
    LOAD_DELEGATE;
    if ([_dataSource respondsToSelector: @selector
                     (outlineView:objectValueForTableColumn:byItem:)])
        return [_dataSource outlineView: self
                objectValueForTableColumn: column
                                   byItem: item];

    // FIXME: Does it actually send this to the delegate too?
    if ([_delegate respondsToSelector: @selector
                   (outlineView:objectValueForTableColumn:byItem:)])
        return [_delegate outlineView: self
                objectValueForTableColumn: column
                                   byItem: item];

    return nil;
}

// With autoresizesOutlineColumn, the outline column follows the indentation of the deepest shown item: each level more
// or less changes its width by indentationPerLevel, within the column's minimum and maximum width. A width set in
// between is kept, and the contents of the cells do not count. A reload changes no width, and the column does not get
// narrower than that again. Observed on macOS 26.7.3 (black-box) for cell-based and view-based outline
// views; tests/appkit-outline-view-column-indentation.m.
- (void) _resizeOutlineColumnForLevels {
    if (!NS_EXTRA(NSOutlineView, self)->_autoresizesOutlineColumn)
        return;
    [self numberOfRows]; // loads the rows, which finds the deepest level

    NSInteger levels = MAX(NS_EXTRA(NSOutlineView, self)->_deepestLevel, NS_EXTRA(NSOutlineView, self)->_leastOutlineColumnLevels);
    NSInteger change = levels - NS_EXTRA(NSOutlineView, self)->_outlineColumnLevels;

    if (change == 0)
        return;
    NS_EXTRA(NSOutlineView, self)->_outlineColumnLevels = levels;
    CGFloat before = [_outlineTableColumn width];
    [self _resizeColumn: _outlineTableColumn
                toWidth: before + change * NS_EXTRA(NSOutlineView, self)->_indentationPerLevel];
    NS_EXTRA(NSOutlineView, self)->_outlineColumnIndentation += [_outlineTableColumn width] - before;
    [_headerView setNeedsDisplay: YES];
}

- (void) expandItem: (id) item expandChildren: (BOOL) expandChildren {
    // Expanding only adds rows, so every selected item keeps a row; the selection follows the items to their new rows.
    NSIndexSet *selectedRows = [self selectedRowIndexes];
    NSArray *selectedItems = [selectedRows count] > 0 ? [self _itemsAtRows: selectedRows] : nil;
    id lastItem = [selectedRows count] > 0 ? [self itemAtRow: [self selectedRow]] : nil;

    if ([self _delayResizeButExpandItem: item expandChildren: expandChildren]) {
        NS_EXTRA(NSOutlineView, self)->_itemsExpandedOrCollapsed = YES;
        [self noteNumberOfRowsChanged];
        if (selectedItems != nil) {
            NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];

            for (id selected in selectedItems) {
                NSInteger row = [self rowForItem: selected];

                if (row >= 0)
                    [rows addIndex: row];
            }
            [self _setLastSelectedRow: [self rowForItem: lastItem]];
            if (![rows isEqualToIndexSet: selectedRows])
                [self _setSelectedRowIndexes: rows announce: NO]; // the same items: no change to post (macOS 26.7.3, 10.14.4)
        }
        [self setNeedsDisplay: YES];
    }
}

- (void) expandItem: (id) item {
    [self expandItem: item expandChildren: NO];
}

// The selection after the rows under the item at itemRow, through lastRow, go away: the rows after them move up, and a
// selected row under the item is no longer selected (the item does not become selected instead). Observed on macOS 26.7.3
// and Mac OS X 10.14.4 (black-box, tests/appkit-outline-view-collapse-selection.m).
- (NSMutableIndexSet *) _selectionAfterCollapsingRow: (NSInteger) itemRow subtreeEnd: (NSInteger) lastRow {
    NSIndexSet *selected = [self selectedRowIndexes];
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];

    for (NSUInteger row = [selected firstIndex]; row != NSNotFound; row = [selected indexGreaterThanIndex: row]) {
        if ((NSInteger) row <= itemRow)
            [result addIndex: row];
        else if ((NSInteger) row > lastRow)
            [result addIndex: row - (lastRow - itemRow)];
    }
    return result;
}

- (void) collapseItem: (id) item collapseChildren: (BOOL) collapseChildren {
    LOAD_DELEGATE;
    BOOL collapseThisItem = item != nil && isItemExpanded(self, item);

    if (collapseThisItem &&
        [_delegate respondsToSelector: @selector(outlineView:
                                               shouldCollapseItem:)])
        if ([_delegate outlineView: self shouldCollapseItem: item] == NO)
            collapseThisItem = NO;

    if (collapseThisItem) {
        NSDictionary *userInfo = [NSDictionary
                dictionaryWithObjectsAndKeys: item, @"NSObject", nil];
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSOutlineViewItemWillCollapseNotification
                              object: self
                            userInfo: userInfo];

        NSInteger itemRow = [self rowForItem: item];
        NSInteger lastRow = itemRow;
        NSInteger itemLevel = [self levelForItem: item];

        // The rows of the item's descendants follow it.
        if (itemRow >= 0)
            while (lastRow + 1 < [self numberOfRows] && [self levelForRow: lastRow + 1] > itemLevel)
                lastRow++;
        NSMutableIndexSet *selection = itemRow >= 0 ? [self _selectionAfterCollapsingRow: itemRow subtreeEnd: lastRow] : nil;
        NSIndexSet *previousSelection = [self selectedRowIndexes];
        NSInteger lastSelectedRow = [self selectedRow];
        BOOL announceSelectionChange = selection != nil && [selection count] < [previousSelection count];
        if (selection != nil && [selection count] == 0 && ![self allowsEmptySelection] && [previousSelection count] > 0 && itemRow >= 0)
            [selection addIndex: (NSUInteger) itemRow];

        retainItem(self, item);
        NSMapInsert(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState, item, (void *) NO);

        [self invalidateRowCache];
        // Set before the row count is noted: that announces nothing more, as no index is out of range any more. A change
        // is announced only when selected rows went away; rows that only moved keep the same items selected (macOS 26.7.3
        // and Mac OS X 10.14.4 post no selection change then).
        if (selection != nil && ![selection isEqualToIndexSet: previousSelection]) {
            if (lastSelectedRow > lastRow)
                [self _setLastSelectedRow: lastSelectedRow - (lastRow - itemRow)];
            else if (lastSelectedRow > itemRow)
                // QUIRK: the row is gone, and the first selected row is the last selected one. Not documented. Evidence: black-box
                // observation on macOS 26.7.3 (tier 2). Test: tests/appkit-table-selected-row.m
                [self _setLastSelectedRow: [selection count] > 0 ? (NSInteger) [selection firstIndex] : -1];
            [self _setSelectedRowIndexes: selection announce: announceSelectionChange];
        }
        NS_EXTRA(NSOutlineView, self)->_itemsExpandedOrCollapsed = YES;
        [self noteNumberOfRowsChanged];

        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSOutlineViewItemDidCollapseNotification
                              object: self
                            userInfo: userInfo];
    }

    if (collapseChildren) {
        NSInteger i, numberOfChildren =
                             numberOfChildrenOfItemAndReload(self, item, YES);

        for (i = 0; i < numberOfChildren; ++i) {
            id child = childOfItemAtIndex(self, item, i);

            [self collapseItem: child collapseChildren: YES];
        }
    }

    [self setNeedsDisplay: YES];
}

- (void) collapseItem: (id) item {
    [self collapseItem: item collapseChildren: NO];
}

- (void) _resetMapTables {
    NSResetMapTable(NS_EXTRA(NSOutlineView, self)->_rowToItem);
    NSResetMapTable(NS_EXTRA(NSOutlineView, self)->_itemToRow);
    NSResetMapTable(NS_EXTRA(NSOutlineView, self)->_itemToParent);
    NSResetMapTable(NS_EXTRA(NSOutlineView, self)->_itemToLevel);
    // NSResetMapTable(_itemToExpansionState);
    NSResetMapTable(NS_EXTRA(NSOutlineView, self)->_itemToNumberOfChildren);
}

- (void) noteNumberOfRowsChanged {
    [self invalidateRowCache];
    // Expanding or collapsing moves items to other rows; cell views are kept
    // per row, so they are made again for the items now there.
    if ([self _delegateMakesCellViews])
        [self _recycleAllCellViews];
    if (NS_EXTRA(NSOutlineView, self)->_itemsExpandedOrCollapsed) {
        NS_EXTRA(NSOutlineView, self)->_itemsExpandedOrCollapsed = NO;
        [self _resizeOutlineColumnForLevels]; // first: the frame is computed from the column widths
    }
    [super noteNumberOfRowsChanged];
}

- (void) reloadData {
    NS_EXTRA(NSOutlineView, self)->_reloadForgetsUnseenItems = YES;
    NS_EXTRA(NSOutlineView, self)->_leastOutlineColumnLevels = NS_EXTRA(NSOutlineView, self)->_outlineColumnLevels;
    [self _resetMapTables];
    [self invalidateRowCache];
    [super reloadData];
}

- (void) reloadItem: (id) item reloadChildren: (BOOL) reloadChildren {
    NS_EXTRA(NSOutlineView, self)->_reloadForgetsUnseenItems = YES;
    if (item == nil)
        NS_EXTRA(NSOutlineView, self)->_leastOutlineColumnLevels = NS_EXTRA(NSOutlineView, self)->_outlineColumnLevels;
    [self _resetMapTables];
    [self invalidateRowCache];
    [self noteNumberOfRowsChanged];
    [self setNeedsDisplay: YES];
}

- (void) reloadItem: (id) item {
    [self reloadItem: item reloadChildren: NO];
}

- (void) insertItemsAtIndexes: (NSIndexSet *) indexes inParent: (id) parent withAnimation: (NSTableViewAnimationOptions) animationOptions {
    [self reloadData];
}

- (void) removeItemsAtIndexes: (NSIndexSet *) indexes inParent: (id) parent withAnimation: (NSTableViewAnimationOptions) animationOptions {
    [self reloadData];
}

- (void) moveItemAtIndex: (NSInteger) fromIndex inParent: (id) oldParent toIndex: (NSInteger) toIndex inParent: (id) newParent {
    [self reloadData];
}

#pragma mark Dragging source

// The table's dragging goes through these, so the data source is asked about items, never rows
- (BOOL) _dataSourceHasPasteboardWriters {
    LOAD_DATA_SOURCE;
    return [_dataSource respondsToSelector: @selector(outlineView:pasteboardWriterForItem:)];
}

- (BOOL) _dataSourceWritesRows {
    return [self _dataSourceHasPasteboardWriters];
}

- (id<NSPasteboardWriting>) _pasteboardWriterForRow: (NSInteger) row {
    LOAD_DATA_SOURCE;
    return [_dataSource outlineView: self pasteboardWriterForItem: [self itemAtRow: row]];
}

- (NSArray *) _itemsAtRows: (NSIndexSet *) rows {
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger row = [rows firstIndex]; row != NSNotFound; row = [rows indexGreaterThanIndex: row]) {
        id item = [self itemAtRow: row];
        if (item != nil)
            [items addObject: item];
    }
    return items;
}

- (void) draggingSession: (NSDraggingSession *) session willBeginAtPoint: (NSPoint) screenPoint {
    LOAD_DATA_SOURCE;
    if ([_dataSource respondsToSelector: @selector(outlineView:draggingSession:willBeginAtPoint:forItems:)])
        [_dataSource outlineView: self
                 draggingSession: session
                willBeginAtPoint: screenPoint
                        forItems: [self _itemsAtRows: NS_EXTRA(NSTableView, self)->_draggedRows ?: [NSIndexSet indexSet]]];
}

- (void) draggingSession: (NSDraggingSession *) session
            endedAtPoint: (NSPoint) screenPoint
               operation: (NSDragOperation) operation
{
    LOAD_DATA_SOURCE;
    if ([_dataSource respondsToSelector: @selector(outlineView:draggingSession:endedAtPoint:operation:)])
        [_dataSource outlineView: self draggingSession: session endedAtPoint: screenPoint operation: operation];
    [NS_EXTRA(NSTableView, self)->_draggedRows release];
    NS_EXTRA(NSTableView, self)->_draggedRows = nil;
}

#pragma mark Drop target

- (NSInteger) _indexOfChild: (id) child inItem: (id) parent {
    LOAD_DATA_SOURCE;
    NSInteger count = [_dataSource outlineView: self numberOfChildrenOfItem: parent];
    for (NSInteger i = 0; i < count; i++) {
        id candidate = [_dataSource outlineView: self child: i ofItem: parent];
        if (candidate == child || [candidate isEqual: child])
            return i;
    }
    return count;
}

- (void) _setDropItem: (id) item index: (NSInteger) index {
    [item retain];
    [NS_EXTRA(NSOutlineView, self)->_dropItem release];
    NS_EXTRA(NSOutlineView, self)->_dropItem = item;
    NS_EXTRA(NSOutlineView, self)->_dropChildIndex = index;
}

// The table's proposal as an item and a child index (black-box observation on macOS 26.7.3 and 10.14.4, test
// appkit-outlineview-drag.m): on a row, on its item; above a row, before that row's item among its siblings, unless
// the row above is deeper, when the point's distance from the outline column's edge picks the level, between the
// row above's item and the row's; below every row, on the root item.
- (void) _proposeDropForPoint: (NSPoint) point {
    [super _proposeDropForPoint: point];
    NSInteger row = NS_EXTRA(NSTableView, self)->_draggingRow;
    NSInteger count = [self numberOfRows];
    if ([self rowAtPoint: point] < 0) {
        [self _setDropItem: nil index: NSOutlineViewDropOnItemIndex];
        return;
    }
    if (NS_EXTRA(NSTableView, self)->_draggingOperation == NSTableViewDropOn) {
        [self _setDropItem: [self itemAtRow: row] index: NSOutlineViewDropOnItemIndex];
        return;
    }
    id below = row < count ? [self itemAtRow: row] : nil;
    NSInteger belowLevel = below != nil ? [self levelForRow: row] : 0;
    id above = row > 0 ? [self itemAtRow: row - 1] : nil;
    NSInteger aboveLevel = above != nil ? [self levelForRow: row - 1] : 0;
    if (below != nil && (above == nil || belowLevel >= aboveLevel)) {
        id parent = [self parentForItem: below];
        [self _setDropItem: parent index: [self _indexOfChild: below inItem: parent]];
        return;
    }
    // After the row above's item, or one of its ancestors down to the row's level
    CGFloat indentation = MAX([self indentationPerLevel], 1);
    NSInteger column = [_tableColumns indexOfObjectIdenticalTo: _outlineTableColumn];
    CGFloat left = column != NSNotFound ? NSMinX([self rectOfColumn: column]) : 0;
    NSInteger level = (NSInteger) floor((point.x - left) / indentation);
    level = MAX(belowLevel, MIN(aboveLevel, level));
    id item = above;
    while (item != nil && [self levelForItem: item] > level)
        item = [self parentForItem: item];
    id parent = [self parentForItem: item];
    [self _setDropItem: parent index: [self _indexOfChild: item inItem: parent] + 1];
}

- (void) setDropItem: (id) item dropChildIndex: (NSInteger) index {
    [self _setDropItem: item index: index];
}

- (BOOL) _dataSourceValidatesDrops {
    LOAD_DATA_SOURCE;
    return [_dataSource respondsToSelector: @selector(outlineView:validateDrop:proposedItem:proposedChildIndex:)];
}

- (NSDragOperation) _dataSourceValidateDrop: (id<NSDraggingInfo>) info {
    LOAD_DATA_SOURCE;
    return [_dataSource outlineView: self
                       validateDrop: info
                       proposedItem: NS_EXTRA(NSOutlineView, self)->_dropItem
                 proposedChildIndex: NS_EXTRA(NSOutlineView, self)->_dropChildIndex];
}

// The table's acceptDrop for a drop forced on it without validateDrop was observed; an outline view's was not, so
// such a drop is refused
- (BOOL) _dataSourceAcceptUnvalidatedDrop: (id<NSDraggingInfo>) info {
    return NO;
}

- (BOOL) _dataSourceAcceptDrop: (id<NSDraggingInfo>) info {
    LOAD_DATA_SOURCE;
    if (![_dataSource respondsToSelector: @selector(outlineView:acceptDrop:item:childIndex:)])
        return NO;
    return [_dataSource outlineView: self
                         acceptDrop: info
                               item: NS_EXTRA(NSOutlineView, self)->_dropItem
                         childIndex: NS_EXTRA(NSOutlineView, self)->_dropChildIndex];
}

// A drop on an item frames its row; one between children shows above the row the table proposed. A drop on the root
// shows none.
- (NSInteger) _dropIndicatorRow {
    if (NS_EXTRA(NSOutlineView, self)->_dropChildIndex == NSOutlineViewDropOnItemIndex)
        return NS_EXTRA(NSOutlineView, self)->_dropItem != nil ? [self rowForItem: NS_EXTRA(NSOutlineView, self)->_dropItem] : -1;
    return [super _dropIndicatorRow];
}

- (BOOL) _dropIndicatorIsOn {
    return NS_EXTRA(NSOutlineView, self)->_dropChildIndex == NSOutlineViewDropOnItemIndex;
}

- (BOOL) shouldCollapseAutoExpandedItemsForDeposited: (BOOL) collapse {
    if (collapse)
        return NO;

    return YES;
}

// The data source is taken as it is. Only the three methods that give the
// items are needed for the outline view to get its content from it: a
// view-based outline view gets its cell views from the delegate and does not
// need outlineView:objectValueForTableColumn:byItem:, and with bound content
// a data source may implement only drag and drop methods. A data source with
// some of the three methods but not all is still set, with a message, as on
// macOS (black-box observation on macOS 10.14.4 and 26.7.3; 10.14.4 logs a
// message then, 26.7.3 does not; neither raises). Test: tests/appkit-outline-view-data-source.m
- (void) setDataSource: dataSource {
    SEL contentSelectors[] = {@selector(outlineView:child:ofItem:),
                              @selector(outlineView:isItemExpandable:),
                              @selector(outlineView:numberOfChildrenOfItem:)};
    NSInteger i, implemented = 0;

    for (i = 0; i < 3; ++i)
        if ([dataSource respondsToSelector: contentSelectors[i]])
            implemented++;
    if (implemented != 0 && implemented != 3)
        NSLog(@"NSOutlineView data source %@ implements only some of outlineView:child:ofItem:, "
              @"outlineView:isItemExpandable: and outlineView:numberOfChildrenOfItem:, "
              @"so the outline view does not take its items from it",
              dataSource);

    storeWeakOwner(&_dataSource, dataSource);
    [self _announceRestoredSortDescriptors];
    [self reloadData];
}

// The data source hears of a change of the sort descriptors as outlineView:sortDescriptorsDidChange:, with the old
// ones, whether a column header was clicked or they were set programmatically.
// Test: tests/appkit-outline-view-sort-descriptors.m
- (void) setSortDescriptors: (NSArray *) value {
    LOAD_DATA_SOURCE;
    NSArray *old = [[self sortDescriptors] retain];
    [super setSortDescriptors: value];
    if ([self sortDescriptors] != old &&
        [_dataSource respondsToSelector: @selector(outlineView:sortDescriptorsDidChange:)])
        [_dataSource outlineView: self sortDescriptorsDidChange: old];
    [old release];
}

- (void) setDelegate: delegate {
    struct {
        NSString *name;
        SEL selector;
    } notes[] = {{NSOutlineViewItemWillExpandNotification,
                  @selector(outlineViewItemWillExpand:)},
                 {NSOutlineViewItemDidExpandNotification,
                  @selector(outlineViewItemDidExpand:)},
                 {NSOutlineViewItemWillCollapseNotification,
                  @selector(outlineViewItemWillCollapse:)},
                 {NSOutlineViewItemDidCollapseNotification,
                  @selector(outlineViewItemDidCollapse:)},
                 {NSOutlineViewColumnDidMoveNotification,
                  @selector(outlineViewColumnDidMove:)},
                 {NSOutlineViewColumnDidResizeNotification,
                  @selector(outlineViewColumnDidResize:)},
                 {NSOutlineViewSelectionIsChangingNotification,
                  @selector(outlineViewSelectionIsChanging:)},
                 {NSOutlineViewSelectionDidChangeNotification,
                  @selector(outlineViewSelectionDidChange:)},
                 {NSControlTextDidBeginEditingNotification,
                  @selector(controlTextDidBeginEditing:)},
                 {NSControlTextDidChangeNotification,
                  @selector(controlTextDidChange:)},
                 {NSControlTextDidEndEditingNotification,
                  @selector(controlTextDidEndEditing:)},
                 {nil, NULL}};
    NSInteger i;

    if (_delegate != nil)
        for (i = 0; notes[i].name != nil; ++i)
            [[NSNotificationCenter defaultCenter] removeObserver: _delegate
                                                            name: notes[i].name
                                                          object: self];

    storeWeakOwner(&_delegate, delegate);
    LOAD_DELEGATE;

    for (i = 0; notes[i].name != nil; ++i)
        if ([_delegate respondsToSelector: notes[i].selector])
            [[NSNotificationCenter defaultCenter] addObserver: _delegate
                                                     selector: notes[i].selector
                                                         name: notes[i].name
                                                       object: self];
}

static void loadItemIntoMapTables(NSOutlineView *self, id item,
                                  NSUInteger *rowCountPtr,
                                  NSUInteger recursionLevel,
                                  NSMapTable *keptExpansionState)
{
    NSInteger i,
            numberOfChildren = numberOfChildrenOfItemAndReload(self, item, YES);

    for (i = 0; i < numberOfChildren; ++i) {
        id child = childOfItemAtIndex(self, item, i);

        NS_EXTRA(NSOutlineView, self)->_deepestLevel = MAX(NS_EXTRA(NSOutlineView, self)->_deepestLevel, (NSInteger) recursionLevel);
        retainItem(self, child);
        if (child != nil) {
            // The expansion state of an item from an earlier load, which is an equal object when the data source makes
            // a new one per call, goes to the new table under this load's item: that one stays held. What no item
            // of this load has is not kept, and its key is never asked for its hash again.
            void *expansion;

            if (NSMapMember(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState, child, NULL, &expansion))
                NSMapInsert(keptExpansionState, child, expansion);
        }

        //   NSLog(@"got child %@ for row %d, level %d", child, *rowCountPtr,
        //   recursionLevel);

        NSMapInsert(NS_EXTRA(NSOutlineView, self)->_rowToItem, (void *) (*rowCountPtr), child);
        if (child != nil) {
            NSMapInsert(NS_EXTRA(NSOutlineView, self)->_itemToRow, child, (void *) (*rowCountPtr));
            NSMapInsert(NS_EXTRA(NSOutlineView, self)->_itemToParent, child, item);
            NSMapInsert(NS_EXTRA(NSOutlineView, self)->_itemToLevel, child, (void *) recursionLevel);
        }

        (*rowCountPtr)++;

        if (isItemExpanded(self, child))
            loadItemIntoMapTables(self, child, rowCountPtr, recursionLevel + 1,
                                  keptExpansionState);
    }
}

// A load that no reload asked for (an expand or a collapse rebuilt the rows) keeps the expansion state of the items it did
// not see: they are below a collapsed item, so expanding that item again shows what was expanded under it. A reloadData or
// reloadItem: forgets them, so after a reload the items below a collapsed item come back collapsed. Observed on macOS 26.7.3
// and Mac OS X 10.14.4 (black-box). Test: tests/appkit-outline-view-expansion-state.m. Without strong references the old
// items' addresses may have been reused, so nothing is kept then.
static void keepExpansionStateOfHiddenItems(NSOutlineView *self, NSMapTable *keptExpansionState) {
    if (NS_EXTRA(NSOutlineView, self)->_doesNotRetainItems)
        return;
    NSMapEnumerator state = NSEnumerateMapTable(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState);
    void *item, *expansion;

    while (NSNextMapEnumeratorPair(&state, &item, &expansion)) {
        if (item == NULL || NSMapMember(keptExpansionState, item, NULL, NULL))
            continue;
        retainItem(self, (id) item);
        NSMapInsert(keptExpansionState, item, expansion);
    }
    NSEndMapTableEnumeration(&state);
}

- (void) loadRootItem {
    // The data source may ask for rows or items while the tables are being
    // filled; answer those from the partial tables instead of recursing.
    if (NS_EXTRA(NSOutlineView, self)->_isBuildingCache)
        return;
    NS_EXTRA(NSOutlineView, self)->_isBuildingCache = YES;

    // The previous items stay alive until the new tables are built: the expansion state is keyed by them.
    NSMutableArray *previousItems = NS_EXTRA(NSOutlineView, self)->_retainedItems;
    NS_EXTRA(NSOutlineView, self)->_retainedItems = nil;
    BOOL loaded = NO;

    [self _resetMapTables];
    NS_EXTRA(NSOutlineView, self)->_numberOfCachedRows = 0;
    NS_EXTRA(NSOutlineView, self)->_deepestLevel = 0;

    NSMapTable *keptExpansionState = createItemKeyedTable(self, NSIntegerMapValueCallBacks);

    @try {
        loadItemIntoMapTables(self, nil, &NS_EXTRA(NSOutlineView, self)->_numberOfCachedRows, 0, keptExpansionState);
        if (!NS_EXTRA(NSOutlineView, self)->_reloadForgetsUnseenItems)
            keepExpansionStateOfHiddenItems(self, keptExpansionState);
        NS_EXTRA(NSOutlineView, self)->_reloadForgetsUnseenItems = NO;

        NSFreeMapTable(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState);
        NS_EXTRA(NSOutlineView, self)->_itemToExpansionState = keptExpansionState;
        keptExpansionState = NULL;
        NS_EXTRA(NSOutlineView, self)->_rowCacheValid = YES;
        loaded = YES;
    } @finally {
        if (keptExpansionState != NULL)
            NSFreeMapTable(keptExpansionState);
        if (!loaded && previousItems != nil) {
            // The data source threw: the expansion state was not replaced, so it is still keyed by the old items.
            if (NS_EXTRA(NSOutlineView, self)->_retainedItems != nil)
                [previousItems addObjectsFromArray: NS_EXTRA(NSOutlineView, self)->_retainedItems];
            [NS_EXTRA(NSOutlineView, self)->_retainedItems release];
            NS_EXTRA(NSOutlineView, self)->_retainedItems = previousItems;
        } else
            [previousItems release];
        NS_EXTRA(NSOutlineView, self)->_isBuildingCache = NO;
    }
}

- (NSInteger) numberOfRows {
    if (!NS_EXTRA(NSOutlineView, self)->_rowCacheValid) {
        [self loadRootItem];
    }

    return NS_EXTRA(NSOutlineView, self)->_numberOfCachedRows;
}

// The rectangle the disclosure triangle draws in.
- (NSRect) _drawingFrameOfOutlineCellAtRow: (NSInteger) row {
    NSInteger column =
            [_tableColumns indexOfObjectIdenticalTo: _outlineTableColumn];
    NSRect result = [super _drawingFrameOfCellAtColumn: column row: row];
    NSInteger level = [self levelForRow: row];
    CGFloat indentPixels = level * NS_EXTRA(NSOutlineView, self)->_indentationPerLevel;

    result.size.width = indentPixels;

    if (NS_EXTRA(NSOutlineView, self)->_indentationMarkerFollowsCell)
        result.origin.x += result.size.width;

    result.size.width = NS_EXTRA(NSOutlineView, self)->_indentationPerLevel;

    return result;
}

- (BOOL) _shouldShowOutlineCellForItem: (id) item {
    LOAD_DELEGATE;
    if (![self isExpandable: item])
        return NO;
    if ([_delegate respondsToSelector: @selector(outlineView:shouldShowOutlineCellForItem:)])
        return [_delegate outlineView: self shouldShowOutlineCellForItem: item];
    return YES;
}

// The disclosure triangle's frame: a fixed 12 points wide, 6 in from the column's edge plus the item's
// indentation (when the marker follows the cell), as high as the row less one point (none without vertical
// spacing), and empty for an item that cannot be expanded or whose delegate hides the outline cell. Black-box observation on macOS 10.14.4 (the indentation per
// level and the spacing did not change the width or the 6).
// Test: tests/appkit-table-cell-frames.m
- (NSRect) frameOfOutlineCellAtRow: (NSInteger) row {
    if (row < 0 || row >= [self numberOfRows])
        return NSZeroRect;

    // The outline column's cell frame is NSZeroRect while that column is hidden (see -[NSTableView rectOfColumn:]); so is this.
    if (_outlineTableColumn == nil || [_outlineTableColumn isHidden])
        return NSZeroRect;

    NSInteger column = [_tableColumns indexOfObjectIdenticalTo: _outlineTableColumn];
    if (column == NSNotFound)
        return NSZeroRect;

    if (![self _shouldShowOutlineCellForItem: [self itemAtRow: row]])
        return NSZeroRect;

    NSRect cell = [super frameOfCellAtColumn: column row: row];
    NSRect result;

    result.origin.x = NSMinX([self rectOfColumn: column]) + 6;
    if (NS_EXTRA(NSOutlineView, self)->_indentationMarkerFollowsCell)
        result.origin.x += [self levelForRow: row] * NS_EXTRA(NSOutlineView, self)->_indentationPerLevel;
    result.origin.y = NSMinY(cell);
    result.size = NSMakeSize(12, NSHeight(cell) - (_intercellSpacing.height > 0 ? 1 : 0));
    return result;
}

- (NSRect) _adjustedFrameOfCellAtColumn: (NSInteger) column
                                    row: (NSInteger) row
                            objectValue: (id) objectValue
{
    LOAD_DELEGATE;
    NSRect cellRect = [super _drawingFrameOfCellAtColumn: column row: row];
    NSTableColumn *tableColumn = [_tableColumns objectAtIndex: column];

    if (tableColumn == _outlineTableColumn) {
        NSCell *dataCell = [self _dataCellForTableColumn: tableColumn row: row fromDelegate: NULL];
        CGFloat colMaxX = NSMaxX(cellRect);
        CGFloat indentPixels = [self levelForRow: row] * NS_EXTRA(NSOutlineView, self)->_indentationPerLevel;
        CGFloat inset = (indentPixels + _standardRowHeight) + _intercellSpacing.width;
        CGFloat availableWidth = MAX(0.0, cellRect.size.width - inset);
        CGFloat cellWidth;

        cellRect.origin.x = MIN(cellRect.origin.x + inset, colMaxX);

        // instead, give the delegate an opportunity to provide the cell width.
        // (i was keying on attributed string value width, but this broke when i
        // tried to use an NSBrowserCell, naturally..

        if ([_delegate respondsToSelector: @selector
                       (outlineView:widthOfCell:forTableColumn:byItem:)]) {
            cellWidth = [_delegate outlineView: self
                                   widthOfCell: dataCell
                                forTableColumn: tableColumn
                                        byItem: [self itemAtRow: row]] +
                        _intercellSpacing.width;
        } else {
#if 1
            // this is more NSTableView-ish behavior.
            cellWidth = availableWidth;
#else
            [dataCell setObjectValue: objectValue];

            cellWidth = [dataCell cellSize].width + _intercellSpacing.width;
#endif
        }

        // since we shrink the cell frame to fit the title, when editing occurs,
        // we need to pad the frame slightly so that the entire title will be
        // visible in the editing cell (space permitting in the column)
        if (column == _editedColumn && row == _editedRow)
            cellWidth += NS_EXTRA(NSOutlineView, self)->_editingCellPadding;

        cellRect.size.width = MAX(0.0, MIN(cellWidth, availableWidth));
    }

    return cellRect;
}

- (NSRect) _drawingFrameOfCellAtColumn: (NSInteger) column row: (NSInteger) row {
    NSTableColumn *tableColumn = [_tableColumns objectAtIndex: column];

    if (tableColumn == _outlineTableColumn) {
        id objectValue =
                [self _objectValueForTableColumn: tableColumn
                                          byItem: [self itemAtRow: row]];

        // A cell view is indented whatever its object value, and so is a cell whose value is bound.
        if (objectValue != nil || [self _delegateMakesCellViews] || [tableColumn _binderForBinding: @"value"] != nil)
            return [self _adjustedFrameOfCellAtColumn: column
                                                  row: row
                                          objectValue: objectValue];
    }

    return [super _drawingFrameOfCellAtColumn: column row: row];
}

// The cell of the outline column is indented by the marker's area, 16 points, and by the item's level times
// the indentation per level, which also narrows it. Black-box observation on macOS 10.14.4; the 16 did not
// follow the indentation per level or the spacing.
// Test: tests/appkit-table-cell-frames.m
- (NSRect) frameOfCellAtColumn: (NSInteger) column row: (NSInteger) row {
    NSRect frame = [super frameOfCellAtColumn: column row: row];
    NSTableColumn *tableColumn = column >= 0 && column < (NSInteger) [_tableColumns count] ? [_tableColumns objectAtIndex: column] : nil;

    if (tableColumn != nil && tableColumn == _outlineTableColumn && !NSIsEmptyRect(frame) &&
        ([self _delegateMakesCellViews] || [tableColumn _binderForBinding: @"value"] != nil ||
         [self _objectValueForTableColumn: tableColumn byItem: [self itemAtRow: row]] != nil)) {
        CGFloat inset = 16 + [self levelForRow: row] * NS_EXTRA(NSOutlineView, self)->_indentationPerLevel;

        frame.origin.x += inset;
        frame.size.width -= inset;
    }
    return frame;
}

- (void) _drawGridForItem: (id) item
                    style: (NSGraphicsStyle *) style
                    level: (NSInteger) level
{
    NSInteger column = [_tableColumns indexOfObject: _outlineTableColumn];
    NSInteger row = [self rowForItem: item];
    NSRect myFrame = [self _drawingFrameOfCellAtColumn: column row: row];

    if (level > 0) {
        NSRect rect = myFrame;

        // it is safe to assume that all marker cells are the same size.
        rect.origin.x -= rect.size.width / 2;
        rect.size.width += rect.size.width / 2;
        rect.origin.y += (rect.size.height / 2) - 1;
        rect.size.height = 1;

        [style drawOutlineViewGridInRect: rect];
    }

    if (isItemExpanded(self, item)) {
        NSInteger i, numberOfChildren =
                             numberOfChildrenOfItemAndReload(self, item, NO);
        id lastChild = nil;

        for (i = 0; i < numberOfChildren; i++) {
            lastChild = childOfItemAtIndex(self, item, i);
            [self _drawGridForItem: lastChild style: style level: level + 1];
        }

        if (lastChild != nil) {
            NSRect rect = myFrame;
            NSRect lastChildRect =
                    [self _drawingFrameOfCellAtColumn: column
                                                  row: [self rowForItem: lastChild]];
            CGFloat delta = lastChildRect.origin.y - myFrame.origin.y;

            // it is safe to assume that all rows are the same height.
            rect.origin.x += (rect.size.width / 2) - 1;
            rect.size.width = 1;
            rect.origin.y += rect.size.height / 2;
            rect.size.height = delta;

            [style drawOutlineViewGridInRect: rect];
        }
    }
}

- (void) drawGridInClipRect: (NSRect) clipRect {
    // this doesn't look right at all when the indentation marker isn't set to
    // follow the cell
    NSGraphicsStyle *style = [self graphicsStyle];
    BOOL temp = NS_EXTRA(NSOutlineView, self)->_indentationMarkerFollowsCell;
    NSInteger i, count = numberOfChildrenOfItemAndReload(self, nil, NO);

    [[NSColor grayColor] setStroke];

    [self setIndentationMarkerFollowsCell: YES];
    for (i = 0; i < count; i++)
        [self _drawGridForItem: childOfItemAtIndex(self, nil, i)
                         style: style
                         level: 0];
    [self setIndentationMarkerFollowsCell: temp];

    [super drawGridInClipRect: clipRect];
}

#pragma mark View-based outline views

// An outline view is view-based when its delegate makes the cell views with
// outlineView:viewForTableColumn:item:. The table view machinery for cell
// views is used with the outline view's delegate and data source methods,
// which take items instead of rows; the cell view of the outline column is
// indented by the item's level, as frameOfCellAtColumn:row: gives.
// Test: tests/appkit-outline-view-cell-views.m
- (BOOL) _delegateMakesCellViews {
    LOAD_DELEGATE;
    return [_delegate respondsToSelector: @selector(outlineView:viewForTableColumn:item:)];
}

- (NSView *) _delegateCellViewForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DELEGATE;
    return [_delegate outlineView: self viewForTableColumn: column item: [self itemAtRow: row]];
}

- (NSCell *) _delegateDataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DELEGATE;
    if (![_delegate respondsToSelector: @selector(outlineView:dataCellForTableColumn:item:)])
        return nil;
    return [_delegate outlineView: self dataCellForTableColumn: column item: [self itemAtRow: row]];
}

// The row views of an outline view come from its delegate's item methods.
- (NSTableRowView *) _delegateRowViewForRow: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:rowViewForItem:)])
        return [_delegate outlineView: self rowViewForItem: [self itemAtRow: row]];
    return nil;
}

- (BOOL) _delegateSuppliesRowHeights {
    LOAD_DELEGATE;
    return ![self usesAutomaticRowHeights] && _delegate != nil &&
           [_delegate respondsToSelector: @selector(outlineView:heightOfRowByItem:)];
}

- (CGFloat) _delegateHeightOfRow: (NSInteger) row {
    LOAD_DELEGATE;
    id item = [self itemAtRow: row];

    if (item == nil)
        return [self _effectiveRowHeight];
    return [_delegate outlineView: self heightOfRowByItem: item];
}

- (void) didAddRowView: (NSTableRowView *) rowView forRow: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:didAddRowView:forRow:)])
        [_delegate outlineView: self didAddRowView: rowView forRow: row];
}

- (void) didRemoveRowView: (NSTableRowView *) rowView forRow: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:didRemoveRowView:forRow:)])
        [_delegate outlineView: self didRemoveRowView: rowView forRow: row];
}

// A cell view gets the value its data source has for its item. With bound content and no such data source it gets the
// model object of the item's tree node.
// QUIRK: an outline view bound to a tree controller sets the objectValue of the cell views its delegate makes, to the
// represented object of the item's node (not the node). Not documented. Evidence: black-box observation on macOS 26.1
// (tier 2), probe p29: "[outline] objectValue of a cell view the delegate did not give one: class Node" (the model
// class; a tree node would be NSTreeNode). Not observed: a view whose delegate gave it an object value (it is replaced
// here, as a reused view would otherwise keep its last row's object) and a group row (treated like the other rows).
// Test: tests/appkit-outline-view-navigator.m
- (void) _setObjectValueOfCellView: (NSView *) view column: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DATA_SOURCE;
    if (![view respondsToSelector: @selector(setObjectValue:)])
        return;
    id item = [self itemAtRow: row];

    if ([_dataSource respondsToSelector: @selector(outlineView:objectValueForTableColumn:byItem:)])
        [(id) view setObjectValue: [_dataSource outlineView: self objectValueForTableColumn: column byItem: item]];
    else if (!usesDataSourceContent(self) && [self _binderForBinding: @"content"] != nil &&
             [item isKindOfClass: [NSTreeNode class]])
        [(id) view setObjectValue: [item representedObject]];
}

- (BOOL) _isGroupRow: (NSInteger) row {
    LOAD_DELEGATE;
    return [_delegate respondsToSelector: @selector(outlineView:isGroupItem:)] &&
           [_delegate outlineView: self isGroupItem: [self itemAtRow: row]];
}

// The disclosure triangle of an expandable item, which the delegate can hide
// with outlineView:shouldShowOutlineCellForItem:.
- (void) _drawOutlineCellAtRow: (NSInteger) row {
    LOAD_DELEGATE;
    if (_outlineTableColumn == nil || [_outlineTableColumn isHidden])
        return;
    NSInteger outlineCol = [_tableColumns indexOfObjectIdenticalTo: _outlineTableColumn];
    if (outlineCol == NSNotFound)
        return;

    id item = [self itemAtRow: row];
    if (![self _shouldShowOutlineCellForItem: item])
        return;

    NSRect outlineCellFrame = [self _drawingFrameOfOutlineCellAtRow: row];
    if (NSIsEmptyRect(outlineCellFrame))
        return;
    [_markerCell setState: isItemExpanded(self, item) ? NSOnState : NSOffState];
    if (![self _delegateMakesCellViews] &&
        [_delegate respondsToSelector: @selector(outlineView:willDisplayOutlineCell:forTableColumn:item:)]) {
        [_delegate outlineView: self
                willDisplayOutlineCell: _markerCell
                        forTableColumn: _outlineTableColumn
                                  item: item];
    }
    [_markerCell setControlView: self];
    [NSGraphicsContext saveGraphicsState];
    NSRectClip([self rectOfColumn: outlineCol]);
    [_markerCell drawWithFrame: outlineCellFrame inView: self];
    [NSGraphicsContext restoreGraphicsState];
}

- (void) drawRow: (NSInteger) row clipRect: (NSRect) rect {
    if ([self _delegateMakesCellViews]) {
        if (row < 0 || row >= [self numberOfRows])
            [NSException raise: NSInvalidArgumentException
                        format: @"invalid row in drawRow:clipRect:"];
        [super drawRow: row clipRect: rect];
        if (_outlineTableColumn != nil && ![self _isGroupRow: row])
            [self _drawOutlineCellAtRow: row];
        return;
    }

    // FIXME: This should be changed to just call super, then draw the markers
    // But there are some fine differences with _adjustedFrame in NSTableView
    NSRange visibleColumns = [self columnsInRect: rect];
    NSInteger drawThisColumn = visibleColumns.location;

    if (row < 0 || row >= [self numberOfRows])
        [NSException raise: NSInvalidArgumentException
                    format: @"invalid row in drawRow:clipRect:"];

    // The disclosure triangle of an expandable item is drawn on top of its group cell (observed on macOS 26.1).
    if ([self _drawGroupDataCellAtRow: row]) {
        if (_outlineTableColumn != nil)
            [self _drawOutlineCellAtRow: row];
        return;
    }

    for (; drawThisColumn < NSMaxRange(visibleColumns); drawThisColumn++) {
        if ([[_tableColumns objectAtIndex: drawThisColumn] isHidden])
            continue;

        if (row == _editedRow && drawThisColumn == _editedColumn &&
            _editingCell != nil) {
            [_backgroundColor setFill];
            NSRectFill(NS_EXTRA(NSTableView, self)->_editingBorder);
            [_editingCell setControlView: self];
            [_editingCell drawWithFrame: NS_EXTRA(NSTableView, self)->_editingFrame inView: self];
            if ([_editingCell focusRingType] != NSFocusRingTypeNone) {
                [NSGraphicsContext saveGraphicsState];
                NSSetFocusRingStyle(NSFocusRingOnly);
                NSRectFill(NS_EXTRA(NSTableView, self)->_editingBorder);
                [NSGraphicsContext restoreGraphicsState];
            }
        } else {
            NSCell *dataCell = [self preparedCellAtColumn: drawThisColumn
                                                      row: row];
            NSRect cellRect = [self _drawingFrameOfCellAtColumn: drawThisColumn
                                                            row: row];
            [NSGraphicsContext saveGraphicsState];
            NSRectClip(cellRect);
            [dataCell drawWithFrame: cellRect inView: self];
            [NSGraphicsContext restoreGraphicsState];
        }

        // Marker cell is drawn after data cell so it is on top
        if ([_tableColumns objectAtIndex: drawThisColumn] == _outlineTableColumn)
            [self _drawOutlineCellAtRow: row];
    }
}

// intercept mouse clicks destined for the "dead space" in the indented area or
// the triangle. proper adjustment of the highlighted area in the outline column
// is performed elsewhere.
- (void) mouseDown: (NSEvent *) event {
    NSPoint location = [self convertPoint: [event locationInWindow]
                                 fromView: nil];

    NS_EXTRA(NSTableView, self)->_clickedColumn = [self columnAtPoint: location];
    NS_EXTRA(NSTableView, self)->_clickedRow = [self rowAtPoint: location];
    NS_EXTRA(NSOutlineView, self)->_clickedItem = [self itemAtRow: NS_EXTRA(NSTableView, self)->_clickedRow];

    if (NS_EXTRA(NSTableView, self)->_clickedColumn >= 0 && NS_EXTRA(NSTableView, self)->_clickedRow >= 0 &&
        [_tableColumns objectAtIndex: NS_EXTRA(NSTableView, self)->_clickedColumn] == _outlineTableColumn) {
        if (NSPointInRect(location,
                          [self frameOfOutlineCellAtRow: NS_EXTRA(NSTableView, self)->_clickedRow]) &&
            [self isExpandable: NS_EXTRA(NSOutlineView, self)->_clickedItem]) {
            if (isItemExpanded(self, NS_EXTRA(NSOutlineView, self)->_clickedItem) == NO)
                [self expandItem: NS_EXTRA(NSOutlineView, self)->_clickedItem];
            else
                [self collapseItem: NS_EXTRA(NSOutlineView, self)->_clickedItem];

            // The click is over; see the QUIRK note above forgetClickedCell in NSTableView.m. It sent no action.
            NS_EXTRA(NSTableView, self)->_clickedColumn = -1;
            NS_EXTRA(NSTableView, self)->_clickedRow = -1;
            return;
        }
    }

    [super mouseDown: event];
}

// Arrow keys on the selected rows: Right expands, Left collapses and, on a row
// that is not expanded, selects its parent; with Option the children go too.
- (void) _expandSelection: (BOOL) expand children: (BOOL) children {
    NSMutableArray *items = [NSMutableArray array];

    // Collect the items first: expanding or collapsing moves the rows
    for (NSUInteger row = [[self selectedRowIndexes] firstIndex]; row != NSNotFound;
         row = [[self selectedRowIndexes] indexGreaterThanIndex: row]) {
        id item = [self itemAtRow: row];

        if (item != nil)
            [items addObject: item];
    }

    BOOL changed = NO;

    for (id item in items) {
        if (![self isExpandable: item])
            continue;
        // An item that is already expanded stays as it is, with Option too (black-box observation on macOS 26.7.3
        // and Mac OS X 10.14.4; tests/appkit-outline-view-arrow-keys.m)
        if (expand && ![self isItemExpanded: item]) {
            [self expandItem: item expandChildren: children];
            changed = YES;
        } else if (!expand && [self isItemExpanded: item]) {
            [self collapseItem: item collapseChildren: children];
            changed = YES;
        }
    }
    if (changed || expand || [items count] != 1)
        return;

    id parent = [self parentForItem: [items objectAtIndex: 0]];
    NSInteger parentRow = parent != nil ? [self rowForItem: parent] : -1;

    if (parentRow >= 0 && [self delegateSelectionShouldChange] &&
        [self _userSelectRowIndexes: [NSIndexSet indexSetWithIndex: parentRow] byExtendingSelection: NO])
        [self scrollRowToVisible: parentRow];
}

- (void) keyDown: (NSEvent *) event {
    NSString *characters = [event charactersIgnoringModifiers];
    NSEventModifierFlags flags = [event modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
    NSEventModifierFlags others = NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagCommand;

    if ([characters length] == 1 && !(flags & others)) {
        unichar key = [characters characterAtIndex: 0];

        if (key == NSRightArrowFunctionKey || key == NSLeftArrowFunctionKey) {
            [self _expandSelection: key == NSRightArrowFunctionKey children: (flags & NSEventModifierFlagOption) != 0];
            return;
        }
    }
    [super keyDown: event];
}

//
// NSTableColumn delegate override methods
//
- (NSString *) _typeSelectStringForColumn: (NSTableColumn *) column row: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:typeSelectStringForTableColumn:item:)])
        return [_delegate outlineView: self typeSelectStringForTableColumn: column item: [self itemAtRow: row]];
    // Keep the row callback available to existing delegates.
    return [super _typeSelectStringForColumn: column row: row];
}

- (BOOL) _shouldTypeSelectForEvent: (NSEvent *) event withCurrentSearchString: (NSString *) search {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:shouldTypeSelectForEvent:withCurrentSearchString:)])
        return [_delegate outlineView: self shouldTypeSelectForEvent: event withCurrentSearchString: search];
    return [super _shouldTypeSelectForEvent: event withCurrentSearchString: search];
}

- (NSInteger) _typeSelectMatchFromRow: (NSInteger) startRow toRow: (NSInteger) endRow forString: (NSString *) search {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:nextTypeSelectMatchFromItem:toItem:forString:)]) {
        id match = [_delegate outlineView: self nextTypeSelectMatchFromItem: [self itemAtRow: startRow]
                                    toItem: [self itemAtRow: endRow] forString: search];
        return match != nil ? [self rowForItem: match] : -1;
    }
    return [super _typeSelectMatchFromRow: startRow toRow: endRow forString: search];
}

- (BOOL) delegateShouldSelectTableColumn: (NSTableColumn *) tableColumn {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:
                                               shouldSelectTableColumn:)])
        return [_delegate outlineView: self
                shouldSelectTableColumn: tableColumn];

    return YES;
}

- (BOOL) delegateShouldSelectRow: (NSInteger) row {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:
                                               shouldSelectItem:)])
        return [_delegate outlineView: self
                     shouldSelectItem: [self itemAtRow: row]];

    return YES;
}

- (BOOL) delegateShouldEditTableColumn: (NSTableColumn *) tableColumn
                                   row: (NSInteger) row
{
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector(outlineView:
                                               shouldEditTableColumn:item:)])
        return [_delegate outlineView: self
                shouldEditTableColumn: tableColumn
                                 item: [self itemAtRow: row]];

    return YES;
}

- (BOOL) delegateSelectionShouldChange {
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector
                   (selectionShouldChangeInOutlineView:)])
        return [_delegate selectionShouldChangeInOutlineView: self];

    return YES;
}

- (void) noteSelectionIsChanging {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSOutlineViewSelectionIsChangingNotification
                          object: self];
}

- (void) noteSelectionDidChange {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSOutlineViewSelectionDidChangeNotification
                          object: self];
}

- (void) noteColumnDidResizeWithOldWidth: (CGFloat) oldWidth {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSOutlineViewColumnDidResizeNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObjectsAndKeys:
                                                  [NSNumber numberWithFloat:
                                                                    oldWidth],
                                                  @"NSOldWidth", nil]];
}

- (BOOL) dataSourceCanSetObjectValue {
    LOAD_DATA_SOURCE;
    return [_dataSource respondsToSelector: @selector
                        (outlineView:setObjectValue:forTableColumn:byItem:)];
}

- (void) dataSourceSetObjectValue: (id) object
                   forTableColumn: (NSTableColumn *) tableColumn
                              row: (NSInteger) row
{
    LOAD_DATA_SOURCE;
    [_dataSource outlineView: self
              setObjectValue: object
              forTableColumn: tableColumn
                      byItem: [self itemAtRow: row]];
}

- (id) dataSourceObjectValueForTableColumn: (NSTableColumn *) tableColumn
                                       row: (NSInteger) row
{
    LOAD_DATA_SOURCE;
    // Bound columns get their values from -[NSTableColumn prepareCell:inRow:].
    if (![_dataSource respondsToSelector: @selector
                      (outlineView:objectValueForTableColumn:byItem:)])
        return nil;
    return [_dataSource outlineView: self
            objectValueForTableColumn: tableColumn
                               byItem: [self itemAtRow: row]];
}

#pragma mark Tree controller bindings

- (id) _replacementKeyPathForBinding: (id) binding {
    if ([binding isEqual: @"selectionIndexPaths"])
        return @"selectedIndexPaths";
    return [super _replacementKeyPathForBinding: binding];
}

- (void) _establishBindingsWithDestinationIfUnbound: (id) destination {
    if (![destination isKindOfClass: [NSTreeController class]]) {
        [super _establishBindingsWithDestinationIfUnbound: destination];
        return;
    }
    if ([[self _allUsedBinders] count] == 0) {
        [self bind: @"content"
                   toObject: destination
                withKeyPath: @"arrangedObjects"
                    options: nil];
        [self _handSavedSortDescriptorsTo: destination];
        [self bind: @"sortDescriptors"
                   toObject: destination
                withKeyPath: @"sortDescriptors"
                    options: nil];
        [self bind: @"selectionIndexPaths"
                   toObject: destination
                withKeyPath: @"selectionIndexPaths"
                    options: nil];
    }
}

// A tree controller that replaced its nodes leaves expansion state keyed by the old ones. While the outline view retains
// its items they stay alive during the reload, which forgets what it does not find again, and a node the controller kept
// (one item's children changed) keeps its state. Without that retaining an old node's address may be a new node's.
- (void) _boundValuesChanged {
    if (!usesDataSourceContent(self) && NS_EXTRA(NSOutlineView, self)->_doesNotRetainItems)
        NSResetMapTable(NS_EXTRA(NSOutlineView, self)->_itemToExpansionState);
    [super _boundValuesChanged];
}

// KVC key "selectedIndexPaths": the selected rows as tree node index paths.
- (NSArray *) _selectedIndexPaths {
    NSMutableArray *paths = [NSMutableArray array];
    NSIndexSet *rows = [self selectedRowIndexes];
    NSUInteger row;

    for (row = [rows firstIndex]; row != NSNotFound;
         row = [rows indexGreaterThanIndex: row]) {
        id item = [self itemAtRow: row];
        if ([item isKindOfClass: [NSTreeNode class]])
            [paths addObject: [item indexPath]];
    }
    return paths;
}

- (void) _setSelectedIndexPaths: (NSArray *) paths {
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    NSTreeNode *root = boundNode(self, nil);
    void *row;

    for (NSIndexPath *path in paths) {
        NSTreeNode *node = [root descendantNodeAtIndexPath: path];
        if (node == nil)
            continue;
        // A selected node under a collapsed parent has no row until it is revealed.
        NSMutableArray *ancestors = [NSMutableArray array];
        for (NSTreeNode *parent = [node parentNode]; parent != nil && parent != root;
             parent = [parent parentNode])
            [ancestors insertObject: parent atIndex: 0];
        for (NSTreeNode *parent in ancestors)
            if (!isItemExpanded(self, parent))
                [self expandItem: parent];
        [self numberOfRows]; // loads the row map
        if (NSMapMember(NS_EXTRA(NSOutlineView, self)->_itemToRow, node, NULL, &row))
            [rows addIndex: (NSUInteger) row];
    }
    [self selectRowIndexes: rows byExtendingSelection: NO];
}

- (void) _willDisplayCell: (NSCell *) cell
           forTableColumn: (NSTableColumn *) column
                      row: (NSInteger) row
{
    LOAD_DELEGATE;
    if ([_delegate respondsToSelector: @selector
                   (outlineView:willDisplayCell:forTableColumn:item:)])
        [_delegate outlineView: self
                willDisplayCell: cell
                 forTableColumn: column
                           item: [self itemAtRow: row]];
}

@end
