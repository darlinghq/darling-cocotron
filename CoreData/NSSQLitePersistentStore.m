#import "NSSQLitePersistentStore-Private.h"
#import "NSSQLiteFetch.h"
#import "NSOrderedRelationship.h"
#import "NSManagedObjectContext-Private.h"
#import "NSManagedObjectID-Private.h"
#import "NSManagedObject-Private.h"
#import "NSEntityDescription-Private.h"
#import <CoreData/NSMergePolicy.h>
#import <CoreData/CoreDataErrors.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// The store's database has the tables macOS makes (NSSQLiteSchema.m), as applications use it with SQL of their own.
// What Darling cannot reproduce is how macOS computes entity version hashes: a store Darling creates has Darling's
// hashes, and macOS takes it for one of another model.

// Marks the metadata of a store whose version hashes are Darling's, and so can be compared.
static NSString *const darlingStoreKey = @"_DarlingStore";

BOOL DarlingStoreError(NSError **error, NSInteger code) {
    if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:nil];
    return NO;
}

NSString *DarlingColumnString(sqlite3_stmt *statement, int column) {
    const void *bytes = sqlite3_column_blob(statement, column);
    int length = sqlite3_column_bytes(statement, column);
    if (!bytes && length) return nil;
    return [[[NSString alloc] initWithBytes:(bytes ? bytes : "") length:length encoding:NSUTF8StringEncoding] autorelease];
}

int DarlingBindString(sqlite3_stmt *statement, int column, NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    if (!data || [data length] > INT_MAX) return SQLITE_MISMATCH;
    return sqlite3_bind_text(statement, column, [data length] ? [data bytes] : "", (int)[data length], SQLITE_TRANSIENT);
}

// Z_METADATA: the metadata as a property list, and the store's UUID.
static NSDictionary *readMetadata(sqlite3 *database) {
    sqlite3_stmt *statement = NULL;
    NSDictionary *metadata = nil;
    if (sqlite3_prepare_v2(database, "SELECT Z_UUID,Z_PLIST FROM Z_METADATA", -1, &statement, NULL) == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW) {
        NSString *uuid = DarlingColumnString(statement, 0);
        NSData *data = [NSData dataWithBytes:sqlite3_column_blob(statement, 1) length:sqlite3_column_bytes(statement, 1)];
        NSDictionary *plist = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
        if ([plist isKindOfClass:[NSDictionary class]] && [uuid length]) {
            NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:plist];
            [result setObject:NSSQLiteStoreType forKey:NSStoreTypeKey];
            [result setObject:uuid forKey:NSStoreUUIDKey];
            metadata = result;
        }
    }
    sqlite3_finalize(statement);
    return metadata;
}

// Writes what differs between the metadata as it was and as it is wanted, and keeps everything else the database has;
// inside the caller's transaction.
static BOOL writeMetadata(sqlite3 *database, NSDictionary *was, NSDictionary *wanted) {
    NSDictionary *stored = readMetadata(database);
    if (!stored) return NO;
    NSMutableDictionary *plist = [NSMutableDictionary dictionaryWithDictionary:stored];
    for (NSString *key in was)
        if (![wanted objectForKey:key]) [plist removeObjectForKey:key];
    for (NSString *key in wanted)
        if (![[wanted objectForKey:key] isEqual:[was objectForKey:key]]) [plist setObject:[wanted objectForKey:key] forKey:key];
    [plist setObject:NSSQLiteStoreType forKey:NSStoreTypeKey];
    [plist removeObjectForKey:NSStoreUUIDKey];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    sqlite3_stmt *statement = NULL;
    BOOL success = data && sqlite3_prepare_v2(database, "UPDATE Z_METADATA SET Z_PLIST=?", -1, &statement, NULL) == SQLITE_OK &&
        sqlite3_bind_blob(statement, 1, [data bytes], (int)[data length], SQLITE_TRANSIENT) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
    sqlite3_finalize(statement);
    return success;
}

// The metadata a store of the earlier layout keeps.
static NSDictionary *legacyMetadata(sqlite3 *database) {
    NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
    sqlite3_stmt *statement = NULL;
    if (sqlite3_prepare_v2(database, "SELECT plist FROM darling_user_metadata", -1, &statement, NULL) == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW) {
        NSData *data = [NSData dataWithBytes:sqlite3_column_blob(statement, 0) length:sqlite3_column_bytes(statement, 0)];
        NSDictionary *user = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
        if ([user isKindOfClass:[NSDictionary class]]) [metadata addEntriesFromDictionary:user];
    }
    sqlite3_finalize(statement);
    statement = NULL;
    NSMutableDictionary *hashes = [NSMutableDictionary dictionary];
    if (sqlite3_prepare_v2(database, "SELECT entity,hash FROM darling_version_hashes", -1, &statement, NULL) == SQLITE_OK) {
        while (sqlite3_step(statement) == SQLITE_ROW) {
            NSString *entity = DarlingColumnString(statement, 0);
            if (entity)
                [hashes setObject:[NSData dataWithBytes:sqlite3_column_blob(statement, 1) length:sqlite3_column_bytes(statement, 1)] forKey:entity];
        }
        [metadata setObject:hashes forKey:NSStoreModelVersionHashesKey];
    }
    sqlite3_finalize(statement);
    statement = NULL;
    if (sqlite3_prepare_v2(database, "SELECT uuid FROM darling_metadata", -1, &statement, NULL) == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW) {
        NSString *uuid = DarlingColumnString(statement, 0);
        if (uuid) [metadata setObject:uuid forKey:NSStoreUUIDKey];
    }
    sqlite3_finalize(statement);
    [metadata setObject:NSSQLiteStoreType forKey:NSStoreTypeKey];
    return metadata;
}

static const char *immutableURI(const char *path) {
    NSString *file = [NSString stringWithUTF8String:path];
    return [[[[NSURL fileURLWithPath:file] absoluteString] stringByAppendingString:@"?immutable=1"] UTF8String];
}

static const char *recoveryTemplate(void) {
    return [[NSTemporaryDirectory() stringByAppendingPathComponent:@"coredata-recover-XXXXXX"] fileSystemRepresentation];
}

// Whether the file at name (a path, or a URI) is a store: the format when it is.
// emptyFormat is a database with no tables (also a file of no bytes): macOS makes a new store of it.
enum { macFormat = 1, legacyFormat, emptyFormat };

