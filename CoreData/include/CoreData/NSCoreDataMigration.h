// SPDX-License-Identifier: MIT
// Migration, incremental-store and CloudKit/Spotlight classes that macOS CoreData exports and Darling lacked, from the public
// documentation. What needs a service Darling does not have fails with an NSError or returns nil/NO/0.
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

// MARK: migration

@interface NSManagedObjectModelReference : NSObject {
    NSManagedObjectModel *_resolvedModel;
    NSString *_versionChecksum;
}
- (instancetype) initWithModel: (NSManagedObjectModel *) model versionChecksum: (NSString *) versionChecksum;
- (instancetype) initWithFileURL: (NSURL *) fileURL versionChecksum: (NSString *) versionChecksum;
- (instancetype) initWithName: (NSString *) modelName inBundle: (NSBundle *) bundle versionChecksum: (NSString *) versionChecksum;
@property(nonatomic, readonly, retain) NSManagedObjectModel *resolvedModel;
@property(nonatomic, readonly, copy) NSString *versionChecksum;
@end

@interface NSMigrationStage : NSObject {
    NSString *_label;
}
@property(nonatomic, copy) NSString *label;
@end

@interface NSLightweightMigrationStage : NSMigrationStage {
    NSArray *_versionChecksums;
}
- (instancetype) initWithVersionChecksums: (NSArray *) versionChecksums NS_REFINED_FOR_SWIFT;
@property(nonatomic, readonly, copy) NSArray *versionChecksums;
@end

@interface NSCustomMigrationStage : NSMigrationStage {
    NSManagedObjectModelReference *_currentModel;
    NSManagedObjectModelReference *_nextModel;
#if __BLOCKS__
    BOOL (^_willMigrateHandler)(NSStagedMigrationManager *, NSCustomMigrationStage *, NSError **);
    BOOL (^_didMigrateHandler)(NSStagedMigrationManager *, NSCustomMigrationStage *, NSError **);
#endif
}
- (instancetype) initWithCurrentModelReference: (NSManagedObjectModelReference *) currentModel
                            nextModelReference: (NSManagedObjectModelReference *) nextModel
        NS_SWIFT_NAME(init(migratingFrom:to:));
@property(nonatomic, readonly, retain) NSManagedObjectModelReference *currentModel;
@property(nonatomic, readonly, retain) NSManagedObjectModelReference *nextModel;
#if __BLOCKS__
@property(nonatomic, copy) BOOL (^willMigrateHandler)(NSStagedMigrationManager *, NSCustomMigrationStage *, NSError **) NS_REFINED_FOR_SWIFT;
@property(nonatomic, copy) BOOL (^didMigrateHandler)(NSStagedMigrationManager *, NSCustomMigrationStage *, NSError **) NS_REFINED_FOR_SWIFT;
#endif
@end

@interface NSStagedMigrationManager : NSObject {
    NSArray *_stages;
    NSPersistentContainer *_container;
}
- (instancetype) initWithMigrationStages: (NSArray *) stages NS_REFINED_FOR_SWIFT;
@property(nonatomic, readonly, copy) NSArray *stages;
@property(nonatomic, readonly, retain) NSPersistentContainer *container;
@end

@interface NSMigrationManager : NSObject {
    NSMappingModel *_mappingModel;
    NSManagedObjectModel *_sourceModel;
    NSManagedObjectModel *_destinationModel;
    NSManagedObjectContext *_sourceContext;
    NSManagedObjectContext *_destinationContext;
    NSDictionary *_userInfo;
    float _migrationProgress;
    BOOL _usesStoreSpecificMigrationManager;
}
- (nonnull instancetype) initWithSourceModel: (nonnull NSManagedObjectModel *) sourceModel
                             destinationModel: (nonnull NSManagedObjectModel *) destinationModel;
- (BOOL) migrateStoreFromURL: (NSURL *) sourceURL type: (NSString *) sStoreType options: (NSDictionary *) sOptions
            withMappingModel: (NSMappingModel *) mappings toDestinationURL: (NSURL *) dURL
             destinationType: (NSString *) dStoreType destinationOptions: (NSDictionary *) dOptions error: (NSError **) error;
- (void) cancelMigrationWithError: (NSError *) error;
- (void) reset;
@property(nonatomic, readonly, retain) NSMappingModel *mappingModel;
@property(nonatomic, readonly, retain) NSManagedObjectModel *sourceModel;
@property(nonatomic, readonly, retain) NSManagedObjectModel *destinationModel;
@property(nonatomic, readonly, retain) NSManagedObjectContext *sourceContext;
@property(nonatomic, readonly, retain) NSManagedObjectContext *destinationContext;
@property(nonatomic, retain) NSDictionary *userInfo;
@property(nonatomic, readonly) float migrationProgress;
@property(nonatomic) BOOL usesStoreSpecificMigrationManager;
@end

@interface NSEntityMigrationPolicy : NSObject
- (BOOL) beginEntityMapping: (NSEntityMapping *) mapping manager: (NSMigrationManager *) manager error: (NSError **) error;
- (BOOL) createDestinationInstancesForSourceInstance: (NSManagedObject *) sInstance entityMapping: (NSEntityMapping *) mapping
                                             manager: (NSMigrationManager *) manager error: (NSError **) error;
