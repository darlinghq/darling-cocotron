#import <Foundation/NSSet.h>

@class NSManagedObjectContext;

@interface NSManagedObjectSet : NSSet {
    NSManagedObjectContext *_context;
    NSSet *_set;
    NSMutableSet *_unfired;
    NSString *_key;
}

- initWithManagedObjectContext: (NSManagedObjectContext *) context
                           set: (NSSet *) set
                       unfired: (NSMutableSet *) unfired
                           key: (NSString *) key;

@end
