#import "NSManagedObjectMutableSet.h"
#import <CoreData/NSManagedObject.h>
#import <CoreData/NSManagedObjectContext.h>
#import "NSManagedObject-Private.h"
#import "NSManagedObjectSetEnumerator.h"
#import <Foundation/NSRaise.h>

@implementation NSManagedObjectMutableSet

- initWithManagedObject: (NSManagedObject *) object key: (NSString *) key {
    _object = [object retain];
    _key = [key copy];
    return self;
}

- (void) dealloc {
    [_object release];
    [_key release];
    [super dealloc];
}

- (NSUInteger) count {
    return [[_object valueForKey: _key] count];
}

- member: object {
    return [[_object valueForKey:_key] member:object];
}

- (NSEnumerator *) objectEnumerator {
    return [[_object valueForKey:_key] objectEnumerator];
}

- (void) addObject: object {
    NSMutableSet *set = [NSMutableSet setWithSet: [_object valueForKey: _key]];

    [set addObject: object];

    [_object setValue: set forKey: _key];
}

- (void) removeObject: object {
    NSMutableSet *set = [NSMutableSet setWithSet: [_object valueForKey: _key]];

    [set removeObject: object];

    [_object setValue: set forKey: _key];
}

@end

@implementation NSManagedObjectPrimitiveSet

- (NSUInteger) count {
    return [[_object _primitiveIDsForKey: _key] count];
}

- member: object {
    NSSet *ids = [_object _primitiveIDsForKey: _key];

    return [object isKindOfClass: [NSManagedObject class]] && [ids containsObject: [object objectID]] ? object : nil;
}

- (NSEnumerator *) objectEnumerator {
    NSSet *ids = [[[_object _primitiveIDsForKey: _key] copy] autorelease] ?: [NSSet set];

    return [[[NSManagedObjectSetEnumerator alloc] initWithManagedObjectContext: [_object managedObjectContext]
                                                              objectEnumerator: [ids objectEnumerator]] autorelease];
}

- (void) addObject: object {
    NSMutableSet *set = [NSMutableSet setWithSet: self];

    [set addObject: object];
    [_object setPrimitiveValue: set forKey: _key];
}

- (void) removeObject: object {
    NSMutableSet *set = [NSMutableSet setWithSet: self];

    [set removeObject: object];
    [_object setPrimitiveValue: set forKey: _key];
}

@end
