/* Copyright (c) 2007-2008 Johannes Fortmann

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
#import "NSObservationProxy.h"
#import "_NSControllerArray.h"
#import <AppKit/NSArrayController.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSException.h>
#import <Foundation/NSIndexSet.h>
#import <Foundation/NSKeyValueCoding.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSSortDescriptor.h>
#import <Foundation/NSString.h>
#import <objc/runtime.h>

/*
 * Implementation Notes
 *
 * _arrangedObjects is a cache of a particular arrangement of the content as
 * established by invoking arrangeObjects: with the content array
 *
 * Unless the controller is configured to automatically rearrange its objects
 * when there are changes to the content, it's up to the implementation to keep
 * the _arrangedObjects cache and the _content in sync. This means that objects
 * need to be added and removed from both.
 *
 * Selection Indexes reference into the arrangedObjects array.
 */

@interface NSObjectController (private)
- (id) _defaultNewObject;
- (void) _selectionWillChange;
- (void) _selectionDidChange;
- (void) _contentWasSet;
@end

@interface NSArrayController (forwardRefs)
- (void) _setArrangedObjects: (id) value;
- (void) _setContentArray: (id) value;
- (id) _contentArray;
@end

/* Observes the content objects for the keys that affect the arrangement and
 * rearranges the owner when one of them changes. Holds the owner unretained: the
 * owner holds this object as an associated object and drops it in -dealloc. */
@interface _NSArrayControllerCriteriaObserver : NSObject {
    NSArrayController *_controller;
    NSArray *_objects;
    NSArray *_keyPaths;
    NSMutableArray *_pairs;   // {object, keyPath} for each observation that was added
    NSMutableSet *_logged;    // key paths already reported as unobservable
}
- (id) initWithController: (NSArrayController *) controller;
- (void) observeObjects: (NSArray *) objects keyPaths: (NSArray *) keyPaths;
- (void) stop;
@end

static char criteriaObserverKey;

@implementation _NSArrayControllerCriteriaObserver

- (id) initWithController: (NSArrayController *) controller {
    if ((self = [super init])) {
        _controller = controller;
        _pairs = [[NSMutableArray alloc] init];
        _logged = [[NSMutableSet alloc] init];
    }
    return self;
}

// Stops all observation; the owner calls this before it goes away, so an observer that
// outlives it neither observes nor messages it.
- (void) stop {
    [self observeObjects: nil keyPaths: nil];
    _controller = nil;
}

- (void) dealloc {
    [self stop];
    [_pairs release];
    [_logged release];
    [super dealloc];
}

- (void) observeObjects: (NSArray *) objects keyPaths: (NSArray *) keyPaths {
    NSUInteger count = [objects count];
    NSUInteger i, j;
    if ([keyPaths isEqual: _keyPaths] && count == [_objects count]) {
        for (i = 0; i < count; i++) {
            if ([objects objectAtIndex: i] != [_objects objectAtIndex: i])
                break;
        }
        if (i == count) {
            return;
        }
    }

    for (NSArray *pair in _pairs) {
        [[pair objectAtIndex: 0] removeObserver: self
                                     forKeyPath: [pair objectAtIndex: 1]
                                        context: &criteriaObserverKey];
    }
    [_pairs removeAllObjects];
    [_objects release];
    _objects = [objects copy];
    [_keyPaths release];
    _keyPaths = [keyPaths copy];

    for (i = 0; i < count; i++) {
        id object = [objects objectAtIndex: i];
        for (j = 0; j < [keyPaths count]; j++) {
            NSString *keyPath = [keyPaths objectAtIndex: j];
            @try {
                [object addObserver: self
                         forKeyPath: keyPath
                            options: 0
                            context: &criteriaObserverKey];
                [_pairs addObject: [NSArray arrayWithObjects: object, keyPath, nil]];
            } @catch (NSException *e) {
                @try { // undo a partial registration
                    [object removeObserver: self forKeyPath: keyPath context: &criteriaObserverKey];
                } @catch (NSException *ignored) {
                }
                if (![_logged containsObject: keyPath]) {
                    [_logged addObject: keyPath];
                    NSLog(@"NSArrayController: cannot observe \"%@\" on %@ for automatic "
                          @"rearrangement: %@",
                          keyPath, [object class], [e reason]);
                }
            }
        }
    }
}

- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    if (context != &criteriaObserverKey) {
        [super observeValueForKeyPath: keyPath ofObject: object change: change context: context];
        return;
    }
    [_controller rearrangeObjects];
}

@end

static void collectExpressionKeyPaths(NSExpression *e, NSMutableArray *keyPaths);

