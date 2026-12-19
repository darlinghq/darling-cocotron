// SPDX-License-Identifier: MIT
//
// Every export of macOS CoreData that the clients of the dyld shared cache bind (a census taken in a guest with
// dyld's verbose output; 243 names, the metaclasses are implied by the classes) resolves in Darling's CoreData image
// or in the Swift overlay it re-exports: the Objective-C classes by name, the constants and the Swift entry points
// through dlsym on the CoreData image. A class that exists also has a metaclass. Prints PASS when all are found; the
// exit code is the number of names missing.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <CoreData/CoreData.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static const char *const names[] = {
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE18managedObjectMergeAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE18migrationCancelledAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE23managedObjectValidationAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE26persistentStoreInvalidTypeAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE27migrationManagerSourceStoreAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE27migrationMissingSourceModelAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE28managedObjectConstraintMergeAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE28migrationMissingMappingModelAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE32migrationManagerDestinationStoreAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE33managedObjectReferentialIntegrityAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE34validationMissingMandatoryPropertyAEvgZ",
    "$s10Foundation10CocoaErrorV4CodeV8CoreDataE9migrationAEvgZ",
    "$sSo17NSPersistentStoreC8CoreDataE0B4TypeV6sqliteAEvgZ",
    "$sSo17NSPersistentStoreC8CoreDataE0B4TypeVMa",
    "$sSo18NSMigrationManagerC8CoreDataE12migrateStore4from4type7options7mapping2toAfGy10Foundation3URLV_So012NSPersistentF0CACE0F4TypeVSDys11AnyHashableVypGSgSo14NSMappingModelCAlpTtKF",
    "$sSo21NSPersistentContainerC8CoreDataE19defaultDirectoryURL10Foundation0G0VvgZ",
    "$sSo21NSPersistentContainerC8CoreDataE21performBackgroundTaskyxxSo22NSManagedObjectContextCKcYaKlF",
    "$sSo21NSPersistentContainerC8CoreDataE21performBackgroundTaskyxxSo22NSManagedObjectContextCKcYaKlFTu",
    "$sSo22NSAttributeDescriptionC8CoreDataE13AttributeTypeV4dateAEvgZ",
    "$sSo22NSAttributeDescriptionC8CoreDataE13AttributeTypeV6stringAEvgZ",
    "$sSo22NSAttributeDescriptionC8CoreDataE13AttributeTypeVMa",
    "$sSo22NSCustomMigrationStageC8CoreDataE13migratingFrom2toABSo29NSManagedObjectModelReferenceC_AGtcfC",
    "$sSo22NSCustomMigrationStageC8CoreDataE17didMigrateHandlerySo08NSStagedB7ManagerC_ABtKcSgvs",
    "$sSo22NSCustomMigrationStageC8CoreDataE18willMigrateHandlerySo08NSStagedB7ManagerC_ABtKcSgvs",
    "$sSo22NSManagedObjectContextC8CoreDataE015didMergeChangesB15IDsNotificationSo18NSNotificationNameavgZ",
    "$sSo22NSManagedObjectContextC8CoreDataE07didSaveB15IDsNotificationSo18NSNotificationNameavgZ",
    "$sSo22NSManagedObjectContextC8CoreDataE14performAndWaityxxyKXEKlF",
    "$sSo22NSManagedObjectContextC8CoreDataE15NotificationKeyO07deletedB3IDsyA2EmFWC",
    "$sSo22NSManagedObjectContextC8CoreDataE15NotificationKeyO07updatedB3IDsyA2EmFWC",
    "$sSo22NSManagedObjectContextC8CoreDataE15NotificationKeyO08insertedB3IDsyA2EmFWC",
    "$sSo22NSManagedObjectContextC8CoreDataE15NotificationKeyO14deletedObjectsyA2EmFWC",
    "$sSo22NSManagedObjectContextC8CoreDataE15NotificationKeyO14updatedObjectsyA2EmFWC",
    "$sSo22NSManagedObjectContextC8CoreDataE15NotificationKeyO15insertedObjectsyA2EmFWC",
    "$sSo22NSManagedObjectContextC8CoreDataE15NotificationKeyO8rawValueSSvg",
    "$sSo22NSManagedObjectContextC8CoreDataE15NotificationKeyOMa",
    "$sSo22NSManagedObjectContextC8CoreDataE17ScheduledTaskTypeO8enqueuedyA2EmFWC",
    "$sSo22NSManagedObjectContextC8CoreDataE17ScheduledTaskTypeO9immediateyA2EmFWC",
    "$sSo22NSManagedObjectContextC8CoreDataE17ScheduledTaskTypeOMa",
    "$sSo22NSManagedObjectContextC8CoreDataE26didSaveObjectsNotificationSo18NSNotificationNameavgZ",
    "$sSo22NSManagedObjectContextC8CoreDataE5count3forSiSo14NSFetchRequestCyxG_tKSo0hI6ResultRzlF",
    "$sSo22NSManagedObjectContextC8CoreDataE5fetchySayxGSo14NSFetchRequestCyxGKSo0gH6ResultRzlF",
    "$sSo22NSManagedObjectContextC8CoreDataE7perform8schedule_xAbCE17ScheduledTaskTypeO_xyKctYaKlF",
    "$sSo22NSManagedObjectContextC8CoreDataE7perform8schedule_xAbCE17ScheduledTaskTypeO_xyKctYaKlFTu",
    "$sSo23NSExpressionDescriptionC8CoreDataE10resultTypeSo011NSAttributeB0CACE09AttributeF0Vvs",
    "$sSo24NSStagedMigrationManagerC8CoreDataEyABSaySo16NSMigrationStageCGcfC",
    "$sSo27NSLightweightMigrationStageC8CoreDataEyABSaySSGcfC",
    "$sSo28NSPersistentStoreCoordinatorC8CoreDataE017destroyPersistentB02at4type7optionsy10Foundation3URLV_So0aB0CACE0B4TypeVSDys11AnyHashableVypGSgtKF",
    "$sSo28NSPersistentStoreCoordinatorC8CoreDataE017replacePersistentB02at18destinationOptions04withgB4From06sourceJ04typey10Foundation3URLV_SDys11AnyHashableVypGSgAlPSo0aB0CACE0B4TypeVtKF",
    "$sSo28NSPersistentStoreCoordinatorC8CoreDataE021metadataForPersistentB04type2at7optionsSDySSypGSo0aB0CACE0B4TypeV_10Foundation3URLVSDys11AnyHashableVypGSgtKFZ",
    "$sSo28NSPersistentStoreCoordinatorC8CoreDataE15managedObjectID3forSo09NSManagedgH0CSgSS_tF",
    "$sSo28NSPersistentStoreCoordinatorC8CoreDataE8register_7forNameyxm_SStSeRzSERzlF",
    "NSAutomaticMigrationUseDocumentDestinationOption",
    "_NSBackgroundThreadConfinementConcurrencyType",
    "NSCKRecordIDAttributeName",
    "NSCKRecordSystemFieldsAttributeName",
    "NSCloudKitMirroringDelegateDidResetSyncNotificationName",
    "NSCloudKitMirroringDelegateResetSyncReasonKey",
    "NSCloudKitMirroringDelegateWillResetSyncNotificationName",
    "NSCoreDataVersionNumber",
    "NSEntityRenamingShouldRebaseKey",
    "NSIgnorePersistentStoreVersioningOption",
    "NSManagedObjectContextDidSaveFromPersistentDocumentNotification",
    "_NSManagedObjectContextObjectsDidChangePrivateNotification",
    "NSManagedObjectContextWillSaveFromPersistentDocumentNotification",
    "NSPersistentCloudKitContainerActivityChangedNotificationName",
    "NSPersistentCloudKitContainerEventChangedNotification",
    "NSPersistentCloudKitContainerEventUserInfoKey",
    "NSPersistentHistoryAllowPartialHistoryMigration",
    "NSPersistentHistoryTokenKey",
    "NSPersistentHistoryTrackingEntitiesToExclude",
    "NSPersistentHistoryTrackingEntitiesToInclude",
    "NSPersistentHistoryTrackingKey",
    "NSPersistentHistoryUseContextObjectsForDeletes",
    "NSPersistentStoreConnectionPoolMaxSizeKey",
    "NSPersistentStoreCoordinatorResourceBundlesForMigration",
    "NSPersistentStoreCoordinatorStoresWillChangeNotification",
    "NSPersistentStoreCoordinatorWillRemoveStoreNotification",
    "NSPersistentStoreDidImportUbiquitousContentChangesNotification",
    "NSPersistentStoreFileProtectionKey",
    "NSPersistentStoreForceDestroyOption",
    "NSPersistentStoreMirroringDelegateOptionKey",
    "NSPersistentStoreMirroringOptionsKey",
    "NSPersistentStoreModelVersionChecksumKey",
    "NSPersistentStoreOrderKeyUpdateNotification",
    "NSPersistentStoreRemoteChangeNotification",
    "NSPersistentStoreRemoteChangeNotificationOptionKey",
    "NSPersistentStoreRemoteChangeNotificationPostOptionKey",
    "NSPersistentStoreServiceConfigurationOptionKey",
    "NSPersistentStoreStagedMigrationManagerOptionKey",
    "NSPersistentStoreTrackIndexUseOptionKey",
    "NSPersistentStoreUbiquitousContainerIdentifierKey",
    "NSPersistentStoreUbiquitousContentNameKey",
    "NSPersistentStoreUbiquitousContentURLKey",
    "NSPersistentStoreUnlinkDestroyOption",
    "NSPersistentStoreURLKey",
    "NSRemotePersistentStoreDidChangeNotification",
    "NSSQLiteAnalyzeOption",
    "NSSQLiteErrorDomain",
    "NSSQLitePersistWALOption",
    "NSSQLiteSEEKeychainItemOption",
    "NSStoreModelVersionIdentifiersKey",
    "_NSTriggerModifiedObjectIDsKey",
    "_NSTriggerModifiedObjectsKey",
    "NSXPCStoreAnonymousListenerKey",
    "NSXPCStoreDaemonizeKey",
    "NSXPCStoreEntitlementNamesKey",
    "NSXPCStorePostUpdateNotificationsKey",
    "NSXPCStoreServerEndpointFactoryKey",
    "NSXPCStoreServiceNameKey",
    "NSXPCStoreSkipModelCheckKey",
    "NSXPCStoreType",
    "OBJC_CLASS_$_NSAsynchronousFetchRequest",
    "OBJC_CLASS_$_NSAsynchronousFetchResult",
    "OBJC_CLASS_$_NSBatchInsertRequest",
    "OBJC_CLASS_$_NSBatchInsertResult",
    "OBJC_CLASS_$_NSCachingFetchRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringDelegate",
    "OBJC_CLASS_$_NSCloudKitMirroringDelegateOptions",
    "OBJC_CLASS_$_NSCloudKitMirroringDelegateSerializationRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringDelegateSerializationRequestResult",
    "OBJC_CLASS_$_NSCloudKitMirroringExportProgressRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringExportProgressResult",
    "OBJC_CLASS_$_NSCloudKitMirroringExportRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringFetchRecordsRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringFetchRecordsResult",
    "OBJC_CLASS_$_NSCloudKitMirroringImportRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringInitializeSchemaRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringRequestOptions",
    "OBJC_CLASS_$_NSCloudKitMirroringResetMetadataRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringResetZoneRequest",
    "OBJC_CLASS_$_NSCloudKitMirroringResult",
    "OBJC_CLASS_$_NSCodableAttributeDescription",
    "OBJC_CLASS_$_NSCompositeAttributeDescription",
    "OBJC_CLASS_$_NSConstraintConflict",
    "OBJC_CLASS_$_NSCoreDataCoreSpotlightDelegate",
    "OBJC_CLASS_$_NSCustomMigrationStage",
    "OBJC_CLASS_$_NSDerivedAttributeDescription",
    "OBJC_CLASS_$_NSEntityMigrationPolicy",
    "OBJC_CLASS_$_NSExpressionDescription",
    "OBJC_CLASS_$_NSFetchedResultsController",
    "OBJC_CLASS_$_NSFetchIndexDescription",
    "OBJC_CLASS_$_NSFetchIndexElementDescription",
    "OBJC_CLASS_$_NSIncrementalStore",
    "OBJC_CLASS_$_NSIncrementalStoreNode",
    "OBJC_CLASS_$_NSKnownKeysDictionary",
    "OBJC_CLASS_$_NSKnownKeysMappingStrategy",
    "OBJC_CLASS_$_NSLightweightMigrationStage",
    "OBJC_CLASS_$_NSManagedImmutableObject",
    "OBJC_CLASS_$_NSManagedObjectModelReference",
    "OBJC_CLASS_$_NSMigrationManager",
    "OBJC_CLASS_$_NSMigrationStage",
    "OBJC_CLASS_$__NSPersistenceUtilities",
    "OBJC_CLASS_$_NSPersistentCloudKitContainer",
    "OBJC_CLASS_$_NSPersistentCloudKitContainerActivityVoucher",
    "OBJC_CLASS_$_NSPersistentCloudKitContainerEvent",
    "OBJC_CLASS_$_NSPersistentCloudKitContainerEventRequest",
    "OBJC_CLASS_$_NSPersistentCloudKitContainerEventResult",
    "OBJC_CLASS_$_NSPersistentCloudKitContainerOptions",
    "OBJC_CLASS_$_NSPersistentHistoryChange",
    "OBJC_CLASS_$_NSPersistentHistoryChangeRequest",
    "OBJC_CLASS_$_NSPersistentHistoryResult",
    "OBJC_CLASS_$_NSPersistentHistoryToken",
    "OBJC_CLASS_$_NSPersistentHistoryTransaction",
    "OBJC_CLASS_$_NSPersistentStoreAsynchronousResult",
    "OBJC_CLASS_$_NSQueryGenerationToken",
    "OBJC_CLASS_$_NSSaveChangesRequest",
    "OBJC_CLASS_$_NSSQLiteDatabaseStatistics",
    "OBJC_CLASS_$_NSSQLiteIndexStatistics",
    "OBJC_CLASS_$_NSSQLiteIndexStatisticsRequest",
    "OBJC_CLASS_$_NSSQLiteIndexStatisticsResult",
    "OBJC_CLASS_$_NSStagedMigrationManager",
    "OBJC_CLASS_$_NSXPCStore",
    "OBJC_CLASS_$_NSXPCStoreConnectionInfo",
    "OBJC_CLASS_$_NSXPCStoreServer",
    "OBJC_CLASS_$_NSXPCStoreServerConnectionContext",
    "OBJC_CLASS_$_NSXPCStoreServerRequestHandlingPolicy",
};

