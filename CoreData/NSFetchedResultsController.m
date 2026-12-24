// Copyright (C) 2026 Lubos Dolezel

#import <CoreData/NSFetchedResultsController.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObjectContext.h>

// The results of a fetch, divided into sections by the value of sectionNameKeyPath. As documented, the fetch request's
// first sort descriptor orders the objects by that key path, so a section is a run of consecutive objects with the
// same value. There is no persistent section cache: the cache name is kept but unused.
//
// Change tracking runs while the delegate implements one of the change methods: when the context reports changes, the
// fetch is repeated and the delegate is told. With a single section the delegate gets insertions, deletions, moves
// and updates of objects; with several, only that the content will change and did change.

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

- (void) contextDidChange: (NSNotification *) note {
    NSArray *oldObjects = [[_fetchedObjects retain] autorelease];
    NSArray *oldSections = [[_sections retain] autorelease];
    if (![self performFetch: NULL])
        return;

    id<NSFetchedResultsControllerDelegate> delegate = _delegate;
    NSSet *updated = [[note userInfo] objectForKey: NSUpdatedObjectsKey];
    BOOL changed = ![oldObjects isEqualToArray: _fetchedObjects];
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

    SEL objectChange = @selector(controller:didChangeObject:atIndexPath:forChangeType:newIndexPath:);
    if (_sectionNameKeyPath == nil && [oldSections count] == 1 && [delegate respondsToSelector: objectChange]) {
        for (NSUInteger row = 0; row < [oldObjects count]; row++) {
            id object = [oldObjects objectAtIndex: row];
            if ([_fetchedObjects indexOfObjectIdenticalTo: object] == NSNotFound)
                [delegate controller: self didChangeObject: object atIndexPath: indexPath(0, row)
                    forChangeType: NSFetchedResultsChangeDelete newIndexPath: nil];
        }
        for (NSUInteger row = 0; row < [_fetchedObjects count]; row++) {
            id object = [_fetchedObjects objectAtIndex: row];
            NSUInteger oldRow = [oldObjects indexOfObjectIdenticalTo: object];
            if (oldRow == NSNotFound)
                [delegate controller: self didChangeObject: object atIndexPath: nil
                    forChangeType: NSFetchedResultsChangeInsert newIndexPath: indexPath(0, row)];
            else if (oldRow != row)
                [delegate controller: self didChangeObject: object atIndexPath: indexPath(0, oldRow)
                    forChangeType: NSFetchedResultsChangeMove newIndexPath: indexPath(0, row)];
            else if ([updated containsObject: object])
                [delegate controller: self didChangeObject: object atIndexPath: indexPath(0, oldRow)
                    forChangeType: NSFetchedResultsChangeUpdate newIndexPath: nil];
        }
    }

    if ([delegate respondsToSelector: @selector(controllerDidChangeContent:)])
        [delegate controllerDidChangeContent: self];
}

@end