static void collectPredicateKeyPaths(NSPredicate *predicate, NSMutableArray *keyPaths) {
    if ([predicate isKindOfClass: [NSCompoundPredicate class]]) {
        for (NSPredicate *sub in [(NSCompoundPredicate *) predicate subpredicates]) {
            collectPredicateKeyPaths(sub, keyPaths);
        }
    } else if ([predicate isKindOfClass: [NSComparisonPredicate class]]) {
        collectExpressionKeyPaths([(NSComparisonPredicate *) predicate leftExpression], keyPaths);
        collectExpressionKeyPaths([(NSComparisonPredicate *) predicate rightExpression], keyPaths);
    }
}

// Key paths of an expression. Only a key path expression contributes: on macOS 26.7.3 the arrangement criteria of a
// filter predicate hold the key paths compared directly, but not the ones that sit inside a function call
// (abs(score)) or a subquery.
static void collectExpressionKeyPaths(NSExpression *e, NSMutableArray *keyPaths) {
    if ([e expressionType] == NSKeyPathExpressionType && ![keyPaths containsObject: [e keyPath]]) {
        [keyPaths addObject: [e keyPath]];
    }
}

@interface NSArray (private)
- (NSUInteger) _insertObject: (id) obj inArraySortedByDescriptors: (id) desc;
@end

@implementation NSArrayController

#pragma mark -
#pragma mark Initialization and Tear Down

+ (void) initialize {
    [self setKeys: [NSArray arrayWithObjects: @"content", nil]
            triggerChangeNotificationsForDependentKey: @"contentArray"];

    [self setKeys: [NSArray arrayWithObjects: @"selectionIndexes", nil]
            triggerChangeNotificationsForDependentKey: @"canRemove"];
    [self setKeys: [NSArray arrayWithObjects: @"selectionIndexes", nil]
            triggerChangeNotificationsForDependentKey: @"canSelectNext"];
    [self setKeys: [NSArray arrayWithObjects: @"selectionIndexes", nil]
            triggerChangeNotificationsForDependentKey: @"canSelectPrevious"];
}

// QUIRK: the controller posts the changes of these keys itself, once per
// actual change (-setSelectionIndexes: and the other selection setters return
// BOOL, which automatic notification does not support), and observing them
// leaves the controller's class alone. Not documented. Evidence: black-box
// observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/appkit-arraycontroller-kvo.m
+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    static NSSet *manualKeys;
    if (manualKeys == nil)
        manualKeys = [[NSSet alloc] initWithObjects: @"selectionIndexes", @"selectionIndex", @"arrangedObjects",
                                                     @"sortDescriptors", @"filterPredicate", @"avoidsEmptySelection",
                                                     @"preservesSelection", @"selectsInsertedObjects",
                                                     @"automaticallyRearrangesObjects",
                                                     @"clearsFilterPredicateOnInsertion",
                                                     @"alwaysUsesMultipleValuesMarker", @"canSelectNext", nil];
    if ([manualKeys containsObject: key])
        return NO;
    return [super automaticallyNotifiesObserversForKey: key];
}

