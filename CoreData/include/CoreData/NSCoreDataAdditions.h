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

// MARK: expression and composite attribute descriptions

@interface NSExpressionDescription : NSPropertyDescription
@property(nonatomic, copy) NSExpression *expression;
@property(nonatomic) NSAttributeType expressionResultType;
@end

@interface NSCompositeAttributeDescription : NSAttributeDescription
@property(nonatomic, copy) NSArray *elements;
@end

@interface NSDerivedAttributeDescription : NSAttributeDescription
@property(nonatomic, copy) NSExpression *derivationExpression;
@end

// MARK: requests and results

@interface NSPersistentStoreAsynchronousResult : NSPersistentStoreResult
@property(nonatomic, readonly, retain) NSManagedObjectContext *managedObjectContext;
@property(nonatomic, readonly, copy) NSError *operationError;
@property(nonatomic, readonly, retain) NSProgress *progress;
- (void) cancel;
@end

@interface NSAsynchronousFetchResult : NSPersistentStoreAsynchronousResult
@property(nonatomic, readonly, retain) NSAsynchronousFetchRequest *fetchRequest;
@property(nonatomic, readonly, copy) NSArray *finalResult;
@end

@interface NSAsynchronousFetchRequest : NSPersistentStoreRequest
- (instancetype) initWithFetchRequest: (NSFetchRequest *) request
                      completionBlock: (void (^)(NSAsynchronousFetchResult *)) blk;
@property(nonatomic, readonly, retain) NSFetchRequest *fetchRequest;
@property(nonatomic, readonly, copy) void (^completionBlock)(NSAsynchronousFetchResult *);
@property(nonatomic) NSInteger estimatedResultCount;
@end

typedef NS_ENUM(NSUInteger, NSBatchInsertRequestResultType) {
    NSBatchInsertRequestResultTypeStatusOnly = 0,
    NSBatchInsertRequestResultTypeObjectIDs = 1,
    NSBatchInsertRequestResultTypeCount = 2
};

@interface NSBatchInsertRequest : NSPersistentStoreRequest
+ (instancetype) batchInsertRequestWithEntityName: (NSString *) entityName objects: (NSArray *) dictionaries;
- (instancetype) initWithEntityName: (NSString *) entityName objects: (NSArray *) dictionaries;
- (instancetype) initWithEntity: (NSEntityDescription *) entity objects: (NSArray *) dictionaries;
@property(nonatomic, readonly, copy) NSString *entityName;
@property(nonatomic, readonly, retain) NSEntityDescription *entity;
@property(nonatomic, copy) NSArray *objectsToInsert;
@property(nonatomic) NSBatchInsertRequestResultType resultType;
@property(nonatomic, copy) BOOL (^dictionaryHandler)(NSMutableDictionary *);
@property(nonatomic, copy) BOOL (^managedObjectHandler)(NSManagedObject *);
@end

@interface NSBatchInsertResult : NSPersistentStoreResult
@property(nonatomic, readonly, retain) id result;
@property(nonatomic, readonly) NSBatchInsertRequestResultType resultType;
@end

@interface NSSaveChangesRequest : NSPersistentStoreRequest
- (instancetype) initWithInsertedObjects: (NSSet *) insertedObjects
                          updatedObjects: (NSSet *) updatedObjects
                          deletedObjects: (NSSet *) deletedObjects
                           lockedObjects: (NSSet *) lockedObjects;
@property(nonatomic, readonly, copy) NSSet *insertedObjects;
@property(nonatomic, readonly, copy) NSSet *updatedObjects;
@property(nonatomic, readonly, copy) NSSet *deletedObjects;
@property(nonatomic, readonly, copy) NSSet *lockedObjects;
@end

// MARK: persistent history (the stores keep none: a history request fails)

@interface NSPersistentHistoryToken : NSObject <NSCopying, NSSecureCoding>
@end

@class NSPersistentHistoryTransaction;
typedef NS_ENUM(NSInteger, NSPersistentHistoryChangeType) {
    NSPersistentHistoryChangeTypeInsert = 0,
    NSPersistentHistoryChangeTypeUpdate = 1,
    NSPersistentHistoryChangeTypeDelete = 2
};

@interface NSPersistentHistoryChange : NSObject <NSCopying>
@property(nonatomic, readonly) int64_t changeID;
@property(nonatomic, readonly, retain) NSManagedObjectID *changedObjectID;
@property(nonatomic, readonly) NSPersistentHistoryChangeType changeType;
@property(nonatomic, readonly, retain) NSPersistentHistoryTransaction *transaction;
@property(nonatomic, readonly, copy) NSDictionary *tombstone;
@property(nonatomic, readonly, copy) NSSet *updatedProperties;
@end

@interface NSPersistentHistoryTransaction : NSObject <NSCopying>
@property(nonatomic, readonly, copy) NSDate *timestamp;
@property(nonatomic, readonly, copy) NSArray *changes;
@property(nonatomic, readonly) int64_t transactionNumber;
@property(nonatomic, readonly, copy) NSString *storeID;
@property(nonatomic, readonly, copy) NSString *bundleID;
@property(nonatomic, readonly, copy) NSString *processID;
@property(nonatomic, readonly, copy) NSString *contextName;
@property(nonatomic, readonly, copy) NSString *author;
@property(nonatomic, readonly, retain) NSPersistentHistoryToken *token;
- (NSNotification *) objectIDNotification;
@end

