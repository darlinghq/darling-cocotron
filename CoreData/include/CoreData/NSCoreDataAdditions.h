// SPDX-License-Identifier: MIT
// Public classes and constants that macOS CoreData exports and Darling lacked, from the public documentation.
// The classes hold their state; what needs a store or a service Darling does not have (CloudKit, history
// tracking, staged migration, Spotlight) fails with an NSError or returns nil/NO/0 instead of pretending.
#import <Foundation/Foundation.h>
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSPersistentStoreRequest.h>
#import <CoreData/NSPersistentStore.h>
#import <CoreData/NSPersistentContainer.h>
#import <CoreData/NSPropertyDescription.h>

@class NSManagedObject, NSManagedObjectID, NSManagedObjectContext, NSManagedObjectModel, NSEntityDescription,
        NSFetchRequest, NSMappingModel, NSEntityMapping, NSPropertyMapping, NSPersistentStoreCoordinator,
        NSExpression, NSProgress, NSStagedMigrationManager, NSMigrationStage, NSManagedObjectModelReference,
        NSAsynchronousFetchRequest, NSRelationshipDescription, NSPersistentStoreDescription, NSBundle;

// MARK: composite and derived attribute descriptions

@interface NSCompositeAttributeDescription : NSAttributeDescription {
    NSArray *_elements;
}
@property(nonatomic, copy) NSArray *elements;
@end

@interface NSDerivedAttributeDescription : NSAttributeDescription {
    NSExpression *_derivationExpression;
}
@property(nonatomic, copy) NSExpression *derivationExpression;
@end

// MARK: requests and results

@interface NSPersistentStoreAsynchronousResult : NSPersistentStoreResult {
    NSManagedObjectContext *_managedObjectContext;
    NSError *_operationError;
    NSProgress *_progress;
}
@property(nonatomic, readonly, retain) NSManagedObjectContext *managedObjectContext;
@property(nonatomic, readonly, copy) NSError *operationError;
@property(nonatomic, readonly, retain) NSProgress *progress;
- (void) cancel;
@end

@interface NSAsynchronousFetchResult : NSPersistentStoreAsynchronousResult {
    NSAsynchronousFetchRequest *_fetchRequest;
    NSArray *_finalResult;
}
@property(nonatomic, readonly, retain) NSAsynchronousFetchRequest *fetchRequest;
@property(nonatomic, readonly, copy) NSArray *finalResult;
@end

@interface NSAsynchronousFetchRequest : NSPersistentStoreRequest {
    NSFetchRequest *_fetchRequest;
#if __BLOCKS__
    void (^_completionBlock)(NSAsynchronousFetchResult *);
#endif
    NSInteger _estimatedResultCount;
}
#if __BLOCKS__
- (instancetype) initWithFetchRequest: (NSFetchRequest *) request
                      completionBlock: (void (^)(NSAsynchronousFetchResult *)) blk;
#endif
@property(nonatomic, readonly, retain) NSFetchRequest *fetchRequest;
#if __BLOCKS__
@property(nonatomic, readonly, copy) void (^completionBlock)(NSAsynchronousFetchResult *);
#endif
@property(nonatomic) NSInteger estimatedResultCount;
@end

@interface NSSaveChangesRequest : NSPersistentStoreRequest {
    NSSet *_insertedObjects;
    NSSet *_updatedObjects;
    NSSet *_deletedObjects;
    NSSet *_lockedObjects;
}
- (instancetype) initWithInsertedObjects: (NSSet *) insertedObjects
                          updatedObjects: (NSSet *) updatedObjects
                          deletedObjects: (NSSet *) deletedObjects
                           lockedObjects: (NSSet *) lockedObjects;
@property(nonatomic, readonly, copy) NSSet *insertedObjects;
@property(nonatomic, readonly, copy) NSSet *updatedObjects;
@property(nonatomic, readonly, copy) NSSet *deletedObjects;
@property(nonatomic, readonly, copy) NSSet *lockedObjects;
@end