- (id) initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        if ((self = [super initWithCoder: coder])) {
            NSInteger version = [coder versionForClassName: @"NSArrayController"];
            char avoidsEmptySelection = 1, preservesSelection = 1, selectsInsertedObjects = 1, filterRestrictsInsertion = 1;
            char alwaysUsesMultipleValuesMarker = 0, clearsFilterPredicateOnInsertion = 1;
            id sortDescriptors = nil, filterPredicate = nil;

            // Four flag bytes, the sort descriptors and, from version 1, the filter predicate
            // and two more flag bytes; from version 2 a final byte of unknown meaning. Without
            // the later fields the multiple-values marker is off and filters clear on insertion.
            [coder decodeValuesOfObjCTypes: "cccc", &avoidsEmptySelection, &preservesSelection, &selectsInsertedObjects,
                                            &filterRestrictsInsertion];
            sortDescriptors = [[coder decodeObject] retain];
            if (version >= 1) {
                filterPredicate = [[coder decodeObject] retain];
                [coder decodeValuesOfObjCTypes: "cc", &alwaysUsesMultipleValuesMarker, &clearsFilterPredicateOnInsertion];
            }
            if (version >= 2) {
                char unknownByte;
                [coder decodeValuesOfObjCTypes: "c", &unknownByte];
            }

            _flags.avoidsEmptySelection = avoidsEmptySelection != 0;
            _flags.preservesSelection = preservesSelection != 0;
            _flags.selectsInsertedObjects = selectsInsertedObjects != 0;
            _flags.filterRestrictsInsertion = filterRestrictsInsertion != 0;
            _flags.alwaysUsesMultipleValuesMarker = alwaysUsesMultipleValuesMarker != 0;
            _flags.clearsFilterPredicateOnInsertion = clearsFilterPredicateOnInsertion != 0;
            if ([sortDescriptors isKindOfClass: [NSArray class]])
                _sortDescriptors = [sortDescriptors copy];
            if ([filterPredicate isKindOfClass: [NSPredicate class]])
                _filterPredicate = [filterPredicate retain];
            [sortDescriptors release];
            [filterPredicate release];
            _selectionIndexes = [[NSMutableIndexSet alloc] init];

            // awakeFromNib prepares or fetches the content
            [self _setContentArray: [NSMutableArray array]];
        }
        return self;
    }

    if ((self = [super initWithCoder: coder])) {
        _flags.avoidsEmptySelection =
                [coder decodeBoolForKey: @"NSAvoidsEmptySelection"];
        _flags.clearsFilterPredicateOnInsertion =
                [coder decodeBoolForKey: @"NSClearsFilterPredicateOnInsertion"];
        _flags.filterRestrictsInsertion =
                [coder decodeBoolForKey: @"NSFilterRestrictsInsertion"];
        _flags.preservesSelection =
                [coder decodeBoolForKey: @"NSPreservesSelection"];
        _flags.selectsInsertedObjects =
                [coder decodeBoolForKey: @"NSSelectsInsertedObjects"];
        _flags.alwaysUsesMultipleValuesMarker =
                [coder decodeBoolForKey: @"NSAlwaysUsesMultipleValuesMarker"];

        id declaredKeys = [coder decodeObjectForKey: @"NSDeclaredKeys"];
        _selectionIndexes = [[NSMutableIndexSet alloc] init];

        // awakeFromNib prepares or fetches the content
        [self _setContentArray: [NSMutableArray array]];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        if (_flags.avoidsEmptySelection)
            [coder encodeBool: YES forKey: @"NSAvoidsEmptySelection"];
        if (_flags.clearsFilterPredicateOnInsertion)
            [coder encodeBool: YES forKey: @"NSClearsFilterPredicateOnInsertion"];
        if (_flags.filterRestrictsInsertion)
            [coder encodeBool: YES forKey: @"NSFilterRestrictsInsertion"];
        if (_flags.preservesSelection)
            [coder encodeBool: YES forKey: @"NSPreservesSelection"];
        if (_flags.selectsInsertedObjects)
            [coder encodeBool: YES forKey: @"NSSelectsInsertedObjects"];
        if (_flags.alwaysUsesMultipleValuesMarker)
            [coder encodeBool: YES forKey: @"NSAlwaysUsesMultipleValuesMarker"];
    } else {
        NSUnimplementedMethod();
    }
}

- (id) init {
    return [self initWithContent: nil];
}

- (id) initWithContent: (id) content {
    if ((self = [super initWithContent: nil])) {
        _flags.avoidsEmptySelection = YES;
        _flags.clearsFilterPredicateOnInsertion = YES;
        _flags.filterRestrictsInsertion = NO;
        _flags.preservesSelection = YES;
        _flags.selectsInsertedObjects = YES;
        _flags.alwaysUsesMultipleValuesMarker = NO;

        _selectionIndexes = [[NSMutableIndexSet alloc] init];
        [self setAutomaticallyPreparesContent: NO];
        [self _setContentArray: content ? content : [NSMutableArray array]];
    }
    return self;
}

- (void) dealloc {
    // Autorelease things, don't release them - [super dealloc] is doing
    // some cleaning that need these things to be still alive
    [(_NSArrayControllerCriteriaObserver *) objc_getAssociatedObject(self, &criteriaObserverKey) stop];
    objc_setAssociatedObject(self, &criteriaObserverKey, nil, OBJC_ASSOCIATION_RETAIN);
    [_selectionIndexes autorelease];
    [_sortDescriptors autorelease];
    [_filterPredicate autorelease];
    [_arrangedObjects autorelease];
    [super dealloc];
}

- (void) awakeFromNib {
    [super awakeFromNib];
    [self _selectionWillChange];
    [self _selectionDidChange];
}

#pragma mark -
#pragma mark Managing Sort Descriptors

- (void) setSortDescriptors: (NSArray *) value {
    if (value == _sortDescriptors || [value isEqualToArray: _sortDescriptors])
        return;

    [self willChangeValueForKey: @"sortDescriptors"];
    [_sortDescriptors release];
    _sortDescriptors = [value copy];
    [self didChangeValueForKey: @"sortDescriptors"];

    // QUIRK: new sort descriptors rearrange the objects, as a new filter
    // predicate does, whether or not the controller rearranges automatically.
    // Not documented. Evidence: black-box observation on macOS 10.14.4 and
    // 26.7.3 (tier 2). Test: tests/appkit-arraycontroller-kvo.m
    [self rearrangeObjects];
}

- (NSArray *) sortDescriptors {
    return [[_sortDescriptors retain] autorelease];
}

#pragma mark -
#pragma mark Arranging Objects

- (void) _setArrangedObjects: (id) value {
    [_arrangedObjects autorelease];
    _arrangedObjects = [[_NSControllerArray alloc] initWithArray: value];
}

