/*
 * Copyright (C) 2026 Lubos Dolezel
 */
#import <CoreData/CoreData.h>
#import "NSSQLitePersistentStore.h"
#import "NSSQLiteSchema.h"

BOOL DarlingStoreError(NSError **error, NSInteger code);
NSString *DarlingColumnString(sqlite3_stmt *statement, int column);
int DarlingBindString(sqlite3_stmt *statement, int column, NSString *string);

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
- (NSMutableDictionary *)_rowsToReadAfterSaving:(NSArray *)objects;
- (NSDictionary *)_readRowsAfterSaving:(NSMutableDictionary *)rows written:(NSDictionary *)written
                                 error:(NSError **)error;
- (void)_installNodes:(NSDictionary *)nodes ofRows:(NSDictionary *)rows;
- (BOOL)_createTables;
// values: property name -> value of an attribute, NSManagedObjectID of a to-one destination, or a set of them.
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
