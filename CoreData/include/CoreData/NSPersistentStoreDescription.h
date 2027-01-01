#import <Foundation/Foundation.h>
#import <Foundation/NSLegacyIvarLayout.h>

@interface NSPersistentStoreDescription : NSObject <NSCopying> {
    NSURL *_URL;
    NSString *_type;
    NSString *_configuration;
    NS_EXTRA_IVARS_BEGIN(NSPersistentStoreDescription)
    NSMutableDictionary *_options;
    BOOL _shouldAddStoreAsynchronously;
    NS_EXTRA_IVARS_END(NSPersistentStoreDescription)
}

+ (instancetype)persistentStoreDescriptionWithURL:(NSURL *)URL;
- (instancetype)initWithURL:(NSURL *)URL;
@property(copy) NSURL *URL;
@property(copy) NSString *type;
@property(copy) NSString *configuration;
@property(getter=isReadOnly) BOOL readOnly;
@property BOOL shouldAddStoreAsynchronously;
@property NSTimeInterval timeout;
@property BOOL shouldMigrateStoreAutomatically;
@property BOOL shouldInferMappingModelAutomatically;
@property(readonly, copy) NSDictionary *options;
@property(readonly, copy) NSDictionary *sqlitePragmas;
- (void)setOption:(NSObject *)option forKey:(NSString *)key;
- (void)setValue:(NSObject *)value forPragmaNamed:(NSString *)name;

@end