- (NSArray *) arrangeObjects: (NSArray *) objects {
    id sortedObjects = objects;

    if ([self filterPredicate]) {
        sortedObjects = [sortedObjects
                filteredArrayUsingPredicate: [self filterPredicate]];
    }

    if ([self sortDescriptors]) {
        sortedObjects = [sortedObjects
                sortedArrayUsingDescriptors: [self sortDescriptors]];
    }

    return sortedObjects;
}

- (id) arrangedObjects {
    return [[_arrangedObjects retain] autorelease];
}

- (void) _postSelectionKeysWillChange {
    [self willChangeValueForKey: @"selectionIndexes"];
    [self willChangeValueForKey: @"selectionIndex"];
    [self _selectionWillChange];
    [self willChangeValueForKey: @"selectedObjects"];
}

- (void) _postSelectionKeysDidChange {
    [self didChangeValueForKey: @"selectionIndexes"];
    [self didChangeValueForKey: @"selectionIndex"];
    [self _selectionDidChange];
    [self didChangeValueForKey: @"selectedObjects"];
}

- (void) _rearrangeObjectsSelectingObjects: (NSArray *) addedObjects {
    NSMutableArray *selectedObjects = nil;
    if ([self preservesSelection]) {
        selectedObjects = [NSMutableArray arrayWithArray: [self selectedObjects]];
        if (addedObjects != nil) {
            [selectedObjects addObjectsFromArray: addedObjects];
        }
    }

    NSArray *arrangedObjects = [self arrangeObjects: [self _contentArray]];
    if (arrangedObjects == nil) {
        arrangedObjects = [NSArray array];
    }

    NSMutableIndexSet *newSelection = [NSMutableIndexSet indexSet];
    NSArray *objectsToSelect = [self preservesSelection] ? selectedObjects : addedObjects;
    if (objectsToSelect != nil) {
        NSUInteger i, count = [objectsToSelect count];
        for (i = 0; i < count; i++) {
            NSUInteger idx = [arrangedObjects indexOfObject: [objectsToSelect objectAtIndex: i]];
            if (idx != NSNotFound) {
                [newSelection addIndex: idx];
            }
        }
    }
    if ([newSelection count] == 0 && [arrangedObjects count] > 0 && [self avoidsEmptySelection]) {
        [newSelection addIndex: 0];
    }

    // Open all KVO brackets before mutating either _arrangedObjects or _selectionIndexes so
    // old-value reads (notably selectedObjects) use consistent pre-rearrange state.
    [self willChangeValueForKey: @"arrangedObjects"];
    [self _postSelectionKeysWillChange];

    [self _setArrangedObjects: arrangedObjects];
    [_selectionIndexes release];
    _selectionIndexes = [newSelection mutableCopy];

    [self didChangeValueForKey: @"arrangedObjects"];
    [self _postSelectionKeysDidChange];

    [self didChangeArrangementCriteria];
}

- (void) rearrangeObjects {
    [self _rearrangeObjectsSelectingObjects: nil];
}

#pragma mark -
#pragma mark Managing Content

- (void) setContent: (id) value {
    // Convert the value, if necessary, into an array so it's compatible with
    // the array controller
    if (value != nil && ![value isKindOfClass: [NSArray class]]) {
        value = [NSArray arrayWithObject: value];
    }

    [super setContent: [[value mutableCopy] autorelease]];
}

// Runs before the "content" change is posted (see NSObjectController -_contentWasSet).
- (void) _contentWasSet {
    if (_flags.clearsFilterPredicateOnInsertion) {
        [self setFilterPredicate: nil];
    }

    // Rearrange objects will preserve selection if needed
    [self rearrangeObjects];
}

- (void) _setContentArrayForMultipleSelection: (id) value {
    NSUnimplementedMethod();
}

- (void) _setContentArray: (id) value {
    [self setContent: value];
}

// An array controller's emptied content is an empty array (observed on macOS 26.1), not nil.
- (void) _clearContentForFetch {
    [self _setContentArray: [NSMutableArray array]];
}

- (id) _contentArray {
    id result = [self content];
    return result;
}

- (id) _contentSet {
    return [NSSet setWithArray: _content];
}

- (void) _setContentSet: (NSSet *) set {
    [self setContent: [set allObjects]];
}

- (BOOL) _holdsMultipleObjects {
    return YES;
}

- (void) prepareContent {
    id array = [NSMutableArray array];
    [array addObject: [[self newObject] autorelease]];
    [self _setContentArray: array];
}

#pragma mark -
#pragma mark Selection Attributes

- (void) setAvoidsEmptySelection: (BOOL) value {
    if (_flags.avoidsEmptySelection == (value != NO))
        return;
    [self willChangeValueForKey: @"avoidsEmptySelection"];
    _flags.avoidsEmptySelection = value;
    [self didChangeValueForKey: @"avoidsEmptySelection"];
}

- (BOOL) avoidsEmptySelection {
    return _flags.avoidsEmptySelection;
}

