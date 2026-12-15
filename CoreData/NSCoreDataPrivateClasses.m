// SPDX-License-Identifier: MIT
// Classes macOS CoreData has and Darling lacked that have no public header: the CloudKit mirroring, XPC store and
// SQLite statistics machinery and some private helpers. They exist so that code naming them links and loads; they hold
// no behaviour, and what asks them for work gets nil, 0 or NO. The superclasses are INFERRED from the class names.
#import <CoreData/CoreData.h>
#import <CoreData/NSCoreDataAdditions.h>

@interface NSCloudKitMirroringRequest : NSPersistentStoreRequest
@end
@implementation NSCloudKitMirroringRequest
@end

@interface NSCloudKitMirroringResult : NSPersistentStoreResult
@end
@implementation NSCloudKitMirroringResult
@end

@interface NSCachingFetchRequest : NSFetchRequest
@end
@implementation NSCachingFetchRequest
@end

@interface NSCloudKitMirroringDelegate : NSObject
@end
@implementation NSCloudKitMirroringDelegate
@end

@interface NSCloudKitMirroringDelegateOptions : NSObject
@end
@implementation NSCloudKitMirroringDelegateOptions
@end

@interface NSCloudKitMirroringDelegateSerializationRequest : NSCloudKitMirroringRequest
@end
@implementation NSCloudKitMirroringDelegateSerializationRequest
@end

@interface NSCloudKitMirroringDelegateSerializationRequestResult : NSCloudKitMirroringResult
@end
@implementation NSCloudKitMirroringDelegateSerializationRequestResult
@end

@interface NSCloudKitMirroringExportProgressRequest : NSCloudKitMirroringRequest
@end
@implementation NSCloudKitMirroringExportProgressRequest
@end

@interface NSCloudKitMirroringExportProgressResult : NSCloudKitMirroringResult
@end
@implementation NSCloudKitMirroringExportProgressResult
@end

@interface NSCloudKitMirroringExportRequest : NSCloudKitMirroringRequest
@end
@implementation NSCloudKitMirroringExportRequest
@end

@interface NSCloudKitMirroringFetchRecordsRequest : NSCloudKitMirroringRequest
@end
@implementation NSCloudKitMirroringFetchRecordsRequest
@end

@interface NSCloudKitMirroringFetchRecordsResult : NSCloudKitMirroringResult
@end
@implementation NSCloudKitMirroringFetchRecordsResult
@end

@interface NSCloudKitMirroringImportRequest : NSCloudKitMirroringRequest
@end
@implementation NSCloudKitMirroringImportRequest
@end

@interface NSCloudKitMirroringInitializeSchemaRequest : NSCloudKitMirroringRequest
@end
@implementation NSCloudKitMirroringInitializeSchemaRequest
@end

@interface NSCloudKitMirroringRequestOptions : NSObject
@end
@implementation NSCloudKitMirroringRequestOptions
@end

@interface NSCloudKitMirroringResetMetadataRequest : NSCloudKitMirroringRequest
@end
@implementation NSCloudKitMirroringResetMetadataRequest
@end

@interface NSCloudKitMirroringResetZoneRequest : NSCloudKitMirroringRequest
@end
@implementation NSCloudKitMirroringResetZoneRequest
@end

@interface NSCodableAttributeDescription : NSAttributeDescription
@end
@implementation NSCodableAttributeDescription
@end

@interface NSKnownKeysDictionary : NSObject
@end
@implementation NSKnownKeysDictionary
@end

@interface NSKnownKeysMappingStrategy : NSObject
@end
@implementation NSKnownKeysMappingStrategy
@end

@interface NSManagedImmutableObject : NSManagedObject
@end
@implementation NSManagedImmutableObject
@end

@interface _NSPersistenceUtilities : NSObject
@end
@implementation _NSPersistenceUtilities
@end

@interface NSPersistentCloudKitContainerActivityVoucher : NSObject
@end
@implementation NSPersistentCloudKitContainerActivityVoucher
@end

@interface NSSQLiteDatabaseStatistics : NSObject
@end
@implementation NSSQLiteDatabaseStatistics
@end

@interface NSSQLiteIndexStatistics : NSObject
@end
@implementation NSSQLiteIndexStatistics
@end

@interface NSSQLiteIndexStatisticsRequest : NSPersistentStoreRequest
@end
@implementation NSSQLiteIndexStatisticsRequest
@end

@interface NSSQLiteIndexStatisticsResult : NSPersistentStoreResult
@end
@implementation NSSQLiteIndexStatisticsResult
@end

@interface NSXPCStore : NSIncrementalStore
@end
@implementation NSXPCStore
@end

@interface NSXPCStoreConnectionInfo : NSObject
@end
@implementation NSXPCStoreConnectionInfo
@end

@interface NSXPCStoreServer : NSObject
@end
@implementation NSXPCStoreServer
@end

@interface NSXPCStoreServerConnectionContext : NSObject
@end
@implementation NSXPCStoreServerConnectionContext
@end

@interface NSXPCStoreServerRequestHandlingPolicy : NSObject
@end
@implementation NSXPCStoreServerRequestHandlingPolicy
@end
