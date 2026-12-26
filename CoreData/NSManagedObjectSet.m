#import "NSManagedObjectSet.h"
#import "NSManagedObjectSetEnumerator.h"
#import <CoreData/NSManagedObject.h>
#import <CoreData/NSManagedObjectContext.h>

@implementation NSManagedObjectSet

- initWithManagedObjectContext: (NSManagedObjectContext *) context
                           set: (NSSet *) set
                       unfired: (NSMutableSet *) unfired
                           key: (NSString *) key
{
    _context = [context retain];
    _set = [set retain];
    _unfired = [unfired retain];
    _key = [key copy];
    return self;
}

- (void) dealloc {
    [_context release];
    [_set release];
    [_unfired release];
    [_key release];
    [super dealloc];
}

- (NSUInteger) count {
    [_unfired removeObject: _key];
    return [_set count];
}

- member: object {
    [_unfired removeObject: _key];
    NSManagedObjectID *objectID = [_set member:[object objectID]];
    return objectID ? [_context objectWithID:objectID] : nil;
}

- (NSEnumerator *) objectEnumerator {
    [_unfired removeObject: _key];
    NSEnumerator *state = [_set objectEnumerator];

    if (state == nil)
        return nil;

    return [[[NSManagedObjectSetEnumerator alloc]
            initWithManagedObjectContext: _context
                        objectEnumerator: state] autorelease];
}

@end