- (void) setPreservesSelection: (BOOL) value {
    if (_flags.preservesSelection == (value != NO))
        return;
    [self willChangeValueForKey: @"preservesSelection"];
    _flags.preservesSelection = value;
    [self didChangeValueForKey: @"preservesSelection"];
}

- (BOOL) preservesSelection {
    return _flags.preservesSelection;
}

- (void) setAlwaysUsesMultipleValuesMarker: (BOOL) flag {
    if (_flags.alwaysUsesMultipleValuesMarker == (flag != NO))
        return;
    [self willChangeValueForKey: @"alwaysUsesMultipleValuesMarker"];
    _flags.alwaysUsesMultipleValuesMarker = flag;
    [self didChangeValueForKey: @"alwaysUsesMultipleValuesMarker"];
}

- (BOOL) alwaysUsesMultipleValuesMarker {
    return _flags.alwaysUsesMultipleValuesMarker;
}

#pragma mark -
#pragma mark Managing Selections

- (NSUInteger) selectionIndex {
    if (_selectionIndexes == nil) {
        return NSNotFound;
    } else {
        return [_selectionIndexes firstIndex];
    }
}

- (BOOL) setSelectionIndex: (NSUInteger) index {
    // An index set cannot hold NSNotFound, which clears the selection.
    return [self setSelectionIndexes: index < [self _arrangedObjectsCount] ? [NSIndexSet indexSetWithIndex: index]
                                                                           : [NSIndexSet indexSet]];
}

- (void) setSelectsInsertedObjects: (BOOL) flag {
    if (_flags.selectsInsertedObjects == (flag != NO))
        return;
    [self willChangeValueForKey: @"selectsInsertedObjects"];
    _flags.selectsInsertedObjects = flag;
    [self didChangeValueForKey: @"selectsInsertedObjects"];
}

- (BOOL) selectsInsertedObjects {
    return _flags.selectsInsertedObjects;
}

// QUIRK: the setters of the selection (-setSelectionIndexes:, -setSelectionIndex:, -addSelectionIndexes:,
// -removeSelectionIndexes: and the -...SelectedObjects: ones) answer YES also when the selection stays as it is, or the
// index is out of range. Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/appkit-controllers-init-and-archive.m (setSelectionIndex: on the selected index answers YES)
// The number of arranged objects, asked without leaving the arranged array in the caller's autorelease pool: a pool that
// outlives a -rearrangeObjects would keep the replaced array (and the observations registered on it) alive until it drains.
- (NSUInteger) _arrangedObjectsCount {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSUInteger count = [[self arrangedObjects] count];

    [pool drain];
    return count;
}

// The indexes that have an arranged object. A selection never holds others.
- (NSIndexSet *) _indexesOfExistingObjects: (NSIndexSet *) indexes {
    NSUInteger last = [indexes lastIndex], count = [self _arrangedObjectsCount];

    if (last == NSNotFound || last < count) {
        return indexes;
    }

    NSMutableIndexSet *existing = [[indexes mutableCopy] autorelease];
    [existing removeIndexesInRange: NSMakeRange(count, last + 1 - count)];
    return existing;
}

- (BOOL) setSelectionIndexes: (NSIndexSet *) value {
    [self _changeSelectionIndexes: [self _indexesOfExistingObjects: value]];
    return YES;
}

// Sets the selection and answers whether it changed.
- (BOOL) _changeSelectionIndexes: (NSIndexSet *) value {
    if ([_selectionIndexes isEqualToIndexSet: value]) {
        // The selection isn't going to change
        return NO;
    }

    [self _postSelectionKeysWillChange];

    [_selectionIndexes release];
    _selectionIndexes = [value mutableCopy];

    [self _postSelectionKeysDidChange];
    return YES;
}

- (NSIndexSet *) selectionIndexes {
    return [[_selectionIndexes retain] autorelease];
}

- (BOOL) addSelectionIndexes: (NSIndexSet *) indices {
    indices = [self _indexesOfExistingObjects: indices];
    if ([_selectionIndexes containsIndexes: indices] == YES) {
        // they already selected so the selection won't change
        return YES;
    }

    [self _postSelectionKeysWillChange];

    if (_selectionIndexes == nil) {
        _selectionIndexes = [[NSMutableIndexSet alloc] init];
    }
    [_selectionIndexes addIndexes: indices];

    [self _postSelectionKeysDidChange];

    return YES;
}

- (BOOL) removeSelectionIndexes: (NSIndexSet *) indices {
    if ([indices count] == 0 || [_selectionIndexes containsIndexes: indices] == NO) {
        // they already deselected so the selection won't change
        return YES;
    }

    [self _postSelectionKeysWillChange];

    [_selectionIndexes removeIndexes: indices];

    [self _postSelectionKeysDidChange];
    return YES;
}

