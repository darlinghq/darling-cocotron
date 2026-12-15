// SPDX-License-Identifier: MIT
#import <CoreData/NSFetchedResultsController.h>
#import <CoreData/NSManagedObjectContext.h>
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import <Foundation/Foundation.h>

@interface _NSFetchedResultsSection : NSObject <NSFetchedResultsSectionInfo> {
    NSString *_name;
    NSString *_indexTitle;
    NSMutableArray *_objects;
}
- (instancetype) initWithName: (NSString *) name indexTitle: (NSString *) indexTitle;
- (NSMutableArray *) _mutableObjects;
@end

@implementation _NSFetchedResultsSection
@synthesize name = _name;
@synthesize indexTitle = _indexTitle;
- (instancetype) initWithName: (NSString *) name indexTitle: (NSString *) indexTitle {
    _name = [name copy];
    _indexTitle = [indexTitle copy];
    _objects = [[NSMutableArray alloc] init];
    return self;
}
- (NSMutableArray *) _mutableObjects { return _objects; }
- (NSUInteger) numberOfObjects { return [_objects count]; }
- (NSArray *) objects { return _objects; }
- (void) dealloc {
    [_name release]; [_indexTitle release]; [_objects release];
    [super dealloc];
}
@end

@implementation NSFetchedResultsController

@synthesize fetchRequest = _fetchRequest;
@synthesize managedObjectContext = _context;
@synthesize sectionNameKeyPath = _sectionNameKeyPath;
@synthesize cacheName = _cacheName;
@synthesize delegate = _delegate;
@synthesize fetchedObjects = _fetchedObjects;

+ (void) deleteCacheWithName: (NSString *) name {
    // no cache is kept
}

- (instancetype) initWithFetchRequest: (NSFetchRequest *) fetchRequest
                 managedObjectContext: (NSManagedObjectContext *) context
                   sectionNameKeyPath: (NSString *) sectionNameKeyPath
                            cacheName: (NSString *) name {
    if ((self = [super init]) == nil)
        return nil;
    if ([[fetchRequest sortDescriptors] count] == 0) {
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"The fetch request of a fetched results controller needs a sort descriptor."];
    }
    _fetchRequest = [fetchRequest retain];
    _context = [context retain];
    _sectionNameKeyPath = [sectionNameKeyPath copy];
    _cacheName = [name copy];
    return self;
}

- (BOOL) _loadWithError: (NSError **) error {
    NSArray *objects = [_context executeFetchRequest: _fetchRequest error: error];
    if (objects == nil)
        return NO;
    [_fetchedObjects release];
    _fetchedObjects = [objects retain];

    NSMutableArray *sections = [NSMutableArray array];
    _NSFetchedResultsSection *current = nil;
    for (id object in objects) {
        NSString *name = @"";
        if (_sectionNameKeyPath != nil) {
            id value = [object valueForKeyPath: _sectionNameKeyPath];
            name = value ? [value description] : @"";
        }
        if (current == nil || ![[current name] isEqualToString: name]) {
            current = [[[_NSFetchedResultsSection alloc] initWithName: name
                                                        indexTitle: [self sectionIndexTitleForSectionName: name]] autorelease];
            [sections addObject: current];
        }
        [[current _mutableObjects] addObject: object];
    }
    // without a section key path the objects are one section, even when there are none to show
    if (_sectionNameKeyPath == nil && [sections count] == 0)
        [sections addObject: [[[_NSFetchedResultsSection alloc] initWithName: @"" indexTitle: nil] autorelease]];
    [_sections release];
    _sections = [sections retain];
    return YES;
}

- (BOOL) performFetch: (NSError **) error {
    if (![self _loadWithError: error])
        return NO;
    if (!_observing) {
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_contextDidChange:)
                                                     name: NSManagedObjectContextObjectsDidChangeNotification
                                                   object: _context];
        _observing = YES;
    }
    return YES;
}

- (NSEntityDescription *) _requestEntity {
    // -entity raises for a request made with a name until a context has used it, so the name is looked up first
    if ([_fetchRequest entityName] != nil)
        return [[[[_context persistentStoreCoordinator] managedObjectModel] entitiesByName]
                objectForKey: [_fetchRequest entityName]];
    return [_fetchRequest entity];
}

