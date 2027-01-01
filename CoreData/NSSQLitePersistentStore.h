#import <CoreData/NSAtomicStore.h>
#include <sqlite3.h>

@class DarlingSQLSchema;

@class NSAttributeDescription;

// Runs the value transformer of a transformable attribute; nil if it refuses.
id DarlingTransform(NSAttributeDescription *attribute, id value, BOOL toData);

@interface NSSQLitePersistentStore : NSAtomicStore {
    sqlite3 *_database;
    BOOL _transformerRefused; // while saving
    DarlingSQLSchema *_schema;
    NSMutableArray *_loadedNodes; // those with values, the ones read longest ago first
    BOOL _takesSQLFetches;
    NSArray *_fetchTests; // the string predicates of the fetch that runs // the database has the layout of _schema
    NSData *_modelDescription; // what stores of the earlier layout were written with
    NSData *_oldModelDescription; // as written while a relationship was not optional by default
    NSArray *_selectedEntities;
    int _dataVersion; // changes when another connection has written
    NSDictionary *_openedMetadata; // the metadata as last read or written
    BOOL _metadataChanged;
    NSMutableDictionary *_numbers; // root table -> the last primary key reserved and not yet used
}
+ (BOOL)_replacePersistentStoreAtURL:(NSURL *)destinationURL
                  destinationOptions:(NSDictionary *)destinationOptions
          withPersistentStoreFromURL:(NSURL *)sourceURL
                       sourceOptions:(NSDictionary *)sourceOptions
                               error:(NSError **)error;
- (BOOL)_replaceDatabaseFromURL:(NSURL *)sourceURL
                  sourceOptions:(NSDictionary *)sourceOptions
                          error:(NSError **)error;
- (BOOL)_commitInserted:(NSSet *)inserted updated:(NSSet *)updated deleted:(NSSet *)deleted error:(NSError **)error;
- (long long)_versionForObjectID:(NSManagedObjectID *)objectID;
- (void)_reserveReferenceObjectsForObjects:(NSArray *)objects;
@end