- (NSMutableIndexSet *) _indexesOfArrangedObjects: (NSArray *) objects {
    id set = [NSMutableIndexSet indexSet];
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    id arranged = [self arrangedObjects];
    int i;
    for (i = 0; i < [objects count]; i++) {
        NSUInteger idx = [arranged indexOfObject: [objects objectAtIndex: i]];
        if (idx != NSNotFound) {
            [set addIndex: idx];
        }
    }
    [pool drain];
    return set;
}

- (BOOL) setSelectedObjects: (NSArray *) objects {
    NSMutableIndexSet *set = [self _indexesOfArrangedObjects: objects];
    BOOL selectionChanged = [self setSelectionIndexes: set];
    return selectionChanged;
}

- (NSArray *) selectedObjects {
    id idxs = [self selectionIndexes];
    if (idxs) {
        // The arranged array does not stay in the caller's autorelease pool (see -_arrangedObjectsCount).
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSArray *selected = [[[self arrangedObjects] objectsAtIndexes: idxs] retain];

        [pool drain];
        return [selected autorelease];
    }
    return [NSArray array];
}

- (BOOL) addSelectedObjects: (NSArray *) objects {
    NSMutableIndexSet *set = [self _indexesOfArrangedObjects: objects];
    BOOL selectionChanged = [self addSelectionIndexes: set];
    return selectionChanged;
}

- (BOOL) removeSelectedObjects: (NSArray *) objects {
    NSMutableIndexSet *set = [self _indexesOfArrangedObjects: objects];
    BOOL selectionChanged = [self removeSelectionIndexes: set];
    return selectionChanged;
}

- (void) selectNext: (id) sender {
    id idxs = [[[self selectionIndexes] mutableCopy] autorelease];
    if (!idxs) {
        [self setSelectionIndexes: [NSIndexSet indexSetWithIndex: 0]];
        return;
    }
    [idxs shiftIndexesStartingAtIndex: 0 by: 1];

    if ([idxs lastIndex] < [[self arrangedObjects] count]) {
        [self setSelectionIndexes: idxs];
    }
}

// An array controller can add whenever it is editable, with or without content.
- (BOOL) canAdd {
    return [self isEditable];
}

- (BOOL) canSelectNext {
    NSUInteger count = [self _arrangedObjectsCount];
    if (count == 0) {
        return NO;
    }

    // With rows but no selection, selecting the next row is possible (macOS 10.14.4 and 26.7.3).
    NSIndexSet *selection = [self selectionIndexes];
    if ([selection count] == 0) {
        return YES;
    }

    return [selection lastIndex] < count - 1;
}

- (void) selectPrevious: (id) sender {
    id idxs = [[[self selectionIndexes] mutableCopy] autorelease];
    if (!idxs) {
        [self setSelectionIndexes: [NSIndexSet indexSetWithIndex: 0]];
        return;
    }
    if ([idxs firstIndex] > 0) {
        [idxs shiftIndexesStartingAtIndex: 0 by: -1];

        [self setSelectionIndexes: idxs];
    }
}

- (BOOL) canSelectPrevious {
    if ([self _arrangedObjectsCount] == 0) {
        return NO;
    }

    NSIndexSet *selection = [self selectionIndexes];
    if ([selection count] == 0) {
        return YES;
    }

    return [selection firstIndex] > 0;
}

#pragma mark -
#pragma mark Inserting

- (BOOL) canInsert {
    return [self isEditable];
}

- (void) insert: (id) sender {
    if (![self canInsert]) {
        return;
    }

    id toAdd = nil;
    if ([self automaticallyPreparesContent]) {
        toAdd = [[self newObject] autorelease];
    } else {
        toAdd = [[self _defaultNewObject] autorelease];
    }

    [self addObject: toAdd];
}

#pragma mark -
#pragma mark Adding and Removing Objects

- (void) add: (id) sender {

    if (![self canAdd]) {
        return;
    }

    [self insert: sender];
}

- (void) addObject: (id) object {
    // Don't check canAdd here as this can be used programmatically to add
    // objects
    [self insertObject: object
            atArrangedObjectIndex: [[self arrangedObjects] count]];
}

- (void) addObjects: (NSArray *) objects {
    for (id object in objects) {
        [self addObject: object];
    }
}

- (void) insertObject: object atArrangedObjectIndex: (NSUInteger) index {
    if (_flags.clearsFilterPredicateOnInsertion) {
        [self setFilterPredicate: nil];
    }

    [self willChangeValueForKey: @"content"];
    if (_content == nil) {
        _content = [[NSMutableArray alloc] init];
    }
    if ([self automaticallyRearrangesObjects]) {
        [_content addObject: object];
        [self didChangeValueForKey: @"content"];
        [self _rearrangeObjectsSelectingObjects:
                      _flags.selectsInsertedObjects ? [NSArray arrayWithObject: object] : nil];
        return;
    }

    [self willChangeValueForKey: @"arrangedObjects"];
    [_content addObject: object];
    [_arrangedObjects insertObject: object atIndex: index];
    [self didChangeValueForKey: @"content"];

    if (_flags.selectsInsertedObjects) {
        [self addSelectedObjects: [NSArray arrayWithObject: object]];
    }

    [self didChangeValueForKey: @"arrangedObjects"];
}

