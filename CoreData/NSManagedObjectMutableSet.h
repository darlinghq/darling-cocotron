#import <Foundation/NSMutableSet.h>

@class NSManagedObject;

@interface NSManagedObjectMutableSet : NSMutableSet {
    NSManagedObject *_object;
    NSString *_key;
}

- initWithManagedObject: (NSManagedObject *) object key: (NSString *) key;

@end

// The set -primitiveValueForKey: gives for a to-many relationship: it is the stored value itself, so changing it keeps
// no inverse and tells no observer.
@interface NSManagedObjectPrimitiveSet : NSManagedObjectMutableSet
@end