- (BOOL) endInstanceCreationForEntityMapping: (NSEntityMapping *) mapping manager: (NSMigrationManager *) manager error: (NSError **) error;
- (BOOL) createRelationshipsForDestinationInstance: (NSManagedObject *) dInstance entityMapping: (NSEntityMapping *) mapping
                                           manager: (NSMigrationManager *) manager error: (NSError **) error;
- (BOOL) endRelationshipCreationForEntityMapping: (NSEntityMapping *) mapping manager: (NSMigrationManager *) manager error: (NSError **) error;
- (BOOL) performCustomValidationForEntityMapping: (NSEntityMapping *) mapping manager: (NSMigrationManager *) manager error: (NSError **) error;
- (BOOL) endEntityMapping: (NSEntityMapping *) mapping manager: (NSMigrationManager *) manager error: (NSError **) error;
@end

// MARK: incremental stores (a subclass supplies the store; this class has none)

@interface NSIncrementalStoreNode : NSObject {
    NSManagedObjectID *_objectID;
    uint64_t _version;
    NSDictionary *_values;
}
- (instancetype) initWithObjectID: (NSManagedObjectID *) objectID withValues: (NSDictionary *) values version: (uint64_t) version;
- (void) updateWithValues: (NSDictionary *) values version: (uint64_t) version;
@property(nonatomic, readonly, retain) NSManagedObjectID *objectID;
@property(nonatomic, readonly) uint64_t version;
- (id) valueForPropertyDescription: (NSPropertyDescription *) prop;
@end

@interface NSIncrementalStore : NSPersistentStore
+ (id) identifierForNewStoreAtURL: (NSURL *) storeURL;
- (BOOL) loadMetadata: (NSError **) error;
- (id) executeRequest: (NSPersistentStoreRequest *) request withContext: (NSManagedObjectContext *) context error: (NSError **) error;
- (NSIncrementalStoreNode *) newValuesForObjectWithID: (NSManagedObjectID *) objectID withContext: (NSManagedObjectContext *) context error: (NSError **) error;
- (id) newValueForRelationship: (NSRelationshipDescription *) relationship forObjectWithID: (NSManagedObjectID *) objectID
                   withContext: (NSManagedObjectContext *) context error: (NSError **) error;
- (NSArray *) obtainPermanentIDsForObjects: (NSArray *) array error: (NSError **) error;
- (NSManagedObjectID *) newObjectIDForEntity: (NSEntityDescription *) entity referenceObject: (id) data;
- (id) referenceObjectForObjectID: (NSManagedObjectID *) objectID;
@end

// MARK: CloudKit and Spotlight (no service behind them: they fail or answer nil)

@interface NSPersistentCloudKitContainerOptions : NSObject {
    NSString *_containerIdentifier;
    NSInteger _databaseScope;
}
- (instancetype) initWithContainerIdentifier: (NSString *) containerIdentifier;
@property(nonatomic, readonly, copy) NSString *containerIdentifier;
@property(nonatomic) NSInteger databaseScope;
@end

@interface NSPersistentCloudKitContainerEvent : NSObject <NSCopying>
@property(nonatomic, readonly, copy) NSUUID *identifier;
@property(nonatomic, readonly, copy) NSString *storeIdentifier;
@property(nonatomic, readonly) NSInteger type;
@property(nonatomic, readonly, copy) NSDate *startDate;
@property(nonatomic, readonly, copy) NSDate *endDate;
@property(nonatomic, readonly) BOOL succeeded;
@property(nonatomic, readonly, copy) NSError *error;
@end

@interface NSPersistentCloudKitContainerEventResult : NSPersistentStoreResult
@property(nonatomic, readonly, retain) id result;
@property(nonatomic, readonly) NSInteger resultType;
@end

@interface NSPersistentCloudKitContainerEventRequest : NSPersistentStoreRequest {
    NSInteger _resultType;
}
+ (instancetype) fetchEventsAfterDate: (NSDate *) date;
+ (instancetype) fetchEventsMatchingFetchRequest: (NSFetchRequest *) fetchRequest;
@property(nonatomic) NSInteger resultType;
@end

@interface NSPersistentCloudKitContainer : NSPersistentContainer
- (BOOL) initializeCloudKitSchemaWithOptions: (NSUInteger) options error: (NSError **) error;
// CKRecord and CKRecordID stand behind the id: nothing here gives any out
- (id) recordForManagedObjectID: (NSManagedObjectID *) managedObjectID;
- (NSDictionary *) recordsForManagedObjectIDs: (NSArray *) managedObjectIDs;
- (id) recordIDForManagedObjectID: (NSManagedObjectID *) managedObjectID;
- (NSDictionary *) recordIDsForManagedObjectIDs: (NSArray *) managedObjectIDs;
- (BOOL) canUpdateRecordForManagedObjectWithID: (NSManagedObjectID *) objectID;
- (BOOL) canDeleteRecordForManagedObjectWithID: (NSManagedObjectID *) objectID;
- (BOOL) canModifyManagedObjectsInStore: (NSPersistentStore *) store;
@end

@interface NSCoreDataCoreSpotlightDelegate : NSObject
- (instancetype) initForStoreWithDescription: (NSPersistentStoreDescription *) description coordinator: (NSPersistentStoreCoordinator *) psc;
- (NSString *) domainIdentifier;
- (NSString *) indexName;
- (void) startSpotlightIndexing;
- (void) stopSpotlightIndexing;
@end

