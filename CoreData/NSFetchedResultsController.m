// SPDX-License-Identifier: MIT
#import <CoreData/NSFetchedResultsController.h>
#import <CoreData/NSManagedObjectContext.h>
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
    if ([[fetchRequest sortDescriptors] count] == 0)
        [NSException raise: NSInvalidArgumentException
                    format: @"The fetch request of a fetched results controller needs a sort descriptor."];
    _fetchRequest = [fetchRequest retain];
    _context = [context retain];
    _sectionNameKeyPath = [sectionNameKeyPath copy];
    _cacheName = [name copy];
    return self;
}

- (BOOL) performFetch: (NSError **) error {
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

    if (!_observing) {
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_contextDidChange:)
                                                     name: NSManagedObjectContextObjectsDidChangeNotification
                                                   object: _context];
        _observing = YES;
    }
    return YES;
}

- (void) _contextDidChange: (NSNotification *) note {
    if ([_delegate respondsToSelector: @selector(controllerWillChangeContent:)])
        [_delegate controllerWillChangeContent: self];
    [self performFetch: NULL];
    if ([_delegate respondsToSelector: @selector(controllerDidChangeContent:)])
        [_delegate controllerDidChangeContent: self];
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