// Prints the file the CoreData image was loaded from, to tell which build ran.
static void printCoreDataImage(void) {
    Dl_info info;
    void *symbol = (void *) &NSStoreTypeKey;
    void *method = (void *) class_getMethodImplementation(NSClassFromString(@"NSManagedObjectModel"), @selector(entities));
    printf("CoreData image: %s (symbol %p, method %p)\n",
           dladdr(symbol, &info) && info.dli_fname ? info.dli_fname :
           (dladdr(method, &info) && info.dli_fname ? info.dli_fname : "unknown"), symbol, method);
}

int main(void) {
    printCoreDataImage();
    void *image = dlopen("/System/Library/Frameworks/CoreData.framework/CoreData", RTLD_LAZY);
    if (!image) {
        printf("FAIL: dlopen CoreData: %s\n", dlerror());
        return 1;
    }
    int missing = 0;
    for (unsigned i = 0; i < sizeof names / sizeof *names; i++) {
        const char *name = names[i];
        if (strncmp(name, "OBJC_CLASS_$_", 13) == 0) {
            Class cls = objc_getClass(name + 13);
            if (!cls || !object_getClass((id) cls)) {
                printf("FAIL: class %s\n", name + 13);
                missing++;
            }
        } else if (!dlsym(image, name)) {
            printf("FAIL: %s\n", name);
            missing++;
        }
    }
    if (missing == 0)
        printf("PASS: all %lu names resolve\n", (unsigned long) (sizeof names / sizeof *names));
    return missing;
}
