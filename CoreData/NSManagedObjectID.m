#import "NSManagedObjectID-Private.h"
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSManagedObjectID.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreFoundation/CFUUID.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>

extern id objc_storeWeak(id *location, id value);
extern id objc_loadWeak(id *location);

@implementation NSManagedObjectID

- initWithEntity: (NSEntityDescription *) entity {
    _entity = [entity retain];
    _isTemporaryID = YES;
    _storeIdentifier = nil;

    CFUUIDRef uuid = CFUUIDCreate(NULL);
    _referenceObject = (NSString *) CFUUIDCreateString(NULL, uuid);
    CFRelease(uuid);

    return self;
}

- (void) dealloc {
    objc_storeWeak((id *) &_persistentStore, nil);
    [_entity release];
    [_storeIdentifier release];
    [_referenceObject release];
    [super dealloc];
}

/* NSManagedObjectID is hashed/equal by ptr value, they are uniqued per
   persistent store and should be the same instance for all references to the
   same underlying NSManagedObject
 */

- copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (NSEntityDescription *) entity {
    return _entity;
}

- (NSString *) storeIdentifier {
    return _storeIdentifier;
}

- (BOOL) isTemporaryID {
    return _isTemporaryID;
}

- referenceObject {
    return _referenceObject;
}

- (NSURL *) URIRepresentation {
    // Permanent IDs of stores that number their objects read p<N>, temporary IDs t<UUID>.
    NSString *component;
    if (_isTemporaryID)
        component = [@"t" stringByAppendingString:_referenceObject];
    else if (_storeClass != Nil) // the URI stays the same once the store is gone
        component = [_storeClass _URIComponentForReferenceObject:_referenceObject];
    else
        component = [_referenceObject description];
    NSString *path = [[@"/" stringByAppendingPathComponent:[_entity name]] stringByAppendingPathComponent:component];
    NSString *host = _isTemporaryID ? @"" : _storeIdentifier;

    return [[[NSURL alloc] initWithScheme: @"x-coredata" host: host
                                     path: path] autorelease];
}

// for sort descriptors on objectID: temporary IDs first as on macOS, then p2 before p10
- (NSComparisonResult) compare: (NSManagedObjectID *) other {
    if (_isTemporaryID != [other isTemporaryID])
        return _isTemporaryID ? NSOrderedAscending : NSOrderedDescending;
    NSComparisonResult result = [(_storeIdentifier ?: @"") compare: ([other storeIdentifier] ?: @"")];
    if (result == NSOrderedSame)
        result = [([_entity name] ?: @"") compare: ([[other entity] name] ?: @"")];
    if (result != NSOrderedSame)
        return result;
    id reference = [other referenceObject];
    if ([_referenceObject isKindOfClass: [NSNumber class]] && [reference isKindOfClass: [NSNumber class]])
        return [_referenceObject compare: reference];
    return [([_referenceObject description] ?: @"") compare: ([reference description] ?: @"") options: NSNumericSearch];
}

- (NSPersistentStore *) persistentStore {
    return objc_loadWeak((id *) &_persistentStore); // nil once the store is deallocated
}

- (void) setStoreIdentifier: (NSString *) value {
    value = [value copy];
    [_storeIdentifier release];
    _storeIdentifier = value;
}

- (void) setReferenceObject: value {
    _isTemporaryID = NO;
    value = [value copy];
    [_referenceObject release];
    _referenceObject = value;
}

- (void) setPersistentStore: (NSPersistentStore *) store {
    objc_storeWeak((id *) &_persistentStore, store);
    _storeClass = [store class];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ %p temp=%d, ref=%@>", [self class],
                                       self, _isTemporaryID, _referenceObject];
}

@end