typedef NS_ENUM(NSInteger, NSPersistentHistoryResultType) {
    NSPersistentHistoryResultTypeStatusOnly = 0,
    NSPersistentHistoryResultTypeObjectIDs = 1,
    NSPersistentHistoryResultTypeCount = 2,
    NSPersistentHistoryResultTypeTransactionsOnly = 3,
    NSPersistentHistoryResultTypeChangesOnly = 4,
    NSPersistentHistoryResultTypeTransactionsAndChanges = 5
};

@interface NSPersistentHistoryResult : NSPersistentStoreResult
@property(nonatomic, readonly, retain) id result;
@property(nonatomic, readonly) NSPersistentHistoryResultType resultType;
@end

@interface NSPersistentHistoryChangeRequest : NSPersistentStoreRequest
+ (instancetype) fetchHistoryAfterDate: (NSDate *) date;
+ (instancetype) fetchHistoryAfterToken: (NSPersistentHistoryToken *) token;
+ (instancetype) fetchHistoryAfterTransaction: (NSPersistentHistoryTransaction *) transaction;
+ (instancetype) deleteHistoryBeforeDate: (NSDate *) date;
+ (instancetype) deleteHistoryBeforeToken: (NSPersistentHistoryToken *) token;
@property(nonatomic) NSPersistentHistoryResultType resultType;
@property(nonatomic, readonly, copy) NSPersistentHistoryToken *token;
@end

@interface NSQueryGenerationToken : NSObject <NSCopying, NSSecureCoding>
+ (NSQueryGenerationToken *) currentQueryGenerationToken;
@end

// MARK: constraints

@interface NSConstraintConflict : NSObject
- (instancetype) initWithConstraint: (NSArray *) contraint databaseObject: (NSManagedObject *) databaseObject
                   databaseSnapshot: (NSDictionary *) databaseSnapshot conflictingObjects: (NSArray *) conflictingObjects
                 conflictingSnapshots: (NSArray *) conflictingSnapshots;
@property(nonatomic, readonly, copy) NSArray *constraint;
@property(nonatomic, readonly, copy) NSDictionary *constraintValues;
@property(nonatomic, readonly, retain) NSManagedObject *databaseObject;
@property(nonatomic, readonly, copy) NSDictionary *databaseSnapshot;
@property(nonatomic, readonly, copy) NSArray *conflictingObjects;
@property(nonatomic, readonly, copy) NSArray *conflictingSnapshots;
@end

// MARK: constants

extern const double NSCoreDataVersionNumber;
extern NSString *const NSPersistentStoreURLKey;
extern NSString *const NSPersistentStoreForceDestroyOption;
extern NSString *const NSPersistentStoreUnlinkDestroyOption;
extern NSString *const NSPersistentStoreFileProtectionKey;
extern NSString *const NSPersistentStoreModelVersionChecksumKey;
extern NSString *const NSPersistentStoreRemoteChangeNotificationOptionKey;
extern NSString *const NSPersistentStoreRemoteChangeNotificationPostOptionKey;
extern NSString *const NSPersistentStoreRemoteChangeNotification;
extern NSString *const NSPersistentStoreCoordinatorStoresWillChangeNotification;
extern NSString *const NSPersistentStoreCoordinatorWillRemoveStoreNotification;
extern NSString *const NSPersistentStoreDidImportUbiquitousContentChangesNotification;
extern NSString *const NSPersistentStoreUbiquitousContainerIdentifierKey;
extern NSString *const NSPersistentStoreUbiquitousContentNameKey;
extern NSString *const NSPersistentStoreUbiquitousContentURLKey;
extern NSString *const NSPersistentStoreConnectionPoolMaxSizeKey;
extern NSString *const NSPersistentStoreStagedMigrationManagerOptionKey;
extern NSString *const NSPersistentStoreServiceConfigurationOptionKey;
extern NSString *const NSPersistentStoreMirroringDelegateOptionKey;
extern NSString *const NSPersistentStoreMirroringOptionsKey;
extern NSString *const NSPersistentStoreTrackIndexUseOptionKey;
extern NSString *const NSPersistentHistoryTrackingKey;
extern NSString *const NSPersistentHistoryTokenKey;
extern NSString *const NSPersistentHistoryTrackingEntitiesToExclude;
extern NSString *const NSPersistentHistoryTrackingEntitiesToInclude;
extern NSString *const NSPersistentHistoryAllowPartialHistoryMigration;
extern NSString *const NSPersistentHistoryUseContextObjectsForDeletes;
extern NSString *const NSAutomaticMigrationUseDocumentDestinationOption;
extern NSString *const NSIgnorePersistentStoreVersioningOption;
extern NSString *const NSStoreModelVersionIdentifiersKey;
extern NSString *const NSEntityRenamingShouldRebaseKey;
extern NSString *const NSSQLiteAnalyzeOption;
extern NSString *const NSSQLitePersistWALOption;
extern NSString *const NSSQLiteErrorDomain;
extern NSString *const NSXPCStoreType;
extern NSString *const NSManagedObjectContextWillSaveFromPersistentDocumentNotification;
extern NSString *const NSManagedObjectContextDidSaveFromPersistentDocumentNotification;
extern NSString *const NSPersistentCloudKitContainerEventChangedNotification;
extern NSString *const NSPersistentCloudKitContainerEventUserInfoKey;
