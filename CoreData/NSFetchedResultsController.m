// Copyright (C) 2026 Lubos Dolezel

#import <CoreData/NSFetchedResultsController.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObjectContext.h>

// The results of a fetch, divided into sections by the value of sectionNameKeyPath. As documented, the fetch request's
// first sort descriptor orders the objects by that key path, so a section is a run of consecutive objects with the
// same value. There is no persistent section cache: the cache name is kept but unused.
//
// Change tracking runs while the delegate implements one of the change methods: when the context reports changes, the
// fetch is repeated and the delegate is told: the objects deleted, inserted, moved and updated, then the sections
// deleted and inserted. A move is an object that changed its section or lies outside a longest run of objects that
// kept their order (the fewest moves that explain the new order).

@interface NSFetchedResultsSection : NSObject <NSFetchedResultsSectionInfo> {
    NSString *_name;
    NSString *_indexTitle;
    NSMutableArray *_objects;
}
- (instancetype) initWithName: (NSString *) name indexTitle: (NSString *) indexTitle;
- (void) addObject: (id) object;
@end

@implementation NSFetchedResultsSection

- (instancetype) initWithName: (NSString *) name indexTitle: (NSString *) indexTitle {
    if (!(self = [super init]))
        return nil;
    _name = [name copy];
    _indexTitle = [indexTitle copy];
    _objects = [NSMutableArray new];
    return self;
}

- (void) dealloc {
    [_name release];
    [_indexTitle release];
    [_objects release];
    [super dealloc];
}

- (void) addObject: (id) object {
    [_objects addObject: object];
}

- (NSString *) name {
    return _name;
}

- (NSString *) indexTitle {
    return _indexTitle;
}

- (NSUInteger) numberOfObjects {
    return [_objects count];
}

- (NSArray *) objects {
    return [[_objects copy] autorelease];
}

@end

static NSIndexPath *indexPath(NSUInteger section, NSUInteger row) {
    NSUInteger indexes[2] = { section, row };
    return [NSIndexPath indexPathWithIndexes: indexes length: 2];
}

// Maps the objects of the sections to their index paths by identity.
static NSMapTable *pathsOfSections(NSArray *sections) {
    NSMapTable *paths = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality
                                              valueOptions: NSPointerFunctionsStrongMemory];
    NSUInteger s = 0;
    for (NSFetchedResultsSection *section in sections) {
        NSUInteger row = 0;
        for (id object in [section objects])
            [paths setObject: indexPath(s, row++) forKey: object];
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

@implementation NSFetchedResultsController

@synthesize fetchRequest = _fetchRequest;
@synthesize managedObjectContext = _managedObjectContext;
@synthesize sectionNameKeyPath = _sectionNameKeyPath;
@synthesize cacheName = _cacheName;
@synthesize fetchedObjects = _fetchedObjects;
@synthesize sections = _sections;

- (instancetype) initWithFetchRequest: (NSFetchRequest *) fetchRequest
                 managedObjectContext: (NSManagedObjectContext *) context
                   sectionNameKeyPath: (NSString *) sectionNameKeyPath
                            cacheName: (NSString *) name
{
    if (!(self = [super init]))
        return nil;
    if ([[fetchRequest sortDescriptors] count] == 0) {
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"The fetch request of a fetched results controller needs a sort descriptor."];
    }
    _fetchRequest = [fetchRequest retain];
    _managedObjectContext = [context retain];
    _sectionNameKeyPath = [sectionNameKeyPath copy];
    _cacheName = [name copy];
    return self;
}

- (void) dealloc {
    [self stopObserving];
    [_fetchRequest release];
    [_managedObjectContext release];
    [_sectionNameKeyPath release];
    [_cacheName release];
    [_fetchedObjects release];
    [_sections release];
    [super dealloc];
}

+ (void) deleteCacheWithName: (NSString *) name {
}

- (id<NSFetchedResultsControllerDelegate>) delegate {
    return _delegate;
}

- (BOOL) delegateTracksChanges {
    return [_delegate respondsToSelector: @selector(controllerWillChangeContent:)]
        || [_delegate respondsToSelector: @selector(controllerDidChangeContent:)]
        || [_delegate respondsToSelector: @selector(controller:didChangeObject:atIndexPath:forChangeType:newIndexPath:)]
        || [_delegate respondsToSelector: @selector(controller:didChangeSection:atIndex:forChangeType:)];
}

- (void) stopObserving {
    if (_observing) {
        [[NSNotificationCenter defaultCenter] removeObserver: self
            name: NSManagedObjectContextObjectsDidChangeNotification object: _managedObjectContext];
        _observing = NO;
    }
}