// SQLITE_ERROR: a database, but no store.
static int readStoreFormat(const char *name, int flags, int *format) {
    sqlite3 *database = NULL;
    sqlite3_stmt *statement = NULL;
    int status = sqlite3_open_v2(name, &database, flags | SQLITE_OPEN_FULLMUTEX, NULL);
    if (status == SQLITE_OK) {
        sqlite3_busy_timeout(database, 5000);
        status = sqlite3_prepare_v2(database, "SELECT Z_UUID,Z_PLIST,Z_ENT,Z_NAME,Z_MAX FROM Z_METADATA,Z_PRIMARYKEY", -1, &statement, NULL);
        if (status == SQLITE_OK)
            *format = macFormat;
        else if (status == SQLITE_ERROR) {
            status = sqlite3_prepare_v2(database, "SELECT format FROM darling_metadata", -1, &statement, NULL);
            if (status == SQLITE_OK) {
                status = sqlite3_step(statement);
                if (status == SQLITE_ROW) {
                    const char *text = (const char *)sqlite3_column_text(statement, 0);
                    status = text && strcmp(text, "DarlingCoreData") == 0 ? SQLITE_OK : SQLITE_ERROR;
                    *format = legacyFormat;
                } else if (status == SQLITE_DONE)
                    status = SQLITE_ERROR;
            } else if (status == SQLITE_ERROR) {
                sqlite3_finalize(statement);
                statement = NULL;
                int any = sqlite3_prepare_v2(database, "SELECT 1 FROM sqlite_master LIMIT 1", -1, &statement, NULL);
                if (any == SQLITE_OK)
                    any = sqlite3_step(statement);
                if (any == SQLITE_DONE) {
                    status = SQLITE_OK;
                    *format = emptyFormat;
                } else if (any != SQLITE_ROW)
                    status = any;
            }
        }
    }
    sqlite3_finalize(statement);
    sqlite3_close(database);
    return status;
}

static BOOL copyFile(const char *from, const char *to) {
    int source = open(from, O_RDONLY);
    int copy = source < 0 ? -1 : open(to, O_WRONLY | O_CREAT | O_EXCL, 0600);
    char buffer[65536];
    ssize_t length = -1;
    while (copy >= 0 && (length = read(source, buffer, sizeof(buffer))) > 0 && write(copy, buffer, length) == length)
        ;
    if (source >= 0)
        close(source);
    return copy >= 0 && close(copy) == 0 && length == 0;
}

// The format after SQLite has rolled the journal back into a private copy; the original is only read.
static int recoveredStoreFormat(const char *path, const char *journal, int *format) {
    char directory[PATH_MAX], copy[PATH_MAX], copiedJournal[PATH_MAX];
    if (snprintf(directory, sizeof(directory), "%s", recoveryTemplate()) >= (int)sizeof(directory) || !mkdtemp(directory))
        return SQLITE_CANTOPEN;
    snprintf(copy, sizeof(copy), "%s/store", directory);
    snprintf(copiedJournal, sizeof(copiedJournal), "%s/store-journal", directory);
    // the journal first: if another process recovers meanwhile, applying it to the recovered file changes nothing
    int status = copyFile(journal, copiedJournal) && copyFile(path, copy) && access(journal, F_OK) == 0
        ? readStoreFormat(copy, SQLITE_OPEN_READWRITE, format) : SQLITE_CANTOPEN;
    unlink(copy);
    unlink(copiedJournal);
    rmdir(directory);
    return status;
}

// SQLITE_OK for a store, the only file that may be opened read-write: another program's journal or log would be
// applied to it on open or close. SQLITE_ERROR only when the file is surely not ours; apps delete a store for that.
static int storeFormatStatus(const char *fileSystemPath, int *format) {
    // SQLite names the journal and log after the file a link points to
    char resolved[PATH_MAX], journal[PATH_MAX], log[PATH_MAX];
    const char *path = realpath(fileSystemPath, resolved) ? resolved : fileSystemPath;
    snprintf(journal, sizeof(journal), "%s-journal", path);
    snprintf(log, sizeof(log), "%s-wal", path);
    BOOL journaled = access(journal, F_OK) == 0;
    // without either the file is the whole database, and reading it as immutable leaves no -wal or -shm behind
    if (!journaled && access(log, F_OK) != 0)
        return readStoreFormat(immutableURI(path), SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, format);
    struct stat file;
    // a store another process is only now creating
    if (journaled && stat(path, &file) == 0 && file.st_size == 0)
        return SQLITE_BUSY;
    int status = readStoreFormat(path, SQLITE_OPEN_READONLY, format);
    if (status == SQLITE_OK || status == SQLITE_ERROR)
        return status;
    // a hot journal or a lock stops an ordinary look; the file by itself may still name its owner
    if (readStoreFormat(immutableURI(path), SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, format) == SQLITE_OK && *format != emptyFormat)
        return SQLITE_OK;
    // half written by an interrupted commit: only the recovered state tells
    return journaled && status == SQLITE_READONLY ? recoveredStoreFormat(path, journal, format) : status;
}

@implementation NSSQLitePersistentStore