- (void) insertObjects: (NSArray *) objects
        atArrangedObjectIndexes: (NSIndexSet *) indices
{
    if (_flags.clearsFilterPredicateOnInsertion) {
        [self setFilterPredicate: nil];
    }

    [self willChangeValueForKey: @"content"];
    if (_content == nil) {
        _content = [[NSMutableArray alloc] init];
    }
    if ([self automaticallyRearrangesObjects]) {
        NSUInteger i = 0;
        NSUInteger index = [indices firstIndex];
        NSMutableArray *inserted = _flags.selectsInsertedObjects ? [NSMutableArray array] : nil;
        while (index != NSNotFound) {
            id object = [objects objectAtIndex: i++];
            [_content addObject: object];
            [inserted addObject: object];
            index = [indices indexGreaterThanIndex: index];
        }
        [self didChangeValueForKey: @"content"];
        [self _rearrangeObjectsSelectingObjects: inserted];
        return;
    }

    // Batch up the changes to avoid over observing
    [self willChangeValueForKey: @"arrangedObjects"];

    int i = 0;
    NSUInteger index = [indices firstIndex];
    while (index != NSNotFound) {
        id object = [objects objectAtIndex: i++];
        [_content addObject: object];
        [_arrangedObjects insertObject: object atIndex: index];
        index = [indices indexGreaterThanIndex: index];
    }

    [self didChangeValueForKey: @"content"];

    if (_flags.selectsInsertedObjects) {
        [self addSelectedObjects: objects];
    }

    [self didChangeValueForKey: @"arrangedObjects"];
}

- (void) removeObjectAtArrangedObjectIndex: (NSUInteger) index {
    [self removeObjectsAtArrangedObjectIndexes: [NSIndexSet indexSetWithIndex: index]];
}

- (void) removeObjectsAtArrangedObjectIndexes: (NSIndexSet *) indexes {
    if ([indexes count] == 0)
        return;

    BOOL oldCanSelectNext = [self canSelectNext];
    NSMutableIndexSet *nextSelection = [[_selectionIndexes mutableCopy] autorelease];
    NSMutableArray *removedObjects = [NSMutableArray arrayWithCapacity: [indexes count]];

    // Compute removed objects and nextSelection before mutating _arrangedObjects so
    // willChangeValueForKey:@"selectedObjects" never indexes past the shrunk array.
    NSUInteger index = [indexes lastIndex];
    while (index != NSNotFound) {
        [removedObjects addObject: [_arrangedObjects objectAtIndex: index]];
        if (nextSelection != nil) {
            [nextSelection removeIndex: index];
            [nextSelection shiftIndexesStartingAtIndex: index + 1 by: -1];
        }
        index = [indexes indexLessThanIndex: index];
    }

    NSUInteger remainingCount = [_arrangedObjects count] - [indexes count];
    if (_flags.avoidsEmptySelection && [nextSelection count] == 0 && remainingCount > 0) {
        nextSelection = [NSMutableIndexSet indexSetWithIndex: 0];
    }
    BOOL selectionChanged = (nextSelection != nil && ![_selectionIndexes isEqualToIndexSet: nextSelection]);

    // Batch up the changes to avoid over observing
    [self willChangeValueForKey: @"content"];
    if (![self automaticallyRearrangesObjects]) {
        [self willChangeValueForKey: @"arrangedObjects"];
    }
    if (selectionChanged) {
        [self _postSelectionKeysWillChange];
    } else {
        [self _selectionWillChange];
    }

    [_arrangedObjects removeObjectsAtIndexes: indexes];
    NSUInteger i;
    for (i = 0; i < [removedObjects count]; i++) {
        [_content removeObject: [removedObjects objectAtIndex: i]];
    }
    if (selectionChanged) {
        [_selectionIndexes release];
        _selectionIndexes = [nextSelection mutableCopy];
    }

    if (selectionChanged) {
        [self _postSelectionKeysDidChange];
    } else {
        [self _selectionDidChange];
        if (oldCanSelectNext != [self canSelectNext]) {
            [self willChangeValueForKey: @"canSelectNext"];
            [self didChangeValueForKey: @"canSelectNext"];
        }
    }

    [self didChangeValueForKey: @"content"];

    if ([self automaticallyRearrangesObjects]) {
        [self rearrangeObjects];
    } else {
        [self didChangeValueForKey: @"arrangedObjects"];
    }
}

