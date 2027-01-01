// Copyright (C) 2026 Lubos Dolezel

#import <CoreData/NSFetchedResultsController.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObjectContext.h>

// The results of a fetch, divided into sections by the value of sectionNameKeyPath. As documented, the fetch request's
// first sort descriptor orders the objects by that key path, so a section is a run of consecutive objects with the
// same value. There is no persistent section cache: the cache name is kept but unused.
//
// Change tracking runs while the delegate implements one of the change methods: when the context reports changes, the
// fetch is repeated and the delegate is told: the sections inserted and deleted, then the objects deleted, inserted,
// moved and updated; a section that goes with a deleted object follows the objects (macOS 26.7.3). Old index paths
// and deleted sections are numbered as before, new ones and inserted sections as after. A move is an object that
// changed its section, or one that lies outside a longest run of objects that kept their order (the fewest moves that
// explain the new order; unchanged objects stay rather than updated ones). With sections, an updated object whose
// sort or section value changed is a move even in place (macOS 26.7.3; without sections it is an update).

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

// The positions of the heaviest strictly increasing run of values, which are distinct and below limit. The tree is a
// Fenwick tree over the values that holds, as position + 1, where the heaviest run so far ends.
static NSIndexSet *heaviestIncreasingRun(const NSUInteger *values, const NSUInteger *weights, NSUInteger n,
                                         NSUInteger limit) {
    NSUInteger *total = calloc(n, sizeof(NSUInteger)), *previous = calloc(n, sizeof(NSUInteger));
    NSUInteger *tree = calloc(limit + 1, sizeof(NSUInteger));
    NSUInteger last = 0;
    for (NSUInteger i = 0; i < n; i++) {
        NSUInteger best = 0;
        for (NSUInteger k = values[i]; k > 0; k &= k - 1)
            if (tree[k] != 0 && (best == 0 || total[tree[k] - 1] > total[best - 1]))
                best = tree[k];
        previous[i] = best;
        total[i] = weights[i] + (best != 0 ? total[best - 1] : 0);
        for (NSUInteger k = values[i] + 1; k <= limit; k += k & -k)
            if (tree[k] == 0 || total[i] > total[tree[k] - 1])
                tree[k] = i + 1;
        if (last == 0 || total[i] > total[last - 1])
            last = i + 1;
    }
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    for (NSUInteger at = last; at != 0; at = previous[at - 1])
        [result addIndex: at - 1];
    free(total);
    free(previous);
    free(tree);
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
    [_sortValues release];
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

- (NSMapTable *) sortValuesOfObjects: (NSArray *) objects {
    if (_sectionNameKeyPath == nil)
        return nil;
    NSMapTable *values = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality
                                               valueOptions: NSPointerFunctionsStrongMemory];
    NSMutableArray *keys = [NSMutableArray arrayWithObject: _sectionNameKeyPath];
    for (NSSortDescriptor *descriptor in [_fetchRequest sortDescriptors])
        if ([descriptor key] != nil)
            [keys addObject: [descriptor key]];
    for (id object in objects) {
        NSMutableArray *each = [NSMutableArray array];
        for (NSString *key in keys)
            [each addObject: [object valueForKeyPath: key] ?: [NSNull null]];
        [values setObject: each forKey: object];
    }
    return values;
}