- (void) updateObserving {
    BOOL want = _fetchedObjects != nil && [self delegateTracksChanges];
    if (want && !_observing) {
        [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(contextDidChange:)
            name: NSManagedObjectContextObjectsDidChangeNotification object: _managedObjectContext];
        _observing = YES;
    } else if (!want)
        [self stopObserving];
}

- (void) setDelegate: (id<NSFetchedResultsControllerDelegate>) delegate {
    _delegate = delegate;
    [self updateObserving];
}

- (NSString *) sectionIndexTitleForSectionName: (NSString *) sectionName {
    if ([sectionName length] == 0)
        return @"";
    return [[sectionName substringToIndex: [sectionName rangeOfComposedCharacterSequenceAtIndex: 0].length] uppercaseString];
}

- (NSString *) indexTitleForSectionName: (NSString *) name {
    if ([_delegate respondsToSelector: @selector(controller:sectionIndexTitleForSectionName:)])
        return [_delegate controller: self sectionIndexTitleForSectionName: name];
    return [self sectionIndexTitleForSectionName: name];
}

- (NSArray *) sectionsForObjects: (NSArray *) objects {
    NSMutableArray *sections = [NSMutableArray array];
    NSFetchedResultsSection *current = nil;
    for (id object in objects) {
        NSString *name = @"";
        if (_sectionNameKeyPath) {
            id value = [object valueForKeyPath: _sectionNameKeyPath];
            name = value ? [value description] : @"";
        }
        if (current == nil || ![[current name] isEqualToString: name]) {
            current = [[[NSFetchedResultsSection alloc] initWithName: name indexTitle: [self indexTitleForSectionName: name]] autorelease];
            [sections addObject: current];
        }
        [current addObject: object];
    }
    // Without a section key path there is one section, even when it is empty.
    if (!_sectionNameKeyPath && [sections count] == 0)
        [sections addObject: [[[NSFetchedResultsSection alloc] initWithName: @"" indexTitle: @""] autorelease]];
    return sections;
}

- (BOOL) performFetch: (NSError **) error {
    NSArray *objects = [_managedObjectContext executeFetchRequest: _fetchRequest error: error];
    if (objects == nil)
        return NO;
    [_fetchedObjects release];
    _fetchedObjects = [objects copy];
    [_sections release];
    _sections = [[self sectionsForObjects: _fetchedObjects] copy];
    [self updateObserving];
    return YES;
}

- (id) objectAtIndexPath: (NSIndexPath *) path {
    NSUInteger section = [path indexAtPosition: 0], row = [path indexAtPosition: 1];
    if (section >= [_sections count] || row >= [[_sections objectAtIndex: section] numberOfObjects])
        [NSException raise: NSRangeException format: @"no object at index %lu in section at index %lu",
            (unsigned long) row, (unsigned long) section];
    return [[[_sections objectAtIndex: section] objects] objectAtIndex: row];
}

- (NSIndexPath *) indexPathForObject: (id) object {
    NSUInteger sectionIndex = 0;
    for (NSFetchedResultsSection *section in _sections) {
        NSUInteger row = [[section objects] indexOfObject: object];
        if (row != NSNotFound)
            return indexPath(sectionIndex, row);
        sectionIndex++;
    }
    return nil;
}

- (NSArray *) sectionIndexTitles {
    NSMutableArray *titles = [NSMutableArray array];
    for (NSFetchedResultsSection *section in _sections) {
        NSString *title = [section indexTitle];
        if ([title length] && ![titles containsObject: title])
            [titles addObject: title];
    }
    return titles;
}

- (NSInteger) sectionForSectionIndexTitle: (NSString *) title atIndex: (NSInteger) sectionIndex {
    NSInteger index = 0;
    for (NSFetchedResultsSection *section in _sections) {
        if ([[section indexTitle] isEqualToString: title])
            return index;
        index++;
    }
    return NSNotFound;
}