- (void) remove: (id) sender {
    if (![self canRemove]) {
        return;
    }

    [self removeObjectsAtArrangedObjectIndexes: [self selectionIndexes]];
}

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    if (item == nil)
        return NO;

    SEL action = [item action];

    if (action != NULL) {
        if (sel_isEqual(action, @selector(insert:)))
            return [self canInsert];
        if (sel_isEqual(action, @selector(selectNext:)))
            return [self canSelectNext];
        if (sel_isEqual(action, @selector(selectPrevious:)))
            return [self canSelectPrevious];
    }

    return [super validateUserInterfaceItem: item];
}

- (void) removeObject: (id) object {
    // Don't check canremove/editable here as this can be used programmatically
    // to remove objects

    NSUInteger index = [_arrangedObjects indexOfObject: object];
    if (index != NSNotFound) {
        [self removeObjectAtArrangedObjectIndex: index];
    }
}

- (void) removeObjects: (NSArray *) objects {
    // Don't check canRemove here as this can be used programmatically to remove
    // objects

    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];

    for (id object in objects) {
        NSUInteger index = [_arrangedObjects indexOfObject: object];
        if (index != NSNotFound) {
            [indexes addIndex: index];
        }
    }
    if ([indexes count] > 0) {
        [self removeObjectsAtArrangedObjectIndexes: indexes];
    }
}

#pragma mark -
#pragma mark Filtering Content

- (void) setClearsFilterPredicateOnInsertion: (BOOL) flag {
    if (_flags.clearsFilterPredicateOnInsertion == (flag != NO))
        return;
    [self willChangeValueForKey: @"clearsFilterPredicateOnInsertion"];
    _flags.clearsFilterPredicateOnInsertion = flag;
    [self didChangeValueForKey: @"clearsFilterPredicateOnInsertion"];
}

- (BOOL) clearsFilterPredicateOnInsertion {
    return _flags.clearsFilterPredicateOnInsertion;
}

- (NSPredicate *) filterPredicate {
    return [[_filterPredicate retain] autorelease];
}

- (void) setFilterPredicate: (NSPredicate *) value {
    if (value == _filterPredicate || [value isEqual: _filterPredicate])
        return;

    value = [value copy];
    [self willChangeValueForKey: @"filterPredicate"];
    [_filterPredicate release];
    _filterPredicate = value;
    [self didChangeValueForKey: @"filterPredicate"];
    [self rearrangeObjects];
}

#pragma mark -
#pragma mark Automatic Content Rearranging

- (void) setAutomaticallyRearrangesObjects: (BOOL) flag {
    if (_flags.automaticallyRearrangesObjects == (flag != NO))
        return;
    [self willChangeValueForKey: @"automaticallyRearrangesObjects"];
    _flags.automaticallyRearrangesObjects = flag;
    [self didChangeValueForKey: @"automaticallyRearrangesObjects"];
    [self didChangeArrangementCriteria];
}

- (BOOL) automaticallyRearrangesObjects {
    return _flags.automaticallyRearrangesObjects;
}

// Documented: the keys of the sort descriptors and the filter predicate.
- (NSArray *) automaticRearrangementKeyPaths {
    NSMutableArray *keyPaths = [NSMutableArray array];
    for (NSSortDescriptor *descriptor in _sortDescriptors) {
        if ([descriptor key] != nil && ![keyPaths containsObject: [descriptor key]]) {
            [keyPaths addObject: [descriptor key]];
        }
    }
    collectPredicateKeyPaths(_filterPredicate, keyPaths);
    return keyPaths;
}

// Private, sent by Notes to its subclass; a macOS 26.7.3 run shows the same key paths as the walk above.
- (void) _addKeyPathsFromPredicate: (NSPredicate *) predicate toSet: (NSMutableSet *) set {
    NSMutableArray *keyPaths = [NSMutableArray array];
    collectPredicateKeyPaths(predicate, keyPaths);
    [set addObjectsFromArray: keyPaths];
}

// Documented: called when the arrangement criteria change. Here it brings the observation
// of the content objects in line with the flag, the content and the key paths.
- (void) didChangeArrangementCriteria {
    _NSArrayControllerCriteriaObserver *observer =
            objc_getAssociatedObject(self, &criteriaObserverKey);
    if (![self automaticallyRearrangesObjects]) {
        [observer observeObjects: nil keyPaths: nil];
        return;
    }
    if (observer == nil) {
        observer = [[_NSArrayControllerCriteriaObserver alloc] initWithController: self];
        objc_setAssociatedObject(self, &criteriaObserverKey, observer, OBJC_ASSOCIATION_RETAIN);
        [observer release];
    }
    [observer observeObjects: [self _contentArray] keyPaths: [self automaticRearrangementKeyPaths]];
}

#pragma mark -
#pragma mark Debugging

- (NSString *) description {
    return [NSString
            stringWithFormat: @"<%@ %p> content: %@ arrangedObjects: %@",
                              [self class], self, _content, _arrangedObjects];
}

@end