static BOOL entityIsKindOf(NSEntityDescription *entity, NSEntityDescription *base) {
    for (; entity != nil; entity = [entity superentity])
        if (entity == base || [[entity name] isEqualToString: [base name]])
            return YES;
    return NO;
}

static NSIndexPath *pathOf(NSUInteger section, NSUInteger row) {
    NSUInteger path[2] = { section, row };
    return [NSIndexPath indexPathWithIndexes: path length: 2];
}

// Maps the objects of the sections to their index paths by identity.
static NSMapTable *pathsOfSections(NSArray *sections) {
    NSMapTable *paths = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality
                                              valueOptions: NSPointerFunctionsStrongMemory];
    NSUInteger s = 0;
    for (_NSFetchedResultsSection *section in sections) {
        NSUInteger row = 0;
        for (id object in [section objects])
            [paths setObject: pathOf(s, row++) forKey: object];
        s++;
    }
    return paths;
}

// The positions (indexes into values) of a longest strictly increasing subsequence of values, by patience sorting.
static NSIndexSet *longestIncreasingSubsequence(NSArray *values) {
    NSUInteger n = [values count];
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    if (n == 0)
        return result;
    NSUInteger *tails = calloc(n, sizeof(NSUInteger));   // tails[k]: position of the smallest tail of a run of length k+1
    NSInteger *previous = calloc(n, sizeof(NSInteger));
    NSUInteger length = 0;
    for (NSUInteger i = 0; i < n; i++) {
        NSUInteger value = [[values objectAtIndex: i] unsignedIntegerValue];
        NSUInteger low = 0, high = length;
        while (low < high) {
            NSUInteger mid = (low + high) / 2;
            if ([[values objectAtIndex: tails[mid]] unsignedIntegerValue] < value)
                low = mid + 1;
            else
                high = mid;
        }
        previous[i] = low > 0 ? (NSInteger) tails[low - 1] : -1;
        tails[low] = i;
        if (low == length)
            length++;
    }
    for (NSInteger at = (NSInteger) tails[length - 1]; at >= 0; at = previous[at])
        [result addIndex: (NSUInteger) at];
    free(tails);
    free(previous);
    return result;
}

