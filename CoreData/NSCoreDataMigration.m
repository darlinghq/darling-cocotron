// SPDX-License-Identifier: MIT
// The classes of NSCoreDataMigration.h (the ppc slice leaves this file out).
#import <CoreData/NSCoreDataMigration.h>
#import <CoreData/CoreData.h>

static NSError *unsupported(NSString *what) {
    return [NSError errorWithDomain: NSCocoaErrorDomain code: NSFeatureUnsupportedError
                           userInfo: @{NSLocalizedDescriptionKey: [what stringByAppendingString: @" is not supported by Darling's CoreData."]}];
}

// MARK: migration

@interface NSManagedObjectModelReference ()
@property(nonatomic, retain) NSManagedObjectModel *resolvedModel;
@property(nonatomic, copy) NSString *versionChecksum;
@end
@implementation NSManagedObjectModelReference
@synthesize resolvedModel = _resolvedModel;
@synthesize versionChecksum = _versionChecksum;
- (void) dealloc {
    [_resolvedModel release];
    [_versionChecksum release];
    [super dealloc];
}
- (instancetype) initWithModel: (NSManagedObjectModel *) model versionChecksum: (NSString *) versionChecksum {
    self = [super init];
    _resolvedModel = [model retain];
    _versionChecksum = [versionChecksum copy];
    return self;
}
- (instancetype) initWithFileURL: (NSURL *) fileURL versionChecksum: (NSString *) versionChecksum {
    return [self initWithModel: [[[NSManagedObjectModel alloc] initWithContentsOfURL: fileURL] autorelease] versionChecksum: versionChecksum];
}
- (instancetype) initWithName: (NSString *) modelName inBundle: (NSBundle *) bundle versionChecksum: (NSString *) versionChecksum {
    NSURL *url = [bundle URLForResource: modelName withExtension: @"momd"];
    if (url == nil)
        url = [bundle URLForResource: modelName withExtension: @"mom"];
    return [self initWithFileURL: url versionChecksum: versionChecksum];
}
@end

@implementation NSMigrationStage
@synthesize label = _label;
- (void) dealloc {
    [_label release];
    [super dealloc];
}
@end

@interface NSLightweightMigrationStage ()
@property(nonatomic, copy) NSArray *versionChecksums;
@end
@implementation NSLightweightMigrationStage
@synthesize versionChecksums = _versionChecksums;
- (void) dealloc {
    [_versionChecksums release];
    [super dealloc];
}
- (instancetype) initWithVersionChecksums: (NSArray *) versionChecksums {
    self = [super init];
    _versionChecksums = [versionChecksums copy];
    return self;
}
@end

@interface NSCustomMigrationStage ()
@property(nonatomic, retain) NSManagedObjectModelReference *currentModel;
@property(nonatomic, retain) NSManagedObjectModelReference *nextModel;
@end
@implementation NSCustomMigrationStage
@synthesize currentModel = _currentModel;
@synthesize nextModel = _nextModel;
#if __BLOCKS__
@synthesize willMigrateHandler = _willMigrateHandler;
@synthesize didMigrateHandler = _didMigrateHandler;
#endif
- (void) dealloc {
    [_currentModel release];
    [_nextModel release];
#if __BLOCKS__
    [_willMigrateHandler release];
    [_didMigrateHandler release];
#endif
    [super dealloc];
}
- (instancetype) initMigratingFromModel: (NSManagedObjectModelReference *) currentModel toModel: (NSManagedObjectModelReference *) nextModel {
    self = [super init];
    _currentModel = [currentModel retain];
    _nextModel = [nextModel retain];
    return self;
}
@end

@interface NSStagedMigrationManager ()
@property(nonatomic, copy) NSArray *stages;
@property(nonatomic, retain) NSPersistentContainer *container;
@end
@implementation NSStagedMigrationManager
@synthesize stages = _stages;
@synthesize container = _container;
- (void) dealloc {
    [_stages release];
    [_container release];
    [super dealloc];
}
- (instancetype) initWithMigrationStages: (NSArray *) stages {
    self = [super init];
    _stages = [stages copy];
    return self;
}
@end

@interface NSMigrationManager ()
@property(nonatomic, retain) NSMappingModel *mappingModel;
@property(nonatomic, retain) NSManagedObjectModel *sourceModel;
@property(nonatomic, retain) NSManagedObjectModel *destinationModel;
@property(nonatomic, retain) NSManagedObjectContext *sourceContext;
@property(nonatomic, retain) NSManagedObjectContext *destinationContext;
@property(nonatomic) float migrationProgress;
@end
@implementation NSMigrationManager
@synthesize mappingModel = _mappingModel;
@synthesize sourceModel = _sourceModel;
@synthesize destinationModel = _destinationModel;
@synthesize sourceContext = _sourceContext;
@synthesize destinationContext = _destinationContext;
@synthesize userInfo = _userInfo;
@synthesize migrationProgress = _migrationProgress;
@synthesize usesStoreSpecificMigrationManager = _usesStoreSpecificMigrationManager;
- (void) dealloc {
    [_mappingModel release];
    [_sourceModel release];
    [_destinationModel release];
    [_sourceContext release];
    [_destinationContext release];
    [_userInfo release];
    [super dealloc];
}
- (instancetype) initWithSourceModel: (NSManagedObjectModel *) sourceModel destinationModel: (NSManagedObjectModel *) destinationModel {
    self = [super init];
    _sourceModel = [sourceModel retain];
    _destinationModel = [destinationModel retain];
    _usesStoreSpecificMigrationManager = YES;
    return self;
}
- (BOOL) migrateStoreFromURL: (NSURL *) sourceURL type: (NSString *) sStoreType options: (NSDictionary *) sOptions
            withMappingModel: (NSMappingModel *) mappings toDestinationURL: (NSURL *) dURL
             destinationType: (NSString *) dStoreType destinationOptions: (NSDictionary *) dOptions error: (NSError **) error {
    if (error)
        *error = unsupported(@"Migrating a store");
    return NO;
}
- (void) cancelMigrationWithError: (NSError *) error {}
- (void) reset { _migrationProgress = 0; }
@end

// Nothing here calls a policy: -migrateStoreFromURL: fails before any mapping begins. The methods are for subclasses
// that call super; YES lets them carry on, and no destination instance is made.
@implementation NSEntityMigrationPolicy
- (BOOL) beginEntityMapping: (NSEntityMapping *) m manager: (NSMigrationManager *) mgr error: (NSError **) e { return YES; }
- (BOOL) createDestinationInstancesForSourceInstance: (NSManagedObject *) s entityMapping: (NSEntityMapping *) m manager: (NSMigrationManager *) mgr error: (NSError **) e { return YES; }
- (BOOL) endInstanceCreationForEntityMapping: (NSEntityMapping *) m manager: (NSMigrationManager *) mgr error: (NSError **) e { return YES; }
- (BOOL) createRelationshipsForDestinationInstance: (NSManagedObject *) d entityMapping: (NSEntityMapping *) m manager: (NSMigrationManager *) mgr error: (NSError **) e { return YES; }
- (BOOL) endRelationshipCreationForEntityMapping: (NSEntityMapping *) m manager: (NSMigrationManager *) mgr error: (NSError **) e { return YES; }
- (BOOL) performCustomValidationForEntityMapping: (NSEntityMapping *) m manager: (NSMigrationManager *) mgr error: (NSError **) e { return YES; }
- (BOOL) endEntityMapping: (NSEntityMapping *) m manager: (NSMigrationManager *) mgr error: (NSError **) e { return YES; }
@end