- (BOOL) performFetch: (NSError **) error {
    NSArray *objects = [_managedObjectContext executeFetchRequest: _fetchRequest error: error];
    if (objects == nil)
        return NO;
    [_fetchedObjects release];
    _fetchedObjects = [objects copy];
    [_sections release];
    _sections = [[self sectionsForObjects: _fetchedObjects] copy];
    [_sortValues release];
    _sortValues = [[self sortValuesOfObjects: _fetchedObjects] retain];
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

- (void) reportObjectChangesFromSections: (NSArray *) oldSections objects: (NSArray *) oldObjects
        sortValues: (NSMapTable *) oldValues updated: (NSSet *) updated {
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

    // The kept objects in their new order, with their old positions. One that was not updated weighs more than all
    // updated ones together, so that it is the updated ones that move past it.
    NSMutableArray *kept = [NSMutableArray array];
    for (id object in _fetchedObjects)
        if ([oldIndex objectForKey: object] != nil)
            [kept addObject: object];
    NSUInteger *positions = calloc([kept count], sizeof(NSUInteger)), *weights = calloc([kept count], sizeof(NSUInteger));
    NSUInteger heavy = 1;
    for (id object in kept)
        heavy += [updated containsObject: object] ? 1 : 0;
    for (NSUInteger i = 0; i < [kept count]; i++) {
        id object = [kept objectAtIndex: i];
        positions[i] = [[oldIndex objectForKey: object] unsignedIntegerValue];
        weights[i] = [updated containsObject: object] ? 1 : heavy;
    }
    NSHashTable *staying = [NSHashTable hashTableWithOptions: NSPointerFunctionsObjectPointerPersonality];
    NSIndexSet *stays = heaviestIncreasingRun(positions, weights, [kept count], [oldObjects count]);
    for (NSUInteger at = [stays firstIndex]; at != NSNotFound; at = [stays indexGreaterThanIndex: at])
        [staying addObject: [kept objectAtIndex: at]];
    free(positions);
    free(weights);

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
        BOOL resorted = _sortValues != nil && [updated containsObject: object] &&
                ![[_sortValues objectForKey: object] isEqual: [oldValues objectForKey: object]];
        if (sectionChanged || resorted || ![staying containsObject: object])
            [delegate controller: self didChangeObject: object atIndexPath: from
                forChangeType: NSFetchedResultsChangeMove newIndexPath: to];
        else if ([updated containsObject: object])
            [delegate controller: self didChangeObject: object atIndexPath: from
                forChangeType: NSFetchedResultsChangeUpdate newIndexPath: to];
    }
}

// Reports the sections inserted and deleted. A deleted section one of whose objects was deleted is left for after the
// objects (withDeletedObjects YES).
- (void) reportSectionChangesFromSections: (NSArray *) oldSections withDeletedObjects: (BOOL) withDeleted {
    NSArray *oldNames = [oldSections valueForKey: @"name"], *newNames = [_sections valueForKey: @"name"];
    if (!withDeleted)
        for (NSUInteger index = 0; index < [newNames count]; index++)
            if (![oldNames containsObject: [newNames objectAtIndex: index]])
                [_delegate controller: self didChangeSection: [_sections objectAtIndex: index] atIndex: index
                    forChangeType: NSFetchedResultsChangeInsert];
    for (NSUInteger index = 0; index < [oldNames count]; index++) {
        if ([newNames containsObject: [oldNames objectAtIndex: index]])
            continue;
        BOOL lostByDeletion = NO;
        for (id object in [[oldSections objectAtIndex: index] objects])
            lostByDeletion = lostByDeletion || [_fetchedObjects indexOfObjectIdenticalTo: object] == NSNotFound;
        if (lostByDeletion == withDeleted)
            [_delegate controller: self didChangeSection: [oldSections objectAtIndex: index] atIndex: index
                forChangeType: NSFetchedResultsChangeDelete];
    }
}

- (void) contextDidChange: (NSNotification *) note {
    NSArray *oldObjects = [[_fetchedObjects retain] autorelease];
    NSArray *oldSections = [[_sections retain] autorelease];
    NSMapTable *oldValues = [[_sortValues retain] autorelease];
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

    BOOL sectioned = _sectionNameKeyPath != nil &&
            [delegate respondsToSelector: @selector(controller:didChangeSection:atIndex:forChangeType:)];
    if (sectioned)
        [self reportSectionChangesFromSections: oldSections withDeletedObjects: NO];
    if ([delegate respondsToSelector: @selector(controller:didChangeObject:atIndexPath:forChangeType:newIndexPath:)])
        [self reportObjectChangesFromSections: oldSections objects: oldObjects sortValues: oldValues updated: updated];
    if (sectioned)
        [self reportSectionChangesFromSections: oldSections withDeletedObjects: YES];

    if ([delegate respondsToSelector: @selector(controllerDidChangeContent:)])
        [delegate controllerDidChangeContent: self];
}

@end
