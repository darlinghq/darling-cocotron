#import "NSManagedObject-Private.h"
#import "NSManagedObjectID-Private.h"
#import <CoreData/NSAtomicStore.h>
#import <CoreData/NSAtomicStoreCacheNode.h>
#import <CoreData/NSManagedObject.h>
#import <Foundation/NSMutableDictionary.h>
#import <Foundation/NSMutableSet.h>
#import <Foundation/NSRaise.h>

@implementation NSAtomicStore

- initWithPersistentStoreCoordinator:
          (NSPersistentStoreCoordinator *) coordinator
                   configurationName: (NSString *) configurationName
                                 URL: (NSURL *) url
                             options: (NSDictionary *) options
{
    if ([super initWithPersistentStoreCoordinator: coordinator
                                configurationName: configurationName
                                              URL: url
                                          options: options] == nil)
        return nil;

    _metadata = [[NSDictionary alloc] init];
    _cacheNodes = [[NSMutableSet alloc] init];
    _objectIDToCacheNode = [[NSMutableDictionary alloc] init];
    _objectIDTable = [[NSMutableDictionary alloc] init];
    return self;
}

- (void) dealloc {
    [_metadata release];
    [_cacheNodes release];
    [_objectIDToCacheNode release];
    [_objectIDTable release];
    [super dealloc];
}

- (NSSet *) cacheNodes {
    return _cacheNodes;
}

- (NSDictionary *) metadata {
    return _metadata;
}

- (void) setMetadata: (NSDictionary *) value {
    value = [value copy];
    [_metadata release];
    _metadata = value;
}

- (void) addCacheNodes: (NSSet *) values {
    for (NSAtomicStoreCacheNode *node in values) {

        [_objectIDToCacheNode setObject: node forKey: [node objectID]];
    }
    [_cacheNodes unionSet: values];
}

- (NSAtomicStoreCacheNode *) cacheNodeForObjectID:
        (NSManagedObjectID *) objectID
{
    // kept alive for the caller: a save on another queue may replace it
    @synchronized (self) {
        return [[[_objectIDToCacheNode objectForKey: objectID] retain] autorelease];
    }
}

- (NSAtomicStoreCacheNode *) newCacheNodeForManagedObject:
        (NSManagedObject *) managedObject
{
    return [[NSAtomicStoreCacheNode alloc]
            initWithObjectID: [managedObject objectID]];
}

- (NSManagedObjectID *) objectIDForEntity: (NSEntityDescription *) entity
                          referenceObject: referenceObject
{
    @synchronized (self) {
    NSMutableDictionary *refTable =
            [_objectIDTable objectForKey: [entity name]];

    if (refTable == nil) {
        refTable = [NSMutableDictionary dictionary];
        [_objectIDTable setObject: refTable forKey: [entity name]];
    }

    NSManagedObjectID *result = [refTable objectForKey: referenceObject];

    if (result == nil) {
        result = [[[NSManagedObjectID alloc] initWithEntity: entity]
                autorelease];

        [result setReferenceObject: referenceObject];
        [result setStoreIdentifier: [self identifier]];
        [result setPersistentStore: self];

        [refTable setObject: result forKey: referenceObject];
    }

    return result;
    }
}

- (void) _uniqueObjectID: (NSManagedObjectID *) objectID {
    @synchronized (self) {
    NSEntityDescription *entity = [objectID entity];
    NSMutableDictionary *refTable =
            [_objectIDTable objectForKey: [entity name]];

    if (refTable == nil) {
        refTable = [NSMutableDictionary dictionary];
        [_objectIDTable setObject: refTable forKey: [entity name]];
    }

    id referenceObject = [objectID referenceObject];

    [refTable setObject: objectID forKey: referenceObject];
    }
}

- referenceObjectForObjectID: (NSManagedObjectID *) objectID {
    return [objectID referenceObject];
}

- (void) willRemoveCacheNodes: (NSSet *) cacheNodes {
}

// Atomic stores keep no versions: only whether the object is still there.
- (long long) _versionForObjectID: (NSManagedObjectID *) objectID {
    @synchronized (self) {
        NSAtomicStoreCacheNode *node = [self cacheNodeForObjectID: objectID];

        // a removed node can still be found by its ID, but is no longer one of the store's
        return node != nil && [_cacheNodes containsObject: node] ? 1 : 0;
    }
}

// What the store has of one object, so that a failed save can put it back: nothing, or its node and the node's values.
- (id) _stateOfObjectID: (NSManagedObjectID *) objectID {
    NSAtomicStoreCacheNode *node = [self cacheNodeForObjectID: objectID];
    if (node == nil || ![_cacheNodes containsObject: node])
        return [NSArray array];
    return [NSArray arrayWithObjects: node, [NSMutableDictionary dictionaryWithDictionary: [node propertyCache]], nil];
}

- (void) _restoreState: (id) state ofObjectID: (NSManagedObjectID *) objectID {
    if ([state count] == 0) {
        NSAtomicStoreCacheNode *node = [self cacheNodeForObjectID: objectID];
        if (node != nil && [_cacheNodes containsObject: node]) {
            [self willRemoveCacheNodes: [NSSet setWithObject: node]];
            [_cacheNodes removeObject: node];
        }
        [_objectIDToCacheNode removeObjectForKey: objectID];
        return;
    }
    NSAtomicStoreCacheNode *node = [state objectAtIndex: 0];
    [node setPropertyCache: [state objectAtIndex: 1]];
    [self addCacheNodes: [NSSet setWithObject: node]];
}

// The path component an object ID of this store has in its URI representation, and the way back.
// Stores that number their objects with integers show them as p<N>.
- (NSString *) _URIComponentForReferenceObject: (id) reference {
    if ([reference isKindOfClass: [NSNumber class]])
        return [NSString stringWithFormat: @"p%@", reference];
    return [reference description];
}

- (id) _referenceObjectForURIComponent: (NSString *) component {
    long long number;

    if ([component length] > 1 && [component characterAtIndex: 0] == 'p') {
        NSScanner *scanner = [NSScanner scannerWithString: [component substringFromIndex: 1]];

        if ([scanner scanLongLong: &number] && [scanner isAtEnd] && number > 0)
            return [NSNumber numberWithLongLong: number];
    }
    return nil;
}

- newReferenceObjectForManagedObject: (NSManagedObject *) managedObject {
    NSInvalidAbstractInvocation();
    return 0;
}

- (void) updateCacheNode: (NSAtomicStoreCacheNode *) node
        fromManagedObject: (NSManagedObject *) managedObject
{
    NSInvalidAbstractInvocation();
}

- (BOOL) load: (NSError **) error {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) save: (NSError **) error {
    NSInvalidAbstractInvocation();
    return 0;
}

@end