+ (NSDictionary *)metadataForPersistentStoreWithURL:(NSURL *)url error:(NSError **)error {
    sqlite3 *database = NULL;
    NSDictionary *metadata = nil;
    int format = 0;
    if ([url isFileURL] && storeFormatStatus([[url path] fileSystemRepresentation], &format) == SQLITE_OK &&
        format != emptyFormat && sqlite3_open_v2([[url path] fileSystemRepresentation], &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(database, 5000);
        metadata = format == macFormat ? readMetadata(database) : legacyMetadata(database);
    }
    sqlite3_close(database);
    if (!metadata) DarlingStoreError(error, NSPersistentStoreOpenError);
    return metadata;
}

+ (BOOL)setMetadata:(NSDictionary *)metadata forPersistentStoreWithURL:(NSURL *)url error:(NSError **)error {
    sqlite3 *database = NULL;
    int format = 0;
    if (![url isFileURL] || storeFormatStatus([[url path] fileSystemRepresentation], &format) != SQLITE_OK || format == emptyFormat)
        return DarlingStoreError(error, NSPersistentStoreOperationError);
    BOOL success = sqlite3_open_v2([[url path] fileSystemRepresentation], &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, NULL) == SQLITE_OK &&
        sqlite3_busy_timeout(database, 5000) == SQLITE_OK &&
        sqlite3_exec(database, "BEGIN IMMEDIATE", NULL, NULL, NULL) == SQLITE_OK;
    if (success && format == macFormat)
        success = writeMetadata(database, readMetadata(database), metadata);
    else if (success) {
        NSMutableDictionary *user = [NSMutableDictionary dictionaryWithDictionary:metadata];
        [user removeObjectsForKeys:[NSArray arrayWithObjects:NSStoreTypeKey, NSStoreUUIDKey, NSStoreModelVersionHashesKey, nil]];
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:user format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        sqlite3_stmt *statement = NULL;
        success = data && sqlite3_exec(database, "CREATE TABLE IF NOT EXISTS darling_user_metadata(plist BLOB NOT NULL); DELETE FROM darling_user_metadata", NULL, NULL, NULL) == SQLITE_OK &&
            sqlite3_prepare_v2(database, "INSERT INTO darling_user_metadata VALUES(?)", -1, &statement, NULL) == SQLITE_OK &&
            sqlite3_bind_blob(statement, 1, [data bytes], (int)[data length], SQLITE_TRANSIENT) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
        sqlite3_finalize(statement);
    }
    success = success && sqlite3_exec(database, "COMMIT", NULL, NULL, NULL) == SQLITE_OK;
    if (!success && database) sqlite3_exec(database, "ROLLBACK", NULL, NULL, NULL);
    sqlite3_close(database);
    return success ? YES : DarlingStoreError(error, NSPersistentStoreOperationError);
}

static BOOL openAndValidateSQLiteSource(const char *srcPath, sqlite3 **outDb, NSError **error) {
    sqlite3 *db = NULL;
    if (sqlite3_open_v2(srcPath, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, NULL) != SQLITE_OK) {
        if (db) sqlite3_close(db);
        return DarlingStoreError(error, NSPersistentStoreOpenError);
    }
    sqlite3_busy_timeout(db, 5000);
    sqlite3_stmt *stmt = NULL;
    int prepRc = sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_master LIMIT 1", -1, &stmt, NULL);
    int stepRc = (prepRc == SQLITE_OK) ? sqlite3_step(stmt) : prepRc;
    sqlite3_finalize(stmt);
    if (prepRc != SQLITE_OK || (stepRc != SQLITE_ROW && stepRc != SQLITE_DONE)) {
        sqlite3_close(db);
        return DarlingStoreError(error, NSPersistentStoreOpenError);
    }
    *outDb = db;
    return YES;
}

static BOOL performSQLiteBackup(sqlite3 *srcDb, sqlite3 *dstDb) {
    sqlite3_backup *backup = sqlite3_backup_init(dstDb, "main", srcDb, "main");
    if (!backup) return NO;
    int rc = SQLITE_OK;
    int retries = 0;
    do {
        rc = sqlite3_backup_step(backup, -1);
        if (rc == SQLITE_BUSY || rc == SQLITE_LOCKED) {
            if (++retries > 200) break;
            sqlite3_sleep(25);
        }
    } while (rc == SQLITE_OK || rc == SQLITE_BUSY || rc == SQLITE_LOCKED);
    int finishRc = sqlite3_backup_finish(backup);
    return rc == SQLITE_DONE && finishRc == SQLITE_OK;
}

static BOOL unlinkSQLiteSidecars(const char *basePath, BOOL ignoreErrors) {
    static const char *const suffixes[3] = { "-wal", "-shm", "-journal" };
    size_t baseLen = strlen(basePath);
    size_t cap = baseLen + sizeof("-journal");
    char *sidecar = (char *)malloc(cap);
    if (!sidecar) return ignoreErrors;
    BOOL ok = YES;
    for (int i = 0; i < 3; i++) {
        snprintf(sidecar, cap, "%s%s", basePath, suffixes[i]);
        if (unlink(sidecar) != 0 && errno != ENOENT && !ignoreErrors)
            ok = NO;
    }
    free(sidecar);
    return ok;
}

static BOOL fsyncFilePath(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return NO;
    BOOL ok = (fsync(fd) == 0);
    if (close(fd) != 0) ok = NO;
    return ok;
}

static BOOL resolveDestinationPath(const char *dstPath, char **outOwned, const char **outPath) {
    *outOwned = NULL;
    *outPath = dstPath;
    struct stat lst;
    if (lstat(dstPath, &lst) == 0 && S_ISLNK(lst.st_mode)) {
        char *resolved = realpath(dstPath, NULL);
        if (!resolved) return NO;
        *outOwned = resolved;
        *outPath = resolved;
    }
    return YES;
}

+ (BOOL)_replacePersistentStoreAtURL:(NSURL *)destinationURL
                  destinationOptions:(NSDictionary *)destinationOptions
          withPersistentStoreFromURL:(NSURL *)sourceURL
                       sourceOptions:(NSDictionary *)sourceOptions
                               error:(NSError **)error {
    (void)sourceOptions;
    if ([[destinationOptions objectForKey:NSReadOnlyPersistentStoreOption] boolValue])
        return DarlingStoreError(error, NSPersistentStoreOperationError);

    const char *srcPath = [[sourceURL path] fileSystemRepresentation];
    const char *rawDstPath = [[destinationURL path] fileSystemRepresentation];
    if (!srcPath || !rawDstPath) return DarlingStoreError(error, NSPersistentStoreOperationError);

    struct stat srcSt;
    if (stat(srcPath, &srcSt) != 0 || !S_ISREG(srcSt.st_mode) || srcSt.st_size == 0)
        return DarlingStoreError(error, NSPersistentStoreOpenError);

    char *resolvedDst = NULL;
    const char *dstPath = NULL;
    if (!resolveDestinationPath(rawDstPath, &resolvedDst, &dstPath))
        return DarlingStoreError(error, NSPersistentStoreOperationError);

    struct stat dstSt;
    BOOL dstExists = (stat(dstPath, &dstSt) == 0);
    if (dstExists && !S_ISREG(dstSt.st_mode)) {
        free(resolvedDst);
        return DarlingStoreError(error, NSPersistentStoreOperationError);
    }

    sqlite3 *srcDb = NULL;
    if (!openAndValidateSQLiteSource(srcPath, &srcDb, error)) {
        free(resolvedDst);
        return NO;
    }

    if (dstExists && srcSt.st_dev == dstSt.st_dev && srcSt.st_ino == dstSt.st_ino) {
        sqlite3_close(srcDb);
        free(resolvedDst);
        return YES;
    }

    size_t dstLen = strlen(dstPath);
    size_t tmpCap = dstLen + sizeof(".rplXXXXXX");
    char *tmpPath = (char *)malloc(tmpCap);
    if (!tmpPath) {
        sqlite3_close(srcDb);
        free(resolvedDst);
        return DarlingStoreError(error, NSPersistentStoreOperationError);
    }
    snprintf(tmpPath, tmpCap, "%s.rplXXXXXX", dstPath);

    int tmpFd = mkstemp(tmpPath);
    if (tmpFd < 0) {
        free(tmpPath);
        sqlite3_close(srcDb);
        free(resolvedDst);
        return DarlingStoreError(error, NSPersistentStoreOperationError);
    }
    close(tmpFd);

    sqlite3 *dstDb = NULL;
    BOOL ok = (sqlite3_open_v2(tmpPath, &dstDb, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, NULL) == SQLITE_OK);
    if (ok) {
        sqlite3_busy_timeout(dstDb, 5000);
        ok = performSQLiteBackup(srcDb, dstDb);
    }
    if (dstDb && sqlite3_close(dstDb) != SQLITE_OK) ok = NO;
    sqlite3_close(srcDb);

    if (ok) ok = fsyncFilePath(tmpPath);
    if (ok && dstExists && chmod(tmpPath, dstSt.st_mode & 0777) != 0) ok = NO;

    if (ok && rename(tmpPath, dstPath) == 0) {
        unlinkSQLiteSidecars(tmpPath, YES);
        BOOL sidecarsOk = unlinkSQLiteSidecars(dstPath, NO);
        free(tmpPath);
        free(resolvedDst);
        return sidecarsOk ? YES : DarlingStoreError(error, NSPersistentStoreOperationError);
    }

    unlinkSQLiteSidecars(tmpPath, YES);
    unlink(tmpPath);
    free(tmpPath);
    free(resolvedDst);
    return DarlingStoreError(error, NSPersistentStoreOperationError);
}

- (BOOL)_execute:(const char *)sql {
    return sqlite3_exec(_database, sql, NULL, NULL, NULL) == SQLITE_OK;
}

- (BOOL)_run:(NSString *)sql {
    return [self _execute:[sql UTF8String]];
}

- (sqlite3_stmt *)_prepare:(const char *)sql {
    sqlite3_stmt *statement = NULL;
    if (sqlite3_prepare_v2(_database, sql, -1, &statement, NULL) != SQLITE_OK) {
        sqlite3_finalize(statement);
        return NULL;
    }
    return statement;
}

- (long long)_integer:(NSString *)sql otherwise:(long long)value {
    sqlite3_stmt *statement = [self _prepare:[sql UTF8String]];
    if (statement && sqlite3_step(statement) == SQLITE_ROW)
        value = sqlite3_column_int64(statement, 0);
    sqlite3_finalize(statement);
    return value;
}

// The model's entities for this store; NO when it asks for something a store cannot hold.
- (BOOL)_describeSchema:(NSError **)error {
    NSManagedObjectModel *model = [[self persistentStoreCoordinator] managedObjectModel];
    NSArray *entities = [model entitiesForConfiguration:[self configurationName]];
    if (![entities count]) return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
    // An existing store is not refused for what a sub-entity inherits (a configuration may lack the parent):
    // saving an object fails if it sets what the store cannot hold.
    struct stat file;
    BOOL exists = [[self URL] isFileURL] && stat([[[self URL] path] fileSystemRepresentation], &file) == 0;
    for (NSEntityDescription *entity in entities) {
        NSDictionary *checked = exists ? [entity _ownPropertiesByName] : [entity propertiesByName];
        for (NSPropertyDescription *property in [checked allValues]) {
            if ([property isKindOfClass:[NSAttributeDescription class]]) {
                switch ([(NSAttributeDescription *)property attributeType]) {
                    case NSStringAttributeType: case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType:
                    case NSBooleanAttributeType: case NSFloatAttributeType: case NSDoubleAttributeType: case NSDateAttributeType:
                    case NSBinaryDataAttributeType: case NSURIAttributeType: case NSTransformableAttributeType: case NSDecimalAttributeType:
                    case NSUUIDAttributeType: break;
                    default:
                        if (![property isTransient]) return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
                }
            } else if ([property isKindOfClass:[NSRelationshipDescription class]]) {
                if ([property isTransient] || ![entities containsObject:[(NSRelationshipDescription *)property destinationEntity]])
                    return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
            }
        }
    }
    [_selectedEntities release];
    _selectedEntities = [entities copy];
    [_schema release];
    _schema = [[DarlingSQLSchema alloc] initWithModel:model selected:_selectedEntities];
    return YES;
}

- (NSSet *)_names:(const char *)sql {
    NSMutableSet *names = [NSMutableSet set];
    sqlite3_stmt *statement = [self _prepare:sql];
    while (statement && sqlite3_step(statement) == SQLITE_ROW) {
        NSString *name = DarlingColumnString(statement, 0);
        if (name) [names addObject:[name uppercaseString]];
    }
    sqlite3_finalize(statement);
    return names;
}

// Whether the database's tables are those of the model: the entities with their numbers, the columns and join tables.
// The statement that drops the keys of a relationship that is ordered no more, so that they do not come back should it
// be ordered again; nothing for a column without keys.
- (void)_dropKeys:(NSString *)column of:(NSString *)table into:(NSMutableArray *)statements {
    NSString *name = DarlingSQLQuote(column), *from = DarlingSQLQuote(table);

    if ([self _integer:[NSString stringWithFormat:@"SELECT EXISTS(SELECT 1 FROM %@ WHERE %@ IS NOT NULL)", from, name]
             otherwise:0])
        [statements addObject:[NSString stringWithFormat:@"UPDATE %@ SET %@=NULL", from, name]];
}

// The statements that add the columns the database lacks; nil when it is not this model's otherwise: the entities with
// their numbers and the join tables have to be there, and no column too many but the keys of an order.
- (NSArray *)_missingColumnsAndOrderColumns:(NSMutableArray *)orderColumns {
    NSMutableSet *expected = [NSMutableSet set];
    for (DarlingSQLEntity *entity in [_schema entities])
        [expected addObject:[NSString stringWithFormat:@"%d %@", entity->number, [[entity->entity name] uppercaseString]]];
    if (![[self _names:"SELECT Z_ENT || ' ' || Z_NAME FROM Z_PRIMARYKEY"] isEqual:expected]) return nil;
    NSSet *tables = [self _names:"SELECT name FROM sqlite_master WHERE type='table'"];
    NSMutableArray *missing = [NSMutableArray array];
    for (DarlingSQLEntity *root in [_schema roots]) {
        NSString *sql = [NSString stringWithFormat:@"SELECT name FROM pragma_table_info('%@')",
            [root->table stringByReplacingOccurrencesOfString:@"'" withString:@"''"]];
        NSMutableSet *columns = [NSMutableSet setWithSet:[self _names:[sql UTF8String]]];
        for (NSString *name in [NSArray arrayWithObjects:@"Z_PK", @"Z_ENT", @"Z_OPT", nil]) {
            if (![columns containsObject:name]) return nil;
            [columns removeObject:name];
        }
        for (DarlingSQLColumn *column in root->columns) {
            NSString *name = [column->name uppercaseString];
            if ([columns containsObject:name])
                [columns removeObject:name];
            else
                [missing addObject:[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ %s",
                    DarlingSQLQuote(root->table), DarlingSQLQuote(column->name), column->type]];
        }
        for (NSString *name in columns) {
            if (![name hasPrefix:@"Z_FOK_"]) return nil;
            [self _dropKeys:name of:root->table into:missing];
        }
    }
    NSMutableDictionary *joins = [NSMutableDictionary dictionary]; // table to the order columns it should have
    for (DarlingSQLRelation *relation in [_schema relations]) {
        if (relation->kind != DarlingSQLJoin) continue;
        if (![tables containsObject:[relation->table uppercaseString]]) return nil;
        NSMutableSet *orders = [joins objectForKey:relation->table];
        if (!orders)
            [joins setObject:(orders = [NSMutableSet set]) forKey:relation->table];
        if (relation->orderColumn)
            [orders addObject:[relation->orderColumn uppercaseString]];
    }
    for (NSString *table in joins) {
        NSString *sql = [NSString stringWithFormat:@"SELECT name FROM pragma_table_info('%@')",
            [table stringByReplacingOccurrencesOfString:@"'" withString:@"''"]];
        NSSet *columns = [self _names:[sql UTF8String]], *orders = [joins objectForKey:table];
        for (NSString *name in orders)
            if (![columns containsObject:name])
                [orderColumns addObject:[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ INTEGER",
                    DarlingSQLQuote(table), DarlingSQLQuote(name)]];
        for (NSString *name in columns)
            if ([name hasPrefix:@"Z_FOK_"] && ![orders containsObject:name])
                [self _dropKeys:name of:table into:missing];
    }
    return missing;
}

// Whether a database of macOS's layout is a store of this model. macOS's version hashes cannot be computed, so the
// tables decide. Columns the model adds are added when the options ask for an inferred migration.
- (BOOL)_isCompatible {
    [_schema adoptJoinTables:[self _names:"SELECT name FROM sqlite_master WHERE type='table'"]];
    // the keys' column of a join table holds nothing the store has to have yet, so it is added without being asked for
    NSMutableArray *statements = [NSMutableArray array];
    NSArray *missing = [self _missingColumnsAndOrderColumns:statements];
    if (!missing) return NO;
    if ([missing count] && (![[[self options] objectForKey:NSMigratePersistentStoresAutomaticallyOption] boolValue] ||
        ![[[self options] objectForKey:NSInferMappingModelAutomaticallyOption] boolValue]))
        return NO;
    [statements addObjectsFromArray:missing];
    if (![statements count]) return YES;
    if (_isReadOnly || ![self _execute:"BEGIN IMMEDIATE"])
        return NO;
    for (NSString *statement in statements)
        if (![self _run:statement]) {
            [self _execute:"ROLLBACK"];
            return NO;
        }
    return [self _execute:"COMMIT"];
}

// Whether a database of the earlier layout was written for this model.
- (BOOL)_isCompatibleLegacy {
    sqlite3_stmt *statement = [self _prepare:"SELECT format,version,uuid,model FROM darling_metadata"];
    BOOL valid = statement && [self _describeModel:NULL] && sqlite3_step(statement) == SQLITE_ROW &&
        [DarlingColumnString(statement, 0) isEqual:@"DarlingCoreData"] && sqlite3_column_int(statement, 1) == 1 &&
        [DarlingColumnString(statement, 2) length];
    NSData *description = valid ? [NSData dataWithBytes:sqlite3_column_blob(statement, 3) length:sqlite3_column_bytes(statement, 3)] : nil;
    valid = valid && ([description isEqual:_modelDescription] || [description isEqual:_oldModelDescription]) && sqlite3_step(statement) == SQLITE_DONE;
    sqlite3_finalize(statement);
    return valid;
}

- (NSDictionary *)_newMetadata {
    NSManagedObjectModel *model = [[self persistentStoreCoordinator] managedObjectModel];
    NSMutableDictionary *hashes = [NSMutableDictionary dictionary];
    for (NSEntityDescription *entity in _selectedEntities)
        [hashes setObject:[entity versionHash] forKey:[entity name]];
    NSArray *identifiers = [[model versionIdentifiers] allObjects];
    return [NSDictionary dictionaryWithObjectsAndKeys:NSSQLiteStoreType, NSStoreTypeKey, hashes, NSStoreModelVersionHashesKey,
        identifiers ? identifiers : [NSArray array], @"NSStoreModelVersionIdentifiers", @"2", @"_NSAutoVacuumLevel", nil];
}

// Makes the tables and Z_METADATA of an empty store; inside the caller's transaction.
- (BOOL)_createStore:(NSString *)uuid metadata:(NSDictionary *)user {
    if (![self _createTables]) return NO;
    NSMutableDictionary *metadata = [NSMutableDictionary dictionaryWithDictionary:user ? user : [NSDictionary dictionary]];
    [metadata addEntriesFromDictionary:[self _newMetadata]];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:metadata format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    sqlite3_stmt *statement = [self _prepare:"INSERT INTO Z_METADATA VALUES(1,?,?)"];
    BOOL success = data && statement && DarlingBindString(statement, 1, uuid) == SQLITE_OK &&
        sqlite3_bind_blob(statement, 2, [data bytes], (int)[data length], SQLITE_TRANSIENT) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
    sqlite3_finalize(statement);
    return success;
}

// Rewrites a store of the earlier layout into macOS's, in one transaction: an interrupted conversion leaves the old
// tables as they were.
- (BOOL)_convertLegacyStore:(NSError **)error {
    if (![self _execute:"PRAGMA foreign_keys=OFF"] || ![self _execute:"BEGIN IMMEDIATE"])
        return DarlingStoreError(error, NSPersistentStoreOpenError);
    NSMutableArray *newFiles = [NSMutableArray array];
    NSDictionary *old = legacyMetadata(_database);
    NSMutableDictionary *user = [NSMutableDictionary dictionaryWithDictionary:old];
    [user removeObjectsForKeys:[NSArray arrayWithObjects:NSStoreTypeKey, NSStoreUUIDKey, NSStoreModelVersionHashesKey, nil]];
    NSDictionary *nodes = [self _readLegacyNodes:error];
    NSMutableDictionary *versions = [NSMutableDictionary dictionary], *counters = [NSMutableDictionary dictionary];
    sqlite3_stmt *statement = [self _prepare:"SELECT identifier,revision FROM darling_objects"];
    while (statement && sqlite3_step(statement) == SQLITE_ROW)
        [versions setObject:[NSNumber numberWithLongLong:sqlite3_column_int64(statement, 1)] forKey:DarlingColumnString(statement, 0)];
    sqlite3_finalize(statement);
    statement = [self _prepare:"SELECT entity,last FROM darling_counters"];
    while (statement && sqlite3_step(statement) == SQLITE_ROW)
        [counters setObject:[NSNumber numberWithLongLong:sqlite3_column_int64(statement, 1)] forKey:DarlingColumnString(statement, 0)];
    sqlite3_finalize(statement);
    BOOL success = nodes != nil && [self _createStore:[old objectForKey:NSStoreUUIDKey] metadata:user];

    // Entities of one hierarchy share a table now: a number taken already is replaced.
    NSArray *identifiers = [[nodes allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableDictionary *used = [NSMutableDictionary dictionary], *highest = [NSMutableDictionary dictionary];
    for (NSString *entityName in counters) {
        DarlingSQLEntity *entity = [_schema entityNamed:entityName];
        if (entity && [[highest objectForKey:entity->table] longLongValue] < [[counters objectForKey:entityName] longLongValue])
            [highest setObject:[counters objectForKey:entityName] forKey:entity->table];
    }
    for (NSString *identifier in identifiers) {
        NSNumber *number = [[[nodes objectForKey:identifier] objectID] referenceObject];
        NSString *table = [_schema entityNamed:[[[[nodes objectForKey:identifier] objectID] entity] name]]->table;
        if ([[highest objectForKey:table] longLongValue] < [number longLongValue])
            [highest setObject:number forKey:table];
    }
    for (NSString *identifier in identifiers) {
        NSManagedObjectID *objectID = [[nodes objectForKey:identifier] objectID];
        NSString *table = [_schema entityNamed:[[objectID entity] name]]->table;
        NSMutableSet *taken = [used objectForKey:table];
        if (!taken) {
            taken = [NSMutableSet set];
            [used setObject:taken forKey:table];
        }
        if ([taken containsObject:[objectID referenceObject]]) {
            NSNumber *number = [NSNumber numberWithLongLong:[[highest objectForKey:table] longLongValue] + 1];
            [highest setObject:number forKey:table];
            [objectID setReferenceObject:number];
        }
        [taken addObject:[objectID referenceObject]];
    }

    // all rows first, then what refers to other rows
    for (int pass = 0; pass < 2; pass++) {
        for (NSString *identifier in identifiers) {
            if (!success) break;
            NSAtomicStoreCacheNode *node = [nodes objectForKey:identifier];
            DarlingSQLEntity *entity = [_schema entityNamed:[[[node objectID] entity] name]];
            NSMutableDictionary *values = [NSMutableDictionary dictionary];
            for (NSString *key in [node propertyCache]) {
                id value = [[node propertyCache] objectForKey:key];
                if ([value isKindOfClass:[NSAtomicStoreCacheNode class]])
                    value = [value objectID];
                else if ([value isKindOfClass:[NSSet class]] && [entity->relations objectForKey:key]) {
                    NSMutableSet *targets = DarlingMembers([value isKindOfClass:[DarlingOrderedMembers class]]);
                    for (NSAtomicStoreCacheNode *target in value)
                        [targets addObject:[target objectID]];
                    value = targets;
                }
                [values setObject:value forKey:key];
            }
            long long number = [[[node objectID] referenceObject] longLongValue];
            if (pass == 0) {
                long long version = [[versions objectForKey:identifier] longLongValue];
                success = [self _writeRow:entity number:number version:version > 0 ? version : 1 values:values keys:[values allKeys]
                                 inserted:YES newFiles:newFiles oldFiles:nil conflicts:""];
            } else
                success = [self _writeRelations:entity number:number values:values keys:[values allKeys]];
        }
    }
    for (NSString *table in highest)
        for (DarlingSQLEntity *root in [_schema roots])
            if (success && [root->table isEqual:table])
                success = [self _run:[NSString stringWithFormat:@"UPDATE Z_PRIMARYKEY SET Z_MAX=%lld WHERE Z_ENT=%d",
                                          [[highest objectForKey:table] longLongValue], root->number]];
    success = success && [self _execute:"DROP TABLE darling_edges; DROP TABLE darling_values; DROP TABLE darling_objects;"
                                        "DROP TABLE IF EXISTS darling_counters; DROP TABLE IF EXISTS darling_version_hashes;"
                                        "DROP TABLE IF EXISTS darling_user_metadata; DROP TABLE darling_metadata"] &&
        [self _execute:"COMMIT"];
    // the object IDs made for the old numbers are no one's yet
    [_objectIDTable removeAllObjects];
    if (success) return YES;
    [self _execute:"ROLLBACK"];
    for (NSString *file in newFiles)
        [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
    return DarlingStoreError(error, NSPersistentStoreOpenError);
}

// NSSQLitePragmasOption; a store that may be written uses a write-ahead log unless it says otherwise, as on macOS.
- (void)_applyPragmas {
    NSDictionary *pragmas = [[self options] objectForKey:@"NSSQLitePragmasOption"];
    if (![pragmas objectForKey:@"journal_mode"])
        [self _execute:"PRAGMA journal_mode=WAL"];
    NSCharacterSet *other = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
    for (NSString *name in pragmas) {
        NSString *value = [[pragmas objectForKey:name] description];
        if ([[name stringByReplacingOccurrencesOfString:@"_" withString:@""] rangeOfCharacterFromSet:other].location == NSNotFound &&
            [value rangeOfCharacterFromSet:other].location == NSNotFound)
            [self _run:[NSString stringWithFormat:@"PRAGMA %@=%@", name, value]];
    }
}

- (int)_readDataVersion {
    return (int)[self _integer:@"PRAGMA data_version" otherwise:0];
}

- (void)_installNodes:(NSDictionary *)nodes {
    [self _unloadAll];
    // a node left out must not ask this store for values later
    for (NSAtomicStoreCacheNode *node in _cacheNodes)
        if ([node isKindOfClass:[DarlingSQLNode class]] && [nodes objectForKey:[node objectID]] != node)
            [(DarlingSQLNode *)node _leaveStore];
    [_cacheNodes removeAllObjects];
    [_objectIDToCacheNode removeAllObjects];
    [self addCacheNodes:[NSSet setWithArray:[nodes allValues]]];
}

// Reads the rows again when another connection, the application's own for one, has written since.
- (void)_refresh {
    @synchronized(self) {
        if (!_database || !sqlite3_get_autocommit(_database)) return;
        int version = [self _readDataVersion];
        if (version == _dataVersion) return;
        NSDictionary *nodes = [self _readNodes:NULL];
        if (!nodes) return;
        _dataVersion = version;
        [self _installNodes:nodes];
    }
}

- (NSSet *)cacheNodes {
    [self _refresh];
    return [super cacheNodes];
}

// Without looking for what other connections wrote: for following the relationships of rows just read.
- (NSAtomicStoreCacheNode *)_currentNodeForObjectID:(NSManagedObjectID *)objectID {
    return [super cacheNodeForObjectID:objectID];
}

- (NSAtomicStoreCacheNode *)cacheNodeForObjectID:(NSManagedObjectID *)objectID {
    [self _refresh];
    return [super cacheNodeForObjectID:objectID];
}

- (void)setMetadata:(NSDictionary *)metadata {
    [super setMetadata:metadata];
    _metadataChanged = YES;
}

// macOS writes metadata set on the store with the next save, also one with no changed object.
- (BOOL)_hasUnsavedMetadata {
    return _metadataChanged;
}

// Takes what the database holds as this store's: identifier, metadata and objects.
- (void)_adopt:(NSDictionary *)metadata nodes:(NSDictionary *)nodes {
    [self setIdentifier:[metadata objectForKey:NSStoreUUIDKey]];
    [self setMetadata:metadata];
    [_openedMetadata release];
    _openedMetadata = [metadata copy];
    _metadataChanged = NO;
    [_numbers removeAllObjects];
    _dataVersion = [self _readDataVersion];
    [self _installNodes:nodes];
}

- (BOOL)load:(NSError **)error {
    if (![self _describeSchema:error]) return NO;
    if (![[self URL] isFileURL]) return DarlingStoreError(error, NSPersistentStoreOpenError);
    _isReadOnly = [[[self options] objectForKey:NSReadOnlyPersistentStoreOption] boolValue];
    NSString *path = [[self URL] path];
    struct stat file;
    BOOL exists = stat([path fileSystemRepresentation], &file) == 0;
    if (_isReadOnly && !exists) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:nil];
        return NO;
    }
    if (exists && !S_ISREG(file.st_mode)) return DarlingStoreError(error, NSPersistentStoreOpenError);
    int format = macFormat;
    if (exists) {
        int status = storeFormatStatus([path fileSystemRepresentation], &format);
        if (status != SQLITE_OK)
            return DarlingStoreError(error, status == SQLITE_ERROR ? NSPersistentStoreIncompatibleSchemaError : NSPersistentStoreOpenError);
    }
    int flags = (_isReadOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) | SQLITE_OPEN_FULLMUTEX;
    if (sqlite3_open_v2([path fileSystemRepresentation], &_database, flags, NULL) != SQLITE_OK) return DarlingStoreError(error, NSPersistentStoreOpenError);
    sqlite3_busy_timeout(_database, 5000);
    [_numbers release];
    _numbers = [[NSMutableDictionary alloc] init];
    if (_loadedNodes == nil)
        _loadedNodes = [[NSMutableArray alloc] init];
    if (!exists || format == emptyFormat) {
        if (_isReadOnly) return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
        [self _execute:"PRAGMA auto_vacuum=2"];
        [self _applyPragmas];
        if (![self _execute:"BEGIN IMMEDIATE"] || ![self _createStore:[[NSUUID UUID] UUIDString] metadata:nil] || ![self _execute:"COMMIT"]) {
            [self _execute:"ROLLBACK"];
            return DarlingStoreError(error, NSPersistentStoreOpenError);
        }
    } else if (format == legacyFormat) {
        if (![self _isCompatibleLegacy]) return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
        if (_isReadOnly) {
            [self setIdentifier:[legacyMetadata(_database) objectForKey:NSStoreUUIDKey]];
            NSDictionary *nodes = [self _readLegacyNodes:error];
            if (!nodes) return NO;
            [self _adopt:legacyMetadata(_database) nodes:nodes];
            return YES;
        }
        if (![self _convertLegacyStore:error]) return NO;
    }
    NSDictionary *metadata = readMetadata(_database);
    if (!metadata) return DarlingStoreError(error, NSPersistentStoreOpenError);
    if (![self _isCompatible]) return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
    // only now is the file known to be a store of this model, and may be written
    if (exists && !_isReadOnly) [self _applyPragmas];
    [self _prepareForFetches];
    // the object IDs carry it
    [self setIdentifier:[metadata objectForKey:NSStoreUUIDKey]];
    NSDictionary *nodes = [self _readNodes:error];
    if (!nodes) return NO;
    [self _adopt:metadata nodes:nodes];
    return YES;
}

- (void)_reserveReferenceObjectsForObjects:(NSArray *)objects {
    @synchronized(self) {
        NSCountedSet *roots = [NSCountedSet set];
        for (NSManagedObject *object in objects)
            if ([[object objectID] isTemporaryID] && [[object objectID] persistentStore] == self)
                [roots addObject:[_schema entityNamed:[[object entity] name]]->table];
        if (_isReadOnly) return;
        for (DarlingSQLEntity *root in [_schema roots]) {
            long long count = [roots countForObject:root->table];
            if (!count) continue;
            long long first = [self _reserve:count numbersOf:root];
            if (first)
                [_numbers setObject:[NSMutableArray arrayWithObjects:[NSNumber numberWithLongLong:first],
                                        [NSNumber numberWithLongLong:first + count - 1], nil] forKey:root->table];
        }
    }
}

- newReferenceObjectForManagedObject:(NSManagedObject *)object {
    // a commit of another queue reads the numbers
    @synchronized(self) {
        DarlingSQLEntity *root = [_schema entityNamed:[[object entity] name]]->root;
        NSMutableArray *range = [_numbers objectForKey:root->table];
        long long next = [[range objectAtIndex:0] longLongValue];
        if (!range || next > [[range objectAtIndex:1] longLongValue]) {
            next = _isReadOnly ? 0 : [self _reserve:1 numbersOf:root];
            if (!next) {
                // nothing can be written: a number no row has, so that the object has an identity
                long long last = [self _integer:[NSString stringWithFormat:@"SELECT max(Z_PK) FROM %@", DarlingSQLQuote(root->table)] otherwise:0];
                next = MAX(last, range ? [[range objectAtIndex:1] longLongValue] : 0) + 1;
            }
            range = [NSMutableArray arrayWithObjects:[NSNumber numberWithLongLong:next], [NSNumber numberWithLongLong:next], nil];
            [_numbers setObject:range forKey:root->table];
        }
        [range replaceObjectAtIndex:0 withObject:[NSNumber numberWithLongLong:next + 1]];
        return [[NSNumber alloc] initWithLongLong:next];
    }
}

- (long long)_versionForObjectID:(NSManagedObjectID *)objectID {
    @synchronized(self) {
        DarlingSQLEntity *entity = [_schema entityNamed:[[objectID entity] name]];
        sqlite3_stmt *statement = [self _prepare:[[NSString stringWithFormat:@"SELECT ifnull(Z_OPT,1) FROM %@ WHERE Z_PK=? AND Z_ENT=%d",
            DarlingSQLQuote(entity->table), entity->number] UTF8String]];
        long long version = DarlingVersionUnread;
        if (statement && sqlite3_bind_int64(statement, 1, [[objectID referenceObject] longLongValue]) == SQLITE_OK) {
            int status = sqlite3_step(statement);
            // only a read that succeeded can tell that there is no row
            if (status == SQLITE_ROW)
                version = sqlite3_column_int64(statement, 0);
            else if (status == SQLITE_DONE)
                version = 0;
        }
        sqlite3_finalize(statement);
        return version;
    }
}

// The names of the properties to write, and their values.
- (NSArray *)_keysOf:(NSManagedObject *)object all:(BOOL)all values:(NSMutableDictionary *)values {
    DarlingSQLEntity *entity = [_schema entityNamed:[[object entity] name]];
    NSArray *names = all ? [[entity->attributes allKeys] arrayByAddingObjectsFromArray:[entity->relations allKeys]]
                         : [[object changedValues] allKeys];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *name in names) {
        id value = nil;
        if ([entity->attributes objectForKey:name])
            value = [object primitiveValueForKey:name];
        else if ([entity->relations objectForKey:name])
            value = [[object managedObjectContext] _storableIDs:[object _primitiveIDsForKey:name]];
        else
            continue;
        if (value) [values setObject:value forKey:name];
        [keys addObject:name];
    }
    return keys;
}

// What an object with the unique values of a row there is does with that row, as the context's merge policy has it.
static const char *conflictClause(NSManagedObject *object) {
    id policy = [[object managedObjectContext] mergePolicy];
    if (![policy isKindOfClass:[NSMergePolicy class]]) return "";
    switch ([policy mergeType]) {
        case NSMergeByPropertyObjectTrumpMergePolicyType: case NSOverwriteMergePolicyType: return "OR REPLACE ";
        case NSMergeByPropertyStoreTrumpMergePolicyType: case NSRollbackMergePolicyType: return "OR IGNORE ";
        default: return "";
    }
}

- (BOOL)_commitInserted:(NSSet *)inserted updated:(NSSet *)updated deleted:(NSSet *)deleted error:(NSError **)error {
    @synchronized(self) {
        _transformerRefused = NO;
        if (_isReadOnly || ![self _execute:"BEGIN IMMEDIATE"]) return DarlingStoreError(error, NSPersistentStoreSaveError);
        NSMutableArray *newFiles = [NSMutableArray array], *oldFiles = [NSMutableArray array], *written = [NSMutableArray array];
        BOOL success = YES;
        // The rows the save changes are noted before it writes; all of them if another connection wrote since they were read.
        NSArray *saved = [[[inserted setByAddingObjectsFromSet:updated] setByAddingObjectsFromSet:deleted] allObjects];
        NSMutableDictionary *rows = [self _readDataVersion] == _dataVersion && ![self _savingMayChangeAnyRow:saved]
            ? [NSMutableDictionary dictionary] : nil;
        if (rows != nil)
            for (NSManagedObject *object in saved) {
                NSMutableDictionary *values = [NSMutableDictionary dictionary];
                if (![deleted containsObject:object])
                    [self _keysOf:object all:[inserted containsObject:object] values:values];
                [self _addRowsChangedBy:object values:values to:rows];
            }
        for (int pass = 0; pass < 2; pass++) {
            NSSet *objects = pass == 0 ? inserted : updated;
            for (NSManagedObject *object in objects) {
                if (!success) break;
                if ([deleted containsObject:object] || (pass == 1 && [inserted containsObject:object])) continue;
                NSMutableDictionary *values = [NSMutableDictionary dictionary];
                NSArray *keys = [self _keysOf:object all:pass == 0 values:values];
                DarlingSQLEntity *entity = [_schema entityNamed:[[object entity] name]];
                long long number = [[[object objectID] referenceObject] longLongValue];
                success = [self _writeRow:entity number:number version:pass == 0 ? 1 : [object _storeVersion] values:values keys:keys
                                 inserted:pass == 0 newFiles:newFiles oldFiles:oldFiles conflicts:conflictClause(object)];
                [written addObject:[NSArray arrayWithObjects:entity, [[object objectID] referenceObject], values, keys, nil]];
            }
        }
        for (NSArray *item in written) {
            if (!success) break;
            success = [self _writeRelations:[item objectAtIndex:0] number:[[item objectAtIndex:1] longLongValue]
                                     values:[item objectAtIndex:2] keys:[item objectAtIndex:3]];
        }
        for (NSManagedObject *object in deleted) {
            if (!success) break;
            if ([inserted containsObject:object]) continue;
            success = [self _deleteRow:[_schema entityNamed:[[object entity] name]]
                                number:[[[object objectID] referenceObject] longLongValue] version:[object _storeVersion]
                              oldFiles:oldFiles];
        }
        int code = success ? SQLITE_OK : sqlite3_errcode(_database);
        // Metadata set on the store since it was opened is saved with the objects.
        if (success && _metadataChanged) success = writeMetadata(_database, _openedMetadata, [self metadata]);
        NSDictionary *nodes = !success ? nil : rows != nil ? [NSDictionary dictionary] : [self _readNodes:error];
        if (!nodes || ![self _execute:"COMMIT"]) {
            [self _execute:"ROLLBACK"];
            for (NSString *file in newFiles)
                [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
            // NSManagedObjectConstraintMergeError
            // NSCoreDataError for a value its transformer refused
            return DarlingStoreError(error, _transformerRefused ? 134060
                    : code == SQLITE_CONSTRAINT ? 133021 : NSPersistentStoreSaveError);
        }
        for (NSString *file in oldFiles)
            [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
        if (_metadataChanged) {
            [_openedMetadata release];
            _openedMetadata = [[self metadata] copy];
            _metadataChanged = NO;
        }
        if (rows != nil) {
            [self _updateNodesOfRows:rows inserted:inserted deleted:deleted];
        } else {
            _dataVersion = [self _readDataVersion];
            [self _installNodes:nodes];
        }
        return YES;
    }
}

- (BOOL)save:(NSError **)error { return DarlingStoreError(error, NSPersistentStoreOperationError); }

- (BOOL)_replaceDatabaseFromURL:(NSURL *)sourceURL
                  sourceOptions:(NSDictionary *)sourceOptions
                          error:(NSError **)error {
    (void)sourceOptions;
    const char *srcPath = [[sourceURL path] fileSystemRepresentation];
    const char *dstPath = [[[self URL] path] fileSystemRepresentation];
    if (!srcPath || !dstPath) return DarlingStoreError(error, NSPersistentStoreOperationError);

    @synchronized(self) {
        if (_isReadOnly) return DarlingStoreError(error, NSPersistentStoreOperationError);

        struct stat srcSt;
        if (stat(srcPath, &srcSt) != 0 || !S_ISREG(srcSt.st_mode) || srcSt.st_size == 0)
            return DarlingStoreError(error, NSPersistentStoreOpenError);

        sqlite3 *srcDb = NULL;
        if (!openAndValidateSQLiteSource(srcPath, &srcDb, error))
            return NO;

        struct stat dstSt;
        if (stat(dstPath, &dstSt) == 0 && srcSt.st_dev == dstSt.st_dev && srcSt.st_ino == dstSt.st_ino) {
            sqlite3_close(srcDb);
            return YES;
        }

        // Everything is read from the source before this store's database is overwritten.
        sqlite3 *savedDb = _database;
        NSMutableDictionary *savedTable = _objectIDTable;
        NSString *savedIdentifier = [[[self identifier] copy] autorelease];
        NSMutableDictionary *newTable = [[NSMutableDictionary alloc] init];
        _database = srcDb;
        _objectIDTable = newTable;
        NSDictionary *metadata = readMetadata(srcDb);
        BOOL legacy = metadata == nil;
        BOOL compatible = legacy ? [self _isCompatibleLegacy] : [self _isCompatible];
        if (compatible) {
            if (legacy) metadata = legacyMetadata(srcDb);
            [self setIdentifier:[metadata objectForKey:NSStoreUUIDKey]];
        }
        NSDictionary *nodes = nil;
        @try {
            if (compatible)
                nodes = legacy ? [self _readLegacyNodes:error] : [self _readNodes:error];
        } @finally {
            _database = savedDb;
            _objectIDTable = savedTable;
        }
        BOOL ok = nodes != nil && performSQLiteBackup(srcDb, _database);
        sqlite3_close(srcDb);
        [newTable release];
        if (ok && legacy) ok = [self _convertLegacyStore:error];
        if (ok) {
            [_objectIDTable removeAllObjects];
            metadata = readMetadata(_database);
            ok = metadata != nil;
        }
        if (ok) {
            [self setIdentifier:[metadata objectForKey:NSStoreUUIDKey]];
            nodes = [self _readNodes:error];
            ok = nodes != nil;
        }
        if (!ok) {
            [self setIdentifier:savedIdentifier];
            return DarlingStoreError(error, !compatible ? NSPersistentStoreIncompatibleSchemaError : NSPersistentStoreOperationError);
        }
        [self _adopt:metadata nodes:nodes];
        return YES;
    }
}

- (NSString *)type { return NSSQLiteStoreType; }

// A removed store holds its files no longer, so the program may delete or move them. The store object, which
// contexts and object IDs may still keep, goes on with the nodes it has read.
- (void)willRemoveFromPersistentStoreCoordinator:(NSPersistentStoreCoordinator *)coordinator {
    [super willRemoveFromPersistentStoreCoordinator:coordinator];
    @synchronized(self) {
        sqlite3_close(_database);
        _database = NULL;
    }
}

- (void)dealloc {
    sqlite3_close(_database);
    [_modelDescription release];
    [_oldModelDescription release];
    [_selectedEntities release];
    for (NSAtomicStoreCacheNode *node in _cacheNodes)
        if ([node isKindOfClass:[DarlingSQLNode class]])
            [(DarlingSQLNode *)node _leaveStore];
    [self _unloadAll]; // loaded nodes refer to each other
    [_loadedNodes release];
    [_numbers release];
    [_schema release];
    [_openedMetadata release];
    [super dealloc];
}

@end