// Reacts only to changes to the request's entity or its subentities (a reset, which invalidates everything, always
// counts) and tells the delegate what changed between the previous and the new result: willChange, then the objects
// (delete, insert, move, update), then the sections, then didChange; nothing at all when nothing changed. A reset is
// reported as a full reload: every old object and section deleted, every new one inserted. INFERRED: a move is
// reported for the objects outside a longest increasing subsequence of the kept objects' old positions (the minimal
// set), and for an object whose section changed; the order of the callbacks is the documented one.
- (void) _contextDidChange: (NSNotification *) note {
    NSEntityDescription *requested = [self _requestEntity];
    NSMutableSet *updated = [NSMutableSet set];
    BOOL relevant = NO;
    BOOL reset = [[note userInfo] objectForKey: NSInvalidatedAllObjectsKey] != nil;
    for (NSString *key in [NSArray arrayWithObjects: NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey,
                                                      NSRefreshedObjectsKey, NSInvalidatedObjectsKey, nil])
        for (id object in [[note userInfo] objectForKey: key]) {
            if (requested != nil && !entityIsKindOf([object entity], requested))
                continue;
            relevant = YES;
            if (key == NSUpdatedObjectsKey || key == NSRefreshedObjectsKey)
                [updated addObject: object];
        }
    if (!relevant && !reset)
        return;

    NSArray *oldObjects = [[_fetchedObjects retain] autorelease];
    NSArray *oldSections = [[_sections retain] autorelease];
    if (![self _loadWithError: NULL])
        return;

    NSMutableArray *events = [NSMutableArray array];         // @[type, object, oldPath|NSNull, newPath|NSNull]
    NSMutableArray *sectionEvents = [NSMutableArray array];  // @[type, section, index]
    void (^event)(NSFetchedResultsChangeType, id, NSIndexPath *, NSIndexPath *) = ^(NSFetchedResultsChangeType type, id object, NSIndexPath *from, NSIndexPath *to) {
        [events addObject: [NSArray arrayWithObjects: [NSNumber numberWithUnsignedInteger: type], object,
                                from ?: (id) [NSNull null], to ?: (id) [NSNull null], nil]];
    };
    NSMapTable *oldPaths = pathsOfSections(oldSections), *newPaths = pathsOfSections(_sections);

    if (reset) {
        for (id object in oldObjects)
            event(NSFetchedResultsChangeDelete, object, [oldPaths objectForKey: object], nil);
        for (id object in _fetchedObjects)
            event(NSFetchedResultsChangeInsert, object, nil, [newPaths objectForKey: object]);
        if (_sectionNameKeyPath != nil) {
            for (NSUInteger i = 0; i < [oldSections count]; i++)
                [sectionEvents addObject: [NSArray arrayWithObjects: [NSNumber numberWithUnsignedInteger: NSFetchedResultsChangeDelete],
                                           [oldSections objectAtIndex: i], [NSNumber numberWithUnsignedInteger: i], nil]];
            for (NSUInteger i = 0; i < [_sections count]; i++)
                [sectionEvents addObject: [NSArray arrayWithObjects: [NSNumber numberWithUnsignedInteger: NSFetchedResultsChangeInsert],
                                           [_sections objectAtIndex: i], [NSNumber numberWithUnsignedInteger: i], nil]];
        }
    } else {
        NSMapTable *oldIndex = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality
                                                     valueOptions: NSPointerFunctionsStrongMemory];
        NSUInteger i = 0;
        for (id object in oldObjects)
            [oldIndex setObject: [NSNumber numberWithUnsignedInteger: i++] forKey: object];
        NSMapTable *newIndex = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality
                                                     valueOptions: NSPointerFunctionsStrongMemory];
        i = 0;
        for (id object in _fetchedObjects)
            [newIndex setObject: [NSNumber numberWithUnsignedInteger: i++] forKey: object];

        for (id object in oldObjects)
            if ([newIndex objectForKey: object] == nil)
                event(NSFetchedResultsChangeDelete, object, [oldPaths objectForKey: object], nil);

        // the kept objects in their new order, as their old positions: what is not in a longest increasing run moved
        NSMutableArray *kept = [NSMutableArray array], *keptOldPositions = [NSMutableArray array];
        for (id object in _fetchedObjects) {
            NSNumber *old = [oldIndex objectForKey: object];
            if (old != nil) {
                [kept addObject: object];
                [keptOldPositions addObject: old];
            }
        }
        NSIndexSet *stays = longestIncreasingSubsequence(keptOldPositions);
        NSMapTable *staying = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality
                                                    valueOptions: NSPointerFunctionsStrongMemory];
        [stays enumerateIndexesUsingBlock: ^(NSUInteger at, BOOL *stop) { [staying setObject: @YES forKey: [kept objectAtIndex: at]]; }];

        for (id object in _fetchedObjects) {
            NSIndexPath *from = [oldPaths objectForKey: object], *to = [newPaths objectForKey: object];
            if (from == nil) {
                event(NSFetchedResultsChangeInsert, object, nil, to);
                continue;
            }
            BOOL sectionChanged = _sectionNameKeyPath != nil &&
                    ![[[oldSections objectAtIndex: [from indexAtPosition: 0]] name]
                            isEqualToString: [[_sections objectAtIndex: [to indexAtPosition: 0]] name]];
            if (sectionChanged || [staying objectForKey: object] == nil)
                event(NSFetchedResultsChangeMove, object, from, to);
            else if ([updated containsObject: object])
                event(NSFetchedResultsChangeUpdate, object, from, nil);
        }

        if (_sectionNameKeyPath != nil) {
            NSArray *oldNames = [oldSections valueForKey: @"name"], *newNames = [_sections valueForKey: @"name"];
            for (NSUInteger k = 0; k < [oldNames count]; k++)
                if (![newNames containsObject: [oldNames objectAtIndex: k]])
                    [sectionEvents addObject: [NSArray arrayWithObjects: [NSNumber numberWithUnsignedInteger: NSFetchedResultsChangeDelete],
                                               [oldSections objectAtIndex: k], [NSNumber numberWithUnsignedInteger: k], nil]];
            for (NSUInteger k = 0; k < [newNames count]; k++)
                if (![oldNames containsObject: [newNames objectAtIndex: k]])
                    [sectionEvents addObject: [NSArray arrayWithObjects: [NSNumber numberWithUnsignedInteger: NSFetchedResultsChangeInsert],
                                               [_sections objectAtIndex: k], [NSNumber numberWithUnsignedInteger: k], nil]];
        }
    }
    if ([events count] == 0 && [sectionEvents count] == 0)
        return;

    id<NSFetchedResultsControllerDelegate> delegate = _delegate;
    if ([delegate respondsToSelector: @selector(controllerWillChangeContent:)])
        [delegate controllerWillChangeContent: self];
    if ([delegate respondsToSelector: @selector(controller:didChangeObject:atIndexPath:forChangeType:newIndexPath:)])
        for (NSArray *e in events) {
            id from = [e objectAtIndex: 2], to = [e objectAtIndex: 3];
            [delegate controller: self didChangeObject: [e objectAtIndex: 1]
                     atIndexPath: from == [NSNull null] ? nil : from
                   forChangeType: [[e objectAtIndex: 0] unsignedIntegerValue]
                    newIndexPath: to == [NSNull null] ? nil : to];
        }
    if ([delegate respondsToSelector: @selector(controller:didChangeSection:atIndex:forChangeType:)])
        for (NSArray *e in sectionEvents)
            [delegate controller: self didChangeSection: [e objectAtIndex: 1] atIndex: [[e objectAtIndex: 2] unsignedIntegerValue]
                   forChangeType: [[e objectAtIndex: 0] unsignedIntegerValue]];
    if ([delegate respondsToSelector: @selector(controllerDidChangeContent:)])
        [delegate controllerDidChangeContent: self];
}

