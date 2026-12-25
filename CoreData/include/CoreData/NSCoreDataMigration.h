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
- (instancetype) initMigratingFromModel: (NSManagedObjectModelReference *) currentModel
                                toModel: (NSManagedObjectModelReference *) nextModel;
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
- (instancetype) initWithSourceModel: (NSManagedObjectModel *) sourceModel destinationModel: (NSManagedObjectModel *) destinationModel;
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
