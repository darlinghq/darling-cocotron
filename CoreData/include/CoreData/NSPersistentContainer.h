#import <Foundation/Foundation.h>
#import <Foundation/NSLegacyIvarLayout.h>

@class NSManagedObjectContext, NSManagedObjectModel;
@class NSPersistentStoreCoordinator, NSPersistentStoreDescription;

@interface NSPersistentContainer : NSObject {
    NSString *_name;
    NSManagedObjectModel *_managedObjectModel;
    NSPersistentStoreCoordinator *_persistentStoreCoordinator;
    NS_EXTRA_IVARS_BEGIN(NSPersistentContainer)
    NSManagedObjectContext *_viewContext;
    NSArray *_persistentStoreDescriptions;
    NS_EXTRA_IVARS_END(NSPersistentContainer)
}

+ (NSURL *)defaultDirectoryURL;
+ (instancetype)persistentContainerWithName:(NSString *)name;
+ (instancetype)persistentContainerWithName:(NSString *)name managedObjectModel:(NSManagedObjectModel *)model;
- (instancetype)initWithName:(NSString *)name;
- (instancetype)initWithName:(NSString *)name managedObjectModel:(NSManagedObjectModel *)model;
@property(readonly, copy) NSString *name;
@property(readonly, retain) NSManagedObjectModel *managedObjectModel;
@property(readonly, retain) NSPersistentStoreCoordinator *persistentStoreCoordinator;
@property(readonly, retain) NSManagedObjectContext *viewContext;
@property(copy) NSArray *persistentStoreDescriptions;
#if __BLOCKS__
- (void)loadPersistentStoresWithCompletionHandler:(void (^)(NSPersistentStoreDescription *, NSError *))block;
#endif /* __BLOCKS__ */
- (NSManagedObjectContext *)newBackgroundContext;
#if __BLOCKS__
- (void)performBackgroundTask:(void (^)(NSManagedObjectContext *))block;
#endif /* __BLOCKS__ */

@end