- (NSArray *) sections { return _sections; }

- (NSString *) sectionIndexTitleForSectionName: (NSString *) sectionName {
    if ([_delegate respondsToSelector: @selector(controller:sectionIndexTitleForSectionName:)])
        return [_delegate controller: self sectionIndexTitleForSectionName: sectionName];
    return [sectionName length] ? [[sectionName substringToIndex: 1] uppercaseString] : nil;
}

- (NSArray *) sectionIndexTitles {
    NSMutableArray *titles = [NSMutableArray array];
    for (_NSFetchedResultsSection *section in _sections)
        if ([section indexTitle] != nil)
            [titles addObject: [section indexTitle]];
    return titles;
}

- (NSInteger) sectionForSectionIndexTitle: (NSString *) title atIndex: (NSInteger) sectionIndex {
    NSUInteger i = 0;
    for (_NSFetchedResultsSection *section in _sections) {
        if ([[section indexTitle] isEqualToString: title])
            return i;
        i++;
    }
    return sectionIndex;
}

- objectAtIndexPath: (NSIndexPath *) indexPath {
    if ([indexPath length] != 2)
        [NSException raise: NSRangeException format: @"An index path of a fetched object has a section and a row."];
    return [[[_sections objectAtIndex: [indexPath indexAtPosition: 0]] objects] objectAtIndex: [indexPath indexAtPosition: 1]];
}

- (NSIndexPath *) indexPathForObject: (id) object {
    NSUInteger s = 0;
    for (_NSFetchedResultsSection *section in _sections) {
        NSUInteger row = [[section objects] indexOfObjectIdenticalTo: object];
        if (row != NSNotFound) {
            NSUInteger path[2] = { s, row };
            return [NSIndexPath indexPathWithIndexes: path length: 2];
        }
        s++;
    }
    return nil;
}

- (void) dealloc {
    if (_observing)
        [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_fetchRequest release]; [_context release]; [_sectionNameKeyPath release]; [_cacheName release];
    [_fetchedObjects release]; [_sections release];
    [super dealloc];
}

@end