- (void) reportObjectChangesFromSections: (NSArray *) oldSections objects: (NSArray *) oldObjects updated: (NSSet *) updated {
    id<NSFetchedResultsControllerDelegate> delegate = _delegate;
    NSMapTable *oldPaths = pathsOfSections(oldSections), *newPaths = pathsOfSections(_sections);
    NSMapTable *oldIndex = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality
                                                 valueOptions: NSPointerFunctionsStrongMemory];
    NSUInteger position = 0;
    for (id object in oldObjects) {
        [oldIndex setObject: [NSNumber numberWithUnsignedInteger: position++] forKey: object];
        if ([newPaths objectForKey: object] == nil)
            [delegate controller: self didChangeObject: object atIndexPath: [oldPaths objectForKey: object]
                forChangeType: NSFetchedResultsChangeDelete newIndexPath: nil];
    }

    // the kept objects in their new order, as their old positions
    NSMutableArray *kept = [NSMutableArray array], *keptOldPositions = [NSMutableArray array];
    for (id object in _fetchedObjects) {
        NSNumber *old = [oldIndex objectForKey: object];
        if (old != nil) {
            [kept addObject: object];
            [keptOldPositions addObject: old];
        }
    }
    NSHashTable *staying = [NSHashTable hashTableWithOptions: NSPointerFunctionsObjectPointerPersonality];
    NSIndexSet *stays = longestIncreasingSubsequence(keptOldPositions);
    for (NSUInteger at = [stays firstIndex]; at != NSNotFound; at = [stays indexGreaterThanIndex: at])
        [staying addObject: [kept objectAtIndex: at]];

    for (id object in _fetchedObjects) {
        NSIndexPath *from = [oldPaths objectForKey: object], *to = [newPaths objectForKey: object];
        if (from == nil) {
            [delegate controller: self didChangeObject: object atIndexPath: nil
                forChangeType: NSFetchedResultsChangeInsert newIndexPath: to];
            continue;
        }
        BOOL sectionChanged = _sectionNameKeyPath != nil &&
                ![[[oldSections objectAtIndex: [from indexAtPosition: 0]] name]
                        isEqualToString: [[_sections objectAtIndex: [to indexAtPosition: 0]] name]];
        if (sectionChanged || ![staying containsObject: object])
            [delegate controller: self didChangeObject: object atIndexPath: from
                forChangeType: NSFetchedResultsChangeMove newIndexPath: to];
        else if ([updated containsObject: object])
            [delegate controller: self didChangeObject: object atIndexPath: from
                forChangeType: NSFetchedResultsChangeUpdate newIndexPath: nil];
    }
}

- (void) reportSectionChangesFromSections: (NSArray *) oldSections {
    NSArray *oldNames = [oldSections valueForKey: @"name"], *newNames = [_sections valueForKey: @"name"];
    for (NSUInteger index = 0; index < [oldNames count]; index++)
        if (![newNames containsObject: [oldNames objectAtIndex: index]])
            [_delegate controller: self didChangeSection: [oldSections objectAtIndex: index] atIndex: index
                forChangeType: NSFetchedResultsChangeDelete];
    for (NSUInteger index = 0; index < [newNames count]; index++)
        if (![oldNames containsObject: [newNames objectAtIndex: index]])
            [_delegate controller: self didChangeSection: [_sections objectAtIndex: index] atIndex: index
                forChangeType: NSFetchedResultsChangeInsert];
}

- (void) contextDidChange: (NSNotification *) note {
    NSArray *oldObjects = [[_fetchedObjects retain] autorelease];
    NSArray *oldSections = [[_sections retain] autorelease];
    if (![self performFetch: NULL])
        return;

    id<NSFetchedResultsControllerDelegate> delegate = _delegate;
    NSSet *updated = [[note userInfo] objectForKey: NSUpdatedObjectsKey];
    // by identity: after -reset the fetched objects are new instances that are -isEqual: to the old ones
    BOOL changed = [oldObjects count] != [_fetchedObjects count];
    for (NSUInteger index = 0; !changed && index < [_fetchedObjects count]; index++)
        changed = [oldObjects objectAtIndex: index] != [_fetchedObjects objectAtIndex: index];
    if (!changed) {
        for (id object in updated) {
            if ([_fetchedObjects indexOfObjectIdenticalTo: object] != NSNotFound) {
                changed = YES;
                break;
            }
        }
    }
    if (!changed)
        return;

    if ([delegate respondsToSelector: @selector(controllerWillChangeContent:)])
        [delegate controllerWillChangeContent: self];

    if ([delegate respondsToSelector: @selector(controller:didChangeObject:atIndexPath:forChangeType:newIndexPath:)])
        [self reportObjectChangesFromSections: oldSections objects: oldObjects updated: updated];
    if (_sectionNameKeyPath != nil && [delegate respondsToSelector: @selector(controller:didChangeSection:atIndex:forChangeType:)])
        [self reportSectionChangesFromSections: oldSections];

    if ([delegate respondsToSelector: @selector(controllerDidChangeContent:)])
        [delegate controllerDidChangeContent: self];
}

@end
