// SPDX-License-Identifier: MIT
// Constants of macOS CoreData that Darling lacked. INFERRED: the string values are the names of the constants (the
// documented notification and key constants have their own name as the value on macOS); the numbers are placeholders
// marked below. The names are the census of the cache clients (libfix/census/bylib/CoreData.txt).
#import <CoreData/NSCoreDataAdditions.h>

NSString *const NSAutomaticMigrationUseDocumentDestinationOption = @"NSAutomaticMigrationUseDocumentDestinationOption";
const NSUInteger _NSBackgroundThreadConfinementConcurrencyType = 3; // INFERRED value: the three public concurrency types are 0, 1 and 2
NSString *const NSCKRecordIDAttributeName = @"NSCKRecordIDAttributeName";
NSString *const NSCKRecordSystemFieldsAttributeName = @"NSCKRecordSystemFieldsAttributeName";
NSString *const NSCloudKitMirroringDelegateDidResetSyncNotificationName = @"NSCloudKitMirroringDelegateDidResetSyncNotificationName";
NSString *const NSCloudKitMirroringDelegateResetSyncReasonKey = @"NSCloudKitMirroringDelegateResetSyncReasonKey";
NSString *const NSCloudKitMirroringDelegateWillResetSyncNotificationName = @"NSCloudKitMirroringDelegateWillResetSyncNotificationName";
double NSCoreDataVersionNumber = 1522.1; // observed on macOS 26.1 (X24)
NSString *const NSEntityRenamingShouldRebaseKey = @"NSEntityRenamingShouldRebaseKey";
NSString *const NSIgnorePersistentStoreVersioningOption = @"NSIgnorePersistentStoreVersioningOption";
NSString *const NSManagedObjectContextDidSaveFromPersistentDocumentNotification = @"NSManagedObjectContextDidSaveFromPersistentDocumentNotification";
NSString *const _NSManagedObjectContextObjectsDidChangePrivateNotification = @"_NSObjectsChangedInManagingContextPrivateNotification"; // observed on macOS 26.1 (X24)
NSString *const NSManagedObjectContextWillSaveFromPersistentDocumentNotification = @"NSManagedObjectContextWillSaveFromPersistentDocumentNotification";
NSString *const NSPersistentCloudKitContainerActivityChangedNotificationName = @"NSPersistentCloudKitContainerActivityChangedNotificationName";
NSString *const NSPersistentCloudKitContainerEventChangedNotification = @"NSPersistentCloudKitContainerEventChangedNotification";
NSString *const NSPersistentCloudKitContainerEventUserInfoKey = @"NSPersistentCloudKitContainerEventUserInfoKey";
NSString *const NSPersistentHistoryAllowPartialHistoryMigration = @"NSPersistentHistoryAllowPartialHistoryMigration";
NSString *const NSPersistentHistoryTokenKey = @"NSPersistentHistoryTokenKey";
NSString *const NSPersistentHistoryTrackingEntitiesToExclude = @"NSPersistentHistoryTrackingEntitiesToExclude";
NSString *const NSPersistentHistoryTrackingEntitiesToInclude = @"NSPersistentHistoryTrackingEntitiesToInclude";
NSString *const NSPersistentHistoryTrackingKey = @"NSPersistentHistoryTrackingKey";
NSString *const NSPersistentHistoryUseContextObjectsForDeletes = @"NSPersistentHistoryUseContextObjectsForDeletes";
NSString *const NSPersistentStoreConnectionPoolMaxSizeKey = @"NSPersistentStoreConnectionPoolMaxSizeKey";
NSString *const NSPersistentStoreCoordinatorResourceBundlesForMigration = @"NSPersistentStoreCoordinatorResourceBundlesForMigration";
NSString *const NSPersistentStoreCoordinatorStoresWillChangeNotification = @"NSPersistentStoreCoordinatorStoresWillChangeNotification";
NSString *const NSPersistentStoreCoordinatorWillRemoveStoreNotification = @"NSPersistentStoreCoordinatorWillRemoveStoreNotification";
NSString *const NSPersistentStoreDidImportUbiquitousContentChangesNotification = @"NSPersistentStoreDidImportUbiquitousContentChangesNotification";
NSString *const NSPersistentStoreFileProtectionKey = @"NSPersistentStoreFileProtectionKey";
NSString *const NSPersistentStoreForceDestroyOption = @"NSPersistentStoreForceDestroyOption";
NSString *const NSPersistentStoreMirroringDelegateOptionKey = @"NSPersistentStoreMirroringDelegateOptionKey";
NSString *const NSPersistentStoreMirroringOptionsKey = @"NSPersistentStoreMirroringOptionsKey";
NSString *const NSPersistentStoreModelVersionChecksumKey = @"NSPersistentStoreModelVersionChecksumKey";
NSString *const NSPersistentStoreOrderKeyUpdateNotification = @"NSPersistentStoreOrderKeyUpdateNotification";
NSString *const NSPersistentStoreRemoteChangeNotification = @"NSPersistentStoreRemoteChangeNotification";
NSString *const NSPersistentStoreRemoteChangeNotificationOptionKey = @"NSPersistentStoreRemoteChangeNotificationOptionKey";
NSString *const NSPersistentStoreRemoteChangeNotificationPostOptionKey = @"NSPersistentStoreRemoteChangeNotificationOptionKey"; // observed on macOS 26.1 (X24)
NSString *const NSPersistentStoreServiceConfigurationOptionKey = @"NSPersistentStoreServiceConfigurationOptionKey";
NSString *const NSPersistentStoreStagedMigrationManagerOptionKey = @"NSPersistentStoreStagedMigrationManagerOptionKey";
NSString *const NSPersistentStoreTrackIndexUseOptionKey = @"NSPersistentStoreTrackIndexUseOptionKey";
NSString *const NSPersistentStoreUbiquitousContainerIdentifierKey = @"NSPersistentStoreUbiquitousContainerIdentifierKey";
NSString *const NSPersistentStoreUbiquitousContentNameKey = @"NSPersistentStoreUbiquitousContentNameKey";
NSString *const NSPersistentStoreUbiquitousContentURLKey = @"NSPersistentStoreUbiquitousContentURLKey";
NSString *const NSPersistentStoreUnlinkDestroyOption = @"NSPersistentStoreUnlinkDestroyOption";
NSString *const NSPersistentStoreURLKey = @"NSPersistentStoreURLKey";
NSString *const NSRemotePersistentStoreDidChangeNotification = @"NSRemotePersistentStoreDidChangeNotification";
NSString *const NSSQLiteAnalyzeOption = @"NSSQLiteAnalyzeOption";
NSString *const NSSQLiteErrorDomain = @"NSSQLiteErrorDomain";
NSString *const NSSQLitePersistWALOption = @"NSSQLitePersistWALOption";
NSString *const NSSQLiteSEEKeychainItemOption = @"NSSQLiteSEEKeychainItemOption";
NSString *const NSStoreModelVersionIdentifiersKey = @"NSStoreModelVersionIdentifiersKey";
NSString *const _NSTriggerModifiedObjectIDsKey = @"_NSTriggerModifiedObjectIDsKey";
NSString *const _NSTriggerModifiedObjectsKey = @"_NSTriggerModifiedObjectsKey";
NSString *const NSXPCStoreAnonymousListenerKey = @"NSXPCStoreAnonymousListenerKey";
NSString *const NSXPCStoreDaemonizeKey = @"NSXPCStoreDaemonizeKey";
NSString *const NSXPCStoreEntitlementNamesKey = @"NSXPCStoreEntitlementNamesKey";
NSString *const NSXPCStorePostUpdateNotificationsKey = @"NSXPCStorePostUpdateNotificationsKey";
NSString *const NSXPCStoreServerEndpointFactoryKey = @"NSXPCStoreServerEndpointFactoryKey";
NSString *const NSXPCStoreServiceNameKey = @"NSXPCStoreServiceNameKey";
NSString *const NSXPCStoreSkipModelCheckKey = @"NSXPCStoreSkipModelCheckKey";
NSString *const NSXPCStoreType = @"NSXPCStore"; // observed on macOS 26.1 (X24)
