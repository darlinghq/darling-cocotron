/*
 * Copyright (C) 2026 Lubos Dolezel
 */
#import <CoreData/CoreData.h>
#import "NSSQLitePersistentStore.h"
#import "NSSQLiteSchema.h"

BOOL DarlingStoreError(NSError **error, NSInteger code);
NSString *DarlingColumnString(sqlite3_stmt *statement, int column);
int DarlingBindString(sqlite3_stmt *statement, int column, NSString *string);

#import <CoreData/NSAtomicStoreCacheNode.h>

// Rows whose values the store keeps, and how many following rows are read along with one that is asked for.
enum { DarlingLoadedRows = 20000, DarlingReadAhead = 32 };

// The node of a row of a SQLite store: it reads its values when they are asked for, and may forget them again.
@interface DarlingSQLNode : NSAtomicStoreCacheNode {
  @public
    NSSQLitePersistentStore *_store; // not retained
    BOOL _loaded;
}
- initWithObjectID:(NSManagedObjectID *)objectID store:(NSSQLitePersistentStore *)store;
- (void)_unload;
- (void)_leaveStore;
@end

@interface NSPropertyDescription (DarlingOptionalDefault)
- (BOOL) _optionalWasSet;
@end

@interface NSSQLitePersistentStore (DarlingStore)
- (BOOL)_execute:(const char *)sql;
- (sqlite3_stmt *)_prepare:(const char *)sql;
- (BOOL)_run:(NSString *)sql;
- (long long)_integer:(NSString *)sql otherwise:(long long)value;
- (BOOL)_hasUnsavedMetadata;
@end

// The rows of the tables macOS's layout has.
@interface NSSQLitePersistentStore (DarlingRows)
- (NSDictionary *)_readNodes:(NSError **)error;
- (void)_loadNodes:(NSArray *)nodes;
- (void)_unloadAll;
- (BOOL)_savingMayChangeAnyRow:(NSArray *)objects;
- (void)_addRowsChangedBy:(NSManagedObject *)object values:(NSDictionary *)values to:(NSMutableDictionary *)rows;
- (void)_updateNodesOfRows:(NSDictionary *)rows inserted:(NSSet *)inserted deleted:(NSSet *)deleted;
- (BOOL)_createTables;
// values: property name -> value of an attribute, NSManagedObjectID of a to-one destination, or a set of them.
- (NSData *)_dataOfExternalColumn:(const unsigned char *)bytes length:(int)length;
- (BOOL)_writeRow:(DarlingSQLEntity *)entity number:(long long)number version:(long long)version
           values:(NSDictionary *)values keys:(NSArray *)keys inserted:(BOOL)inserted
         newFiles:(NSMutableArray *)newFiles oldFiles:(NSMutableArray *)oldFiles conflicts:(const char *)conflicts;
- (BOOL)_writeRelations:(DarlingSQLEntity *)entity number:(long long)number values:(NSDictionary *)values keys:(NSArray *)keys;
- (BOOL)_deleteRow:(DarlingSQLEntity *)entity number:(long long)number version:(long long)version
          oldFiles:(NSMutableArray *)oldFiles;
- (long long)_reserve:(long long)count numbersOf:(DarlingSQLEntity *)root;
@end

// Stores of the layout Darling had before.
@interface NSSQLitePersistentStore (DarlingLegacy)
- (BOOL)_describeModel:(NSError **)error;
- (NSDictionary *)_readLegacyNodes:(NSError **)error;
@end
