#import "NSManagedObjectContext-Private.h"
#import "NSSQLitePersistentStore.h"
#import "NSManagedObjectID-Private.h"
#import "NSManagedObject-Private.h"
#import "NSEntityDescription-Private.h"
#import <CoreData/NSMergePolicy.h>
#import <CoreData/CoreData.h>
#import <CoreData/CoreDataErrors.h>
#import <CoreFoundation/CFUUID.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static BOOL storeError(NSError **error, NSInteger code) {
    if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:nil];
    return NO;
}

// A stored decimal: exponent, length, sign, compactness and the mantissa, least significant digit first, each digit
// big-endian. Not the bytes of the NSDecimal, whose bit fields and byte order differ between the architectures.
#define STORED_DECIMAL_SIZE (4 + 2 * NSDecimalMaxSize)

static NSData *dataFromDecimal(NSDecimal decimal) {
    unsigned char bytes[STORED_DECIMAL_SIZE] = {(unsigned char) decimal._exponent, decimal._length,
        decimal._isNegative, decimal._isCompact};
    for (unsigned i = 0; i < decimal._length && i < NSDecimalMaxSize; i++) {
        bytes[4 + 2 * i] = decimal._mantissa[i] >> 8;
        bytes[5 + 2 * i] = decimal._mantissa[i];
    }
    return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

static NSDecimalNumber *decimalFromBytes(const unsigned char *bytes, int length) {
    if (length != STORED_DECIMAL_SIZE || bytes[1] > NSDecimalMaxSize) return nil;
    NSDecimal decimal = {0};
    decimal._exponent = (signed char) bytes[0];
    decimal._length = bytes[1];
    decimal._isNegative = bytes[2] != 0;
    decimal._isCompact = bytes[3] != 0;
    for (unsigned i = 0; i < decimal._length; i++) decimal._mantissa[i] = bytes[4 + 2 * i] << 8 | bytes[5 + 2 * i];
    return [NSDecimalNumber decimalNumberWithDecimal:decimal];
}

static NSString *columnString(sqlite3_stmt *statement, int column) {
    const void *bytes = sqlite3_column_blob(statement, column);
    int length = sqlite3_column_bytes(statement, column);
    if (!bytes && length) return nil;
    return [[[NSString alloc] initWithBytes:(bytes ?: "") length:length encoding:NSUTF8StringEncoding] autorelease];
}

static int bindString(sqlite3_stmt *statement, int column, NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    if (!data || [data length] > INT_MAX) return SQLITE_MISMATCH;
    return sqlite3_bind_text(statement, column, [data length] ? [data bytes] : "", (int)[data length], SQLITE_TRANSIENT);
}

// Objects are numbered per entity (the number is what shows as p<N> in the object ID URI). The
// database identifies a row by the entity name and the number, so equal numbers of different
// entities do not collide.
static NSString *rowKey(NSString *entityName, NSNumber *number) {
    return [NSString stringWithFormat:@"%@/%@", entityName, number];
}

static NSString *rowKeyForObjectID(NSManagedObjectID *objectID) {
    return rowKey([[objectID entity] name], [objectID referenceObject]);
}

// The number part of a row identifier of the given entity, or nil if it is not of that form.
static NSNumber *numberFromRowKey(NSString *key, NSString *entityName) {
    NSString *prefix = [entityName stringByAppendingString:@"/"];
    if (![key hasPrefix:prefix] || [key length] == [prefix length] || [key length] - [prefix length] > 18) return nil;
    long long value = 0;
    for (NSUInteger index = [prefix length]; index < [key length]; index++) {
        unichar c = [key characterAtIndex:index];
        if (c < '0' || c > '9') return nil;
        value = value * 10 + (c - '0');
    }
    return value > 0 ? [NSNumber numberWithLongLong:value] : nil;
}

// The entity version hashes a store was made for (a table added after the first stores were written: a store
// without it has no hashes in its metadata).
static NSDictionary *readVersionHashes(sqlite3 *database) {
    sqlite3_stmt *statement = NULL;
    if (sqlite3_prepare_v2(database, "SELECT entity,hash FROM darling_version_hashes", -1, &statement, NULL) != SQLITE_OK) {
        sqlite3_finalize(statement);
        return nil;
    }
    NSMutableDictionary *hashes = [NSMutableDictionary dictionary];
    while (sqlite3_step(statement) == SQLITE_ROW) {
        NSString *entity = columnString(statement, 0);
        if (entity)
            [hashes setObject:[NSData dataWithBytes:sqlite3_column_blob(statement, 1) length:sqlite3_column_bytes(statement, 1)] forKey:entity];
    }
    sqlite3_finalize(statement);
    return hashes;
}

// Metadata keys of the application's own, kept as one property list (a table added later too).
static NSDictionary *readUserMetadata(sqlite3 *database) {
    sqlite3_stmt *statement = NULL;
    NSDictionary *metadata = nil;
    if (sqlite3_prepare_v2(database, "SELECT plist FROM darling_user_metadata", -1, &statement, NULL) == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW) {
        NSData *data = [NSData dataWithBytes:sqlite3_column_blob(statement, 0) length:sqlite3_column_bytes(statement, 0)];
        metadata = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
        if (![metadata isKindOfClass:[NSDictionary class]]) metadata = nil;
    }
    sqlite3_finalize(statement);
    return metadata;
}

static BOOL isStoreMetadataKey(NSString *key) {
    return [key isEqual:NSStoreTypeKey] || [key isEqual:NSStoreUUIDKey] || [key isEqual:NSStoreModelVersionHashesKey];
}

// Keeps the keys the store doesn't manage itself; inside the caller's transaction.
static BOOL writeUserMetadata(sqlite3 *database, NSDictionary *metadata) {
    NSMutableDictionary *user = [NSMutableDictionary dictionary];
    for (NSString *key in metadata)
        if (!isStoreMetadataKey(key)) [user setObject:[metadata objectForKey:key] forKey:key];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:user format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    if (!data || sqlite3_exec(database, "CREATE TABLE IF NOT EXISTS darling_user_metadata(plist BLOB NOT NULL); DELETE FROM darling_user_metadata", NULL, NULL, NULL) != SQLITE_OK)
        return NO;
    sqlite3_stmt *statement = NULL;
    BOOL success = sqlite3_prepare_v2(database, "INSERT INTO darling_user_metadata VALUES(?)", -1, &statement, NULL) == SQLITE_OK &&
        sqlite3_bind_blob(statement, 1, [data bytes], (int)[data length], SQLITE_TRANSIENT) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
    sqlite3_finalize(statement);
    return success;
}

static NSDictionary *storeMetadata(sqlite3 *database, NSString *uuid) {
    NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
    NSDictionary *user = readUserMetadata(database);
    if (user) [metadata addEntriesFromDictionary:user];
    [metadata setObject:NSSQLiteStoreType forKey:NSStoreTypeKey];
    [metadata setObject:uuid forKey:NSStoreUUIDKey];
    NSDictionary *hashes = readVersionHashes(database);
    if (hashes)
        [metadata setObject:hashes forKey:NSStoreModelVersionHashesKey];
    return metadata;
}

// Transformable attributes are kept as the data their value transformer makes. As documented, without a transformer
// name the keyed unarchiver is used; it and the other unarchive-from-data transformers turn data into values, so they
// run in reverse to make the data, while any other transformer turns the value into data.
static BOOL transformerRunsReversed(NSString *name) {
    return name == nil || [name isEqual:NSKeyedUnarchiveFromDataTransformerName] ||
        [name isEqual:NSSecureUnarchiveFromDataTransformerName] || [name isEqual:NSUnarchiveFromDataTransformerName];
}

static NSData *dataFromTransformed(NSAttributeDescription *attribute, id value) {
    NSString *name = [attribute valueTransformerName];
    NSValueTransformer *transformer = [NSValueTransformer valueTransformerForName:name ?: NSKeyedUnarchiveFromDataTransformerName];
    id data = transformerRunsReversed(name) ? [transformer reverseTransformedValue:value] : [transformer transformedValue:value];
    return [data isKindOfClass:[NSData class]] ? data : nil;
}

static id transformedFromData(NSAttributeDescription *attribute, NSData *data) {
    NSString *name = [attribute valueTransformerName];
    NSValueTransformer *transformer = [NSValueTransformer valueTransformerForName:name ?: NSKeyedUnarchiveFromDataTransformerName];
    return transformerRunsReversed(name) ? [transformer transformedValue:data] : [transformer reverseTransformedValue:data];
}

static const char *immutableURI(const char *path) {
    NSString *file = [NSString stringWithUTF8String:path];
    return [[[[NSURL fileURLWithPath:file] absoluteString] stringByAppendingString:@"?immutable=1"] UTF8String];
}

static const char *recoveryTemplate(void) {
    return [[NSTemporaryDirectory() stringByAppendingPathComponent:@"coredata-recover-XXXXXX"] fileSystemRepresentation];
}

// The format name in the file at name (a path, or a URI). SQLITE_ERROR: a database, but no store of ours.
static int readStoreFormat(const char *name, int flags) {
    sqlite3 *database = NULL;
    sqlite3_stmt *statement = NULL;
    int status = sqlite3_open_v2(name, &database, flags | SQLITE_OPEN_FULLMUTEX, NULL);
    if (status == SQLITE_OK) {
        sqlite3_busy_timeout(database, 5000);
        status = sqlite3_prepare_v2(database, "SELECT format FROM darling_metadata", -1, &statement, NULL);
    }
    if (status == SQLITE_OK) {
        status = sqlite3_step(statement);
        if (status == SQLITE_ROW) {
            const char *format = (const char *)sqlite3_column_text(statement, 0);
            status = format && strcmp(format, "DarlingCoreData") == 0 ? SQLITE_OK : SQLITE_ERROR;
        } else if (status == SQLITE_DONE)
            status = SQLITE_ERROR;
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
static int recoveredStoreFormat(const char *path, const char *journal) {
    char directory[PATH_MAX], copy[PATH_MAX], copiedJournal[PATH_MAX];
    if (snprintf(directory, sizeof(directory), "%s", recoveryTemplate()) >= (int)sizeof(directory) || !mkdtemp(directory))
        return SQLITE_CANTOPEN;
    snprintf(copy, sizeof(copy), "%s/store", directory);
    snprintf(copiedJournal, sizeof(copiedJournal), "%s/store-journal", directory);
    // the journal first: if another process recovers meanwhile, applying it to the recovered file changes nothing
    int status = copyFile(journal, copiedJournal) && copyFile(path, copy) && access(journal, F_OK) == 0
        ? readStoreFormat(copy, SQLITE_OPEN_READWRITE) : SQLITE_CANTOPEN;
    unlink(copy);
    unlink(copiedJournal);
    rmdir(directory);
    return status;
}

// SQLITE_OK for a store of ours, the only file that may be opened read-write: another program's journal or log would be
// applied to it on open or close. SQLITE_ERROR only when the file is surely not ours; apps delete a store for that.
static int storeFormatStatus(const char *fileSystemPath) {
    // SQLite names the journal and log after the file a link points to
    char resolved[PATH_MAX], journal[PATH_MAX], log[PATH_MAX];
    const char *path = realpath(fileSystemPath, resolved) ? resolved : fileSystemPath;
    snprintf(journal, sizeof(journal), "%s-journal", path);
    snprintf(log, sizeof(log), "%s-wal", path);
    BOOL journaled = access(journal, F_OK) == 0;
    // without either the file is the whole database, and reading it as immutable leaves no -wal or -shm behind
    if (!journaled && access(log, F_OK) != 0)
        return readStoreFormat(immutableURI(path), SQLITE_OPEN_READONLY | SQLITE_OPEN_URI);
    struct stat file;
    // a store another process is only now creating
    if (journaled && stat(path, &file) == 0 && file.st_size == 0)
        return SQLITE_BUSY;
    int status = readStoreFormat(path, SQLITE_OPEN_READONLY);
    if (status == SQLITE_OK || status == SQLITE_ERROR)
        return status;
    // a hot journal or a lock stops an ordinary look; the file by itself may still name its owner
    if (readStoreFormat(immutableURI(path), SQLITE_OPEN_READONLY | SQLITE_OPEN_URI) == SQLITE_OK)
        return SQLITE_OK;
    // half written by an interrupted commit: only the recovered state tells
    return journaled && status == SQLITE_READONLY ? recoveredStoreFormat(path, journal) : status;
}

@interface NSPropertyDescription (DarlingOptionalDefault)
- (BOOL) _optionalWasSet;
@end

@implementation NSSQLitePersistentStore

+ (NSDictionary *)metadataForPersistentStoreWithURL:(NSURL *)url error:(NSError **)error {
    sqlite3 *database = NULL;
    sqlite3_stmt *statement = NULL;
    NSDictionary *metadata = nil;
    NSString *uuid = nil;
    if ([url isFileURL] && storeFormatStatus([[url path] fileSystemRepresentation]) == SQLITE_OK &&
        sqlite3_open_v2([[url path] fileSystemRepresentation], &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, NULL) == SQLITE_OK &&
        sqlite3_prepare_v2(database, "SELECT format,version,uuid FROM darling_metadata", -1, &statement, NULL) == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW &&
        [columnString(statement, 0) isEqual:@"DarlingCoreData"] && sqlite3_column_int(statement, 1) == 1 && [columnString(statement, 2) length])
        uuid = columnString(statement, 2);
    sqlite3_finalize(statement);
    if (uuid)
        metadata = storeMetadata(database, uuid);
    sqlite3_close(database);
    if (!metadata) storeError(error, NSPersistentStoreOpenError);
    return metadata;
}

+ (BOOL)setMetadata:(NSDictionary *)metadata forPersistentStoreWithURL:(NSURL *)url error:(NSError **)error {
    sqlite3 *database = NULL;
    sqlite3_stmt *statement = NULL;
    if ([url isFileURL] && storeFormatStatus([[url path] fileSystemRepresentation]) != SQLITE_OK)
        return storeError(error, NSPersistentStoreOperationError);
    BOOL success = [url isFileURL] && sqlite3_open_v2([[url path] fileSystemRepresentation], &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, NULL) == SQLITE_OK &&
        sqlite3_busy_timeout(database, 5000) == SQLITE_OK &&
        sqlite3_exec(database, "BEGIN IMMEDIATE", NULL, NULL, NULL) == SQLITE_OK &&
        sqlite3_prepare_v2(database, "SELECT format,version FROM darling_metadata", -1, &statement, NULL) == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW &&
        [columnString(statement, 0) isEqual:@"DarlingCoreData"] && sqlite3_column_int(statement, 1) == 1;
    sqlite3_finalize(statement);
    success = success && writeUserMetadata(database, metadata) && sqlite3_exec(database, "COMMIT", NULL, NULL, NULL) == SQLITE_OK;
    if (!success && database) sqlite3_exec(database, "ROLLBACK", NULL, NULL, NULL);
    sqlite3_close(database);
    return success ? YES : storeError(error, NSPersistentStoreOperationError);
}

static BOOL openAndValidateSQLiteSource(const char *srcPath, sqlite3 **outDb, NSError **error) {
    sqlite3 *db = NULL;
    if (sqlite3_open_v2(srcPath, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, NULL) != SQLITE_OK) {
        if (db) sqlite3_close(db);
        return storeError(error, NSPersistentStoreOpenError);
    }
    sqlite3_busy_timeout(db, 5000);
    sqlite3_stmt *stmt = NULL;
    int prepRc = sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_master LIMIT 1", -1, &stmt, NULL);
    int stepRc = (prepRc == SQLITE_OK) ? sqlite3_step(stmt) : prepRc;
    sqlite3_finalize(stmt);
    if (prepRc != SQLITE_OK || (stepRc != SQLITE_ROW && stepRc != SQLITE_DONE)) {
        sqlite3_close(db);
        return storeError(error, NSPersistentStoreOpenError);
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
        return storeError(error, NSPersistentStoreOperationError);

    const char *srcPath = [[sourceURL path] fileSystemRepresentation];
    const char *rawDstPath = [[destinationURL path] fileSystemRepresentation];
    if (!srcPath || !rawDstPath) return storeError(error, NSPersistentStoreOperationError);

    struct stat srcSt;
    if (stat(srcPath, &srcSt) != 0 || !S_ISREG(srcSt.st_mode) || srcSt.st_size == 0)
        return storeError(error, NSPersistentStoreOpenError);

    char *resolvedDst = NULL;
    const char *dstPath = NULL;
    if (!resolveDestinationPath(rawDstPath, &resolvedDst, &dstPath))
        return storeError(error, NSPersistentStoreOperationError);

    struct stat dstSt;
    BOOL dstExists = (stat(dstPath, &dstSt) == 0);
    if (dstExists && !S_ISREG(dstSt.st_mode)) {
        free(resolvedDst);
        return storeError(error, NSPersistentStoreOperationError);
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
        return storeError(error, NSPersistentStoreOperationError);
    }
    snprintf(tmpPath, tmpCap, "%s.rplXXXXXX", dstPath);

    int tmpFd = mkstemp(tmpPath);
    if (tmpFd < 0) {
        free(tmpPath);
        sqlite3_close(srcDb);
        free(resolvedDst);
        return storeError(error, NSPersistentStoreOperationError);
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
        return sidecarsOk ? YES : storeError(error, NSPersistentStoreOperationError);
    }

    unlinkSQLiteSidecars(tmpPath, YES);
    unlink(tmpPath);
    free(tmpPath);
    free(resolvedDst);
    return storeError(error, NSPersistentStoreOperationError);
}

- (BOOL)_replaceDatabaseFromURL:(NSURL *)sourceURL
                  sourceOptions:(NSDictionary *)sourceOptions
                          error:(NSError **)error {
    (void)sourceOptions;
    const char *srcPath = [[sourceURL path] fileSystemRepresentation];
    const char *dstPath = [[[self URL] path] fileSystemRepresentation];
    if (!srcPath || !dstPath) return storeError(error, NSPersistentStoreOperationError);

    @synchronized(self) {
        if (_isReadOnly) return storeError(error, NSPersistentStoreOperationError);

        struct stat srcSt;
        if (stat(srcPath, &srcSt) != 0 || !S_ISREG(srcSt.st_mode) || srcSt.st_size == 0)
            return storeError(error, NSPersistentStoreOpenError);

        sqlite3 *srcDb = NULL;
        if (!openAndValidateSQLiteSource(srcPath, &srcDb, error))
            return NO;

        struct stat dstSt;
        if (stat(dstPath, &dstSt) == 0 && srcSt.st_dev == dstSt.st_dev && srcSt.st_ino == dstSt.st_ino) {
            sqlite3_close(srcDb);
            return YES;
        }

        sqlite3_stmt *metaStmt = NULL;
        BOOL validMeta = (sqlite3_prepare_v2(srcDb, "SELECT format,version,uuid,model,revision FROM darling_metadata", -1, &metaStmt, NULL) == SQLITE_OK &&
                          sqlite3_step(metaStmt) == SQLITE_ROW &&
                          [columnString(metaStmt, 0) isEqual:@"DarlingCoreData"] &&
                          sqlite3_column_int(metaStmt, 1) == 1);
        NSString *uuid = validMeta ? [[columnString(metaStmt, 2) copy] autorelease] : nil;
        const void *blob = validMeta ? sqlite3_column_blob(metaStmt, 3) : NULL;
        int blobLen = validMeta ? sqlite3_column_bytes(metaStmt, 3) : 0;
        NSData *desc = (validMeta && (blob || blobLen == 0)) ? [NSData dataWithBytes:(blob ?: "") length:blobLen] : nil;
        long long rev = validMeta ? sqlite3_column_int64(metaStmt, 4) : 0;
        validMeta = validMeta && [uuid length] && [desc isEqual:_modelDescription] && sqlite3_step(metaStmt) == SQLITE_DONE;
        sqlite3_finalize(metaStmt);
        if (!validMeta) {
            sqlite3_close(srcDb);
            return storeError(error, NSPersistentStoreIncompatibleSchemaError);
        }

        NSMutableDictionary *newCounters = [[NSMutableDictionary alloc] init];
        sqlite3_stmt *counters = NULL;
        int cStatus = sqlite3_prepare_v2(srcDb, "SELECT entity,last FROM darling_counters", -1, &counters, NULL);
        if (cStatus == SQLITE_OK) {
            while ((cStatus = sqlite3_step(counters)) == SQLITE_ROW) {
                NSString *entityName = columnString(counters, 0);
                if (entityName) [newCounters setObject:[NSNumber numberWithLongLong:sqlite3_column_int64(counters, 1)] forKey:entityName];
            }
        }
        sqlite3_finalize(counters);
        if (cStatus != SQLITE_DONE) {
            [newCounters release];
            sqlite3_close(srcDb);
            return storeError(error, NSPersistentStoreOpenError);
        }

        // Validate rows against srcDb with a fresh objectID table before overwriting _database.
        sqlite3 *savedDb = _database;
        NSMutableDictionary *savedOIDTable = _objectIDTable;
        NSMutableDictionary *savedLastNumbers = _lastNumbers;
        NSString *savedId = [[self identifier] copy];
        NSDictionary *savedMeta = [[self metadata] copy];
        NSMutableDictionary *newOIDTable = [[NSMutableDictionary alloc] init];
        _database = srcDb;
        _objectIDTable = newOIDTable;
        _lastNumbers = newCounters;
        [self setIdentifier:uuid];
        NSDictionary *nodes = nil;
        BOOL threw = YES;
        @try {
            nodes = [self _readNodes:error];
            threw = NO;
        } @finally {
            _database = savedDb;
            if (threw) {
                sqlite3_close(srcDb);
                _objectIDTable = savedOIDTable;
                _lastNumbers = savedLastNumbers;
                [self setIdentifier:savedId];
                [self setMetadata:savedMeta];
                [savedId release];
                [savedMeta release];
                [newOIDTable release];
                [newCounters release];
            }
        }

        BOOL ok = (nodes != nil) && performSQLiteBackup(srcDb, _database);
        sqlite3_close(srcDb);
        if (!ok) {
            _objectIDTable = savedOIDTable;
            _lastNumbers = savedLastNumbers;
            [self setIdentifier:savedId];
            [self setMetadata:savedMeta];
            [savedId release];
            [savedMeta release];
            [newOIDTable release];
            [newCounters release];
            return (nodes == nil) ? NO : storeError(error, NSPersistentStoreOperationError);
        }

        _revision = rev;
        [self setMetadata:storeMetadata(_database, uuid)];
        [self _installNodes:nodes];
        [savedOIDTable release];
        [savedLastNumbers release];
        [savedId release];
        [savedMeta release];
        return YES;
    }
}

- (NSString *)type { return NSSQLiteStoreType; }

- (void)dealloc {
    sqlite3_close(_database);
    [_modelDescription release];
    [_oldModelDescription release];
    [_selectedEntities release];
    [_lastNumbers release];
    [super dealloc];
}

- (BOOL)_execute:(const char *)sql {
    return sqlite3_exec(_database, sql, NULL, NULL, NULL) == SQLITE_OK;
}

- (sqlite3_stmt *)_prepare:(const char *)sql {
    sqlite3_stmt *statement = NULL;
    if (sqlite3_prepare_v2(_database, sql, -1, &statement, NULL) != SQLITE_OK) {
        sqlite3_finalize(statement);
        return NULL;
    }
    return statement;
}

- (BOOL)_describeModel:(NSError **)error {
    NSManagedObjectModel *model = [[self persistentStoreCoordinator] managedObjectModel];
    NSArray *entities = [model entitiesForConfiguration:[self configurationName]];
    if (!entities || ![entities count]) return storeError(error, NSPersistentStoreIncompatibleSchemaError);
    _selectedEntities = [entities copy];
    NSMutableArray *description = [NSMutableArray array], *oldDescription = [NSMutableArray array];
    NSArray *names = [[[NSDictionary dictionaryWithObjects:entities forKeys:[entities valueForKey:@"name"]] allKeys] sortedArrayUsingSelector:@selector(compare:)];
    struct stat metadata;
    BOOL existing = [[self URL] isFileURL] && stat([[[self URL] path] fileSystemRepresentation], &metadata) == 0;
    for (NSString *name in names) {
        NSEntityDescription *entity = [[model entitiesByName] objectForKey:name];
        NSMutableArray *properties = [NSMutableArray array], *oldProperties = [NSMutableArray array];
        // Inherited properties are described with their own entity only, so a store written before sub-entities had
        // copies of them still opens. A new store also checks them, as the configuration may lack the parent. An
        // existing one is not refused for them: saving an object fails if it sets what the store cannot hold.
        NSDictionary *own = [entity _ownPropertiesByName];
        NSDictionary *checked = existing ? own : [entity propertiesByName];
        for (NSString *key in [[checked allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            NSPropertyDescription *property = [checked objectForKey:key];
            NSMutableArray *item = [NSMutableArray arrayWithObjects:key, [NSNumber numberWithBool:[property isOptional]], [NSNumber numberWithBool:[property isTransient]], nil];
            if ([property isKindOfClass:[NSAttributeDescription class]]) {
                NSAttributeType type = [(NSAttributeDescription *)property attributeType];
                switch (type) {
                    case NSStringAttributeType: case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType:
                    case NSBooleanAttributeType: case NSFloatAttributeType: case NSDoubleAttributeType: case NSDateAttributeType:
                    case NSBinaryDataAttributeType: case NSURIAttributeType: case NSTransformableAttributeType: case NSDecimalAttributeType: break;
                    default: return storeError(error, NSPersistentStoreIncompatibleSchemaError);
                }
                [item addObject:@"attribute"];
                [item addObject:[NSNumber numberWithUnsignedInteger:type]];
                id defaultValue = [(NSAttributeDescription *)property defaultValue];
                if ([defaultValue isKindOfClass:[NSURL class]]) defaultValue = [defaultValue absoluteString];
                // A property list would hold a decimal as a double.
                if (type == NSDecimalAttributeType && defaultValue) {
                    NSDecimal decimal = [defaultValue decimalValue];
                    defaultValue = NSDecimalString(&decimal, nil);
                }
                // The default of a transformable attribute need not be a property list: its transformer stands for it.
                if (type == NSTransformableAttributeType) defaultValue = [(NSAttributeDescription *)property valueTransformerName];
                [item addObject:defaultValue ?: [NSArray array]];
            } else if ([property isKindOfClass:[NSRelationshipDescription class]]) {
                NSRelationshipDescription *relationship = (NSRelationshipDescription *)property;
                NSRelationshipDescription *inverse = [relationship inverseRelationship];
                // Each object keeps the edges of its own side, so relationships without an inverse and many-to-many
                // ones are stored alike. Optionality, counts and delete rules are the context's to enforce.
                if ([property isTransient] || ![entities containsObject:[relationship destinationEntity]])
                    return storeError(error, NSPersistentStoreIncompatibleSchemaError);
                [item addObjectsFromArray:[NSArray arrayWithObjects: @"relationship", [[relationship destinationEntity] name], [inverse name] ?: @"", [NSNumber numberWithUnsignedInteger:[relationship maxCount]], nil]];
            } else return storeError(error, NSPersistentStoreIncompatibleSchemaError);
            if (![own objectForKey:key]) continue;
            [properties addObject:item];
            if ([property isKindOfClass:[NSRelationshipDescription class]] && ![property _optionalWasSet]) {
                NSMutableArray *oldItem = [NSMutableArray arrayWithArray:item];
                [oldItem replaceObjectAtIndex:1 withObject:[NSNumber numberWithBool:NO]];
                [oldProperties addObject:oldItem];
            } else
                [oldProperties addObject:item];
        }
        [description addObject:[NSArray arrayWithObjects: name, [entity managedObjectClassName], properties, nil]];
        [oldDescription addObject:[NSArray arrayWithObjects: name, [entity managedObjectClassName], oldProperties, nil]];
    }
    _modelDescription = [[NSPropertyListSerialization dataWithPropertyList:description format:NSPropertyListBinaryFormat_v1_0 options:0 error:error] retain];
    _oldModelDescription = [[NSPropertyListSerialization dataWithPropertyList:oldDescription format:NSPropertyListBinaryFormat_v1_0 options:0 error:error] retain];
    return _modelDescription != nil && _oldModelDescription != nil;
}

- (NSDictionary *)_readNodes:(NSError **)error {
    NSMutableDictionary *nodes = [NSMutableDictionary dictionary];
    NSMutableDictionary *caches = [NSMutableDictionary dictionary];
    NSManagedObjectModel *model = [[self persistentStoreCoordinator] managedObjectModel];
    sqlite3_stmt *statement = [self _prepare:"SELECT identifier,entity FROM darling_objects"];
    if (!statement) { storeError(error, NSPersistentStoreOpenError); return nil; }
    int status;
    while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
        NSString *reference = columnString(statement, 0);
        NSEntityDescription *entity = [[model entitiesByName] objectForKey:columnString(statement, 1)];
        NSNumber *number = [_selectedEntities containsObject:entity] ? numberFromRowKey(reference, [entity name]) : nil;
        if (!number) { status = SQLITE_CORRUPT; break; }
        NSNumber *last = [_lastNumbers objectForKey:[entity name]];
        if (!last || [last longLongValue] < [number longLongValue]) [_lastNumbers setObject:number forKey:[entity name]];
        NSManagedObjectID *objectID = [self objectIDForEntity:entity referenceObject:number];
        NSAtomicStoreCacheNode *node = [[[NSAtomicStoreCacheNode alloc] initWithObjectID:objectID] autorelease];
        [nodes setObject:node forKey:reference];
        [caches setObject:[NSMutableDictionary dictionary] forKey:reference];
    }
    sqlite3_finalize(statement);
    if (status != SQLITE_DONE) { storeError(error, NSPersistentStoreOpenError); return nil; }
    statement = [self _prepare:"SELECT object,key,kind,integer_value,real_value,bytes_value FROM darling_values"];
    if (!statement) { storeError(error, NSPersistentStoreOpenError); return nil; }
    while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
        NSString *reference = columnString(statement, 0), *key = columnString(statement, 1);
        NSAtomicStoreCacheNode *node = [nodes objectForKey:reference];
        NSAttributeDescription *attribute = [[[[node objectID] entity] attributesByName] objectForKey:key];
        NSAttributeType type = sqlite3_column_int(statement, 2);
        id value = nil;
        if (!attribute || [attribute attributeType] != type || [attribute isTransient]) { status = SQLITE_CORRUPT; break; }
        switch (type) {
            case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType:
                value = [NSNumber numberWithLongLong:sqlite3_column_int64(statement, 3)]; break;
            case NSBooleanAttributeType: value = [NSNumber numberWithBool:sqlite3_column_int64(statement, 3) != 0]; break;
            case NSFloatAttributeType: value = [NSNumber numberWithFloat:sqlite3_column_double(statement, 4)]; break;
            case NSDoubleAttributeType: value = [NSNumber numberWithDouble:sqlite3_column_double(statement, 4)]; break;
            case NSDateAttributeType: value = [NSDate dateWithTimeIntervalSinceReferenceDate:sqlite3_column_double(statement, 4)]; break;
            case NSBinaryDataAttributeType: value = [NSData dataWithBytes:sqlite3_column_blob(statement, 5) length:sqlite3_column_bytes(statement, 5)]; break;
            case NSStringAttributeType: value = columnString(statement, 5); break;
            case NSDecimalAttributeType:
                value = decimalFromBytes(sqlite3_column_blob(statement, 5), sqlite3_column_bytes(statement, 5));
                break;
            case NSURIAttributeType: value = [NSURL URLWithString:columnString(statement, 5)]; break;
            case NSTransformableAttributeType:
                value = transformedFromData(attribute, [NSData dataWithBytes:sqlite3_column_blob(statement, 5) length:sqlite3_column_bytes(statement, 5)]);
                break;
            default: break;
        }
        // A transformer may refuse data it can't turn into a value (a class that isn't allowed): the value is nil then.
        if (!value && type == NSTransformableAttributeType) continue;
        if (!value) { status = SQLITE_CORRUPT; break; }
        [[caches objectForKey:reference] setObject:value forKey:key];
    }
    sqlite3_finalize(statement);
    if (status != SQLITE_DONE) { storeError(error, NSPersistentStoreOpenError); return nil; }
    statement = [self _prepare:"SELECT source,key,target FROM darling_edges"];
    if (!statement) { storeError(error, NSPersistentStoreOpenError); return nil; }
    while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
        NSString *source = columnString(statement, 0), *key = columnString(statement, 1);
        NSAtomicStoreCacheNode *node = [nodes objectForKey:source], *target = [nodes objectForKey:columnString(statement, 2)];
        NSRelationshipDescription *relationship = [[[[node objectID] entity] relationshipsByName] objectForKey:key];
        if (!node || !target || !relationship || ![[[target objectID] entity] _isKindOfEntity:[relationship destinationEntity]]) { status = SQLITE_CORRUPT; break; }
        NSMutableDictionary *cache = [caches objectForKey:source];
        if ([relationship isToMany]) {
            NSMutableSet *set = [cache objectForKey:key];
            if (!set) { set = [NSMutableSet set]; [cache setObject:set forKey:key]; }
            [set addObject:target];
        } else {
            if ([cache objectForKey:key]) { status = SQLITE_CORRUPT; break; }
            [cache setObject:target forKey:key];
        }
    }
    sqlite3_finalize(statement);
    if (status != SQLITE_DONE) { storeError(error, NSPersistentStoreOpenError); return nil; }
    for (NSString *reference in nodes) [[nodes objectForKey:reference] setPropertyCache:[caches objectForKey:reference]];
    return nodes;
}

- (void)_installNodes:(NSDictionary *)nodes {
    [_cacheNodes removeAllObjects];
    [_objectIDToCacheNode removeAllObjects];
    [self addCacheNodes:[NSSet setWithArray:[nodes allValues]]];
}

- (BOOL)_readCache:(NSError **)error {
    NSDictionary *nodes = [self _readNodes:error];
    if (!nodes) return NO;
    [self _installNodes:nodes];
    return YES;
}

- (BOOL)load:(NSError **)error {
    if (![self _describeModel:error]) return NO;
    if (![[self URL] isFileURL]) return storeError(error, NSPersistentStoreOpenError);
    _isReadOnly = [[[self options] objectForKey:NSReadOnlyPersistentStoreOption] boolValue];
    NSString *path = [[self URL] path];
    struct stat metadata;
    BOOL exists = stat([path fileSystemRepresentation], &metadata) == 0;
    if (_isReadOnly && !exists) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:nil];
        return NO;
    }
    if (exists && !S_ISREG(metadata.st_mode)) return storeError(error, NSPersistentStoreOpenError);
    if (exists) {
        int status = storeFormatStatus([path fileSystemRepresentation]);
        if (status != SQLITE_OK)
            return storeError(error, status == SQLITE_ERROR ? NSPersistentStoreIncompatibleSchemaError : NSPersistentStoreOpenError);
    }
    int flags = (_isReadOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) | SQLITE_OPEN_FULLMUTEX;
    if (sqlite3_open_v2([path fileSystemRepresentation], &_database, flags, NULL) != SQLITE_OK) return storeError(error, NSPersistentStoreOpenError);
    if (![self _execute:"PRAGMA foreign_keys=ON"]) return storeError(error, NSPersistentStoreOpenError);
    [_lastNumbers release];
    _lastNumbers = [[NSMutableDictionary alloc] init];
    if (!exists) {
        if (![self _execute:"BEGIN IMMEDIATE"] ||
            ![self _execute:"CREATE TABLE darling_metadata(format TEXT NOT NULL,version INTEGER NOT NULL,uuid TEXT NOT NULL,model BLOB NOT NULL,revision INTEGER NOT NULL); CREATE TABLE darling_objects(identifier TEXT PRIMARY KEY,entity TEXT NOT NULL,revision INTEGER NOT NULL); CREATE TABLE darling_values(object TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,key TEXT NOT NULL,kind INTEGER NOT NULL,integer_value INTEGER,real_value REAL,bytes_value BLOB,PRIMARY KEY(object,key)); CREATE TABLE darling_edges(source TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,key TEXT NOT NULL,target TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,PRIMARY KEY(source,key,target)); CREATE TABLE darling_counters(entity TEXT PRIMARY KEY,last INTEGER NOT NULL)"]) {
            [self _execute:"ROLLBACK"]; return storeError(error, NSPersistentStoreOpenError);
        }
        sqlite3_stmt *statement = [self _prepare:"INSERT INTO darling_metadata VALUES('DarlingCoreData',1,?,?,0)"];
        BOOL success = statement && bindString(statement, 1, [self identifier]) == SQLITE_OK &&
            sqlite3_bind_blob(statement, 2, [_modelDescription bytes], (int)[_modelDescription length], SQLITE_TRANSIENT) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
        sqlite3_finalize(statement);
        NSDictionary *hashes = [[[self persistentStoreCoordinator] managedObjectModel] entityVersionHashesByName];
        success = success && [self _execute:"CREATE TABLE darling_version_hashes(entity TEXT PRIMARY KEY,hash BLOB NOT NULL)"];
        for (NSEntityDescription *entity in _selectedEntities) {
            sqlite3_stmt *insert = success ? [self _prepare:"INSERT INTO darling_version_hashes VALUES(?,?)"] : NULL;
            NSData *hash = [hashes objectForKey:[entity name]];
            success = insert && bindString(insert, 1, [entity name]) == SQLITE_OK &&
                sqlite3_bind_blob(insert, 2, [hash bytes], (int)[hash length], SQLITE_TRANSIENT) == SQLITE_OK && sqlite3_step(insert) == SQLITE_DONE;
            sqlite3_finalize(insert);
        }
        NSDictionary *nodes = success ? [self _readNodes:error] : nil;
        if (!nodes || ![self _execute:"COMMIT"]) { [self _execute:"ROLLBACK"]; return storeError(error, NSPersistentStoreOpenError); }
    }
    sqlite3_stmt *statement = [self _prepare:"SELECT format,version,uuid,model,revision FROM darling_metadata"];
    // a file that is no database at all cannot be opened
    if (!statement) return storeError(error, sqlite3_errcode(_database) == SQLITE_ERROR
                                                     ? NSPersistentStoreIncompatibleSchemaError : NSPersistentStoreOpenError);
    BOOL valid = sqlite3_step(statement) == SQLITE_ROW && [columnString(statement, 0) isEqual:@"DarlingCoreData"] && sqlite3_column_int(statement, 1) == 1;
    NSString *uuid = valid ? [[columnString(statement, 2) copy] autorelease] : nil;
    NSData *description = valid ? [NSData dataWithBytes:sqlite3_column_blob(statement, 3) length:sqlite3_column_bytes(statement, 3)] : nil;
    _revision = valid ? sqlite3_column_int64(statement, 4) : 0;
    valid = valid && [uuid length] && ([description isEqual:_modelDescription] || [description isEqual:_oldModelDescription]) && sqlite3_step(statement) == SQLITE_DONE;
    sqlite3_finalize(statement);
    if (!valid) return storeError(error, NSPersistentStoreIncompatibleSchemaError);
    // only now is the file known to be a store of this model, and may be written
    if (!_isReadOnly && ![self _execute:"CREATE TABLE IF NOT EXISTS darling_counters(entity TEXT PRIMARY KEY,last INTEGER NOT NULL)"])
        return storeError(error, NSPersistentStoreOpenError);
    // Numbers of deleted objects are not handed out again, so the highest number ever used is kept.
    sqlite3_stmt *counters = [self _prepare:"SELECT entity,last FROM darling_counters"];
    while (counters && sqlite3_step(counters) == SQLITE_ROW) {
        NSString *entityName = columnString(counters, 0);
        if (entityName) [_lastNumbers setObject:[NSNumber numberWithLongLong:sqlite3_column_int64(counters, 1)] forKey:entityName];
    }
    sqlite3_finalize(counters);
    [self setIdentifier:uuid];
    [self setMetadata:storeMetadata(_database, uuid)];
    return [self _readCache:error];
}

- newReferenceObjectForManagedObject:(NSManagedObject *)object {
    NSString *name = [[object entity] name];
    long long next = [[_lastNumbers objectForKey:name] longLongValue] + 1;
    NSNumber *number = [NSNumber numberWithLongLong:next];
    [_lastNumbers setObject:number forKey:name];
    return [number retain];
}

- (long long)_versionForObjectID:(NSManagedObjectID *)objectID {
    @synchronized(self) {
        sqlite3_stmt *statement = [self _prepare:"SELECT revision FROM darling_objects WHERE identifier=?"];
        long long version = -1;
        if (statement && bindString(statement, 1, rowKeyForObjectID(objectID)) == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW)
            version = sqlite3_column_int64(statement, 0);
        sqlite3_finalize(statement);
        return version;
    }
}

- (BOOL)_bindValue:(id)value attribute:(NSAttributeDescription *)attribute statement:(sqlite3_stmt *)statement {
    NSAttributeType type = [attribute attributeType];
    sqlite3_bind_int(statement, 3, type);
    if (!value) return [attribute isOptional];
    long long integer;
    double real;
    NSData *bytes = nil;
    switch (type) {
        case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType: case NSBooleanAttributeType:
            if (![value isKindOfClass:[NSNumber class]]) return NO;
            integer = [value longLongValue];
            if ((type == NSInteger16AttributeType && (integer < INT16_MIN || integer > INT16_MAX)) ||
                (type == NSInteger32AttributeType && (integer < INT32_MIN || integer > INT32_MAX)) ||
                (type == NSBooleanAttributeType && integer != 0 && integer != 1)) return NO;
            return sqlite3_bind_int64(statement, 4, integer) == SQLITE_OK;
        case NSFloatAttributeType: case NSDoubleAttributeType:
            if (![value isKindOfClass:[NSNumber class]]) return NO;
            real = type == NSFloatAttributeType ? [value floatValue] : [value doubleValue];
            if (!isfinite(real)) return NO;
            return sqlite3_bind_double(statement, 5, real) == SQLITE_OK;
        case NSDateAttributeType:
            if (![value isKindOfClass:[NSDate class]] || !isfinite(real = [value timeIntervalSinceReferenceDate])) return NO;
            return sqlite3_bind_double(statement, 5, real) == SQLITE_OK;
        case NSStringAttributeType:
            if (![value isKindOfClass:[NSString class]]) return NO;
            bytes = [value dataUsingEncoding:NSUTF8StringEncoding]; break;
        case NSDecimalAttributeType: {
            // The NSDecimal itself: neither column type of a number holds all its digits.
            if (![value isKindOfClass:[NSNumber class]]) return NO;
            NSDecimal decimal = [value decimalValue];
            if (NSDecimalIsNotANumber(&decimal)) return NO;
            // -decimalValue of a plain number cuts what is beyond the range of a decimal.
            if (![value isKindOfClass:[NSDecimalNumber class]]) {
                real = [value doubleValue];
                if (!isfinite(real) || !(fabs([[NSDecimalNumber decimalNumberWithDecimal:decimal] doubleValue] - real) <= fabs(real) * 1e-12)) return NO;
            }
            bytes = dataFromDecimal(decimal); break;
        }
        case NSURIAttributeType:
            if (![value isKindOfClass:[NSURL class]] || ![[value scheme] length]) return NO;
            bytes = [[value absoluteString] dataUsingEncoding:NSUTF8StringEncoding]; break;
        case NSBinaryDataAttributeType:
            if (![value isKindOfClass:[NSData class]]) return NO;
            bytes = value; break;
        case NSTransformableAttributeType:
            bytes = dataFromTransformed(attribute, value); break;
        default: return NO;
    }
    return bytes && [bytes length] <= INT_MAX && sqlite3_bind_blob(statement, 6, [bytes length] ? [bytes bytes] : "", (int)[bytes length], SQLITE_TRANSIENT) == SQLITE_OK;
}

static BOOL mergePolicyTypeForPolicy(id policy, NSMergePolicyType *outType) {
    if (![policy isMemberOfClass:[NSMergePolicy class]]) return NO;
    *outType = [(NSMergePolicy *)policy mergeType];
    return YES;
}

- (BOOL)_writeObject:(NSManagedObject *)object inserted:(BOOL)inserted {
    NSString *reference = rowKeyForObjectID([object objectID]);
    sqlite3_stmt *statement = [self _prepare:inserted ? "INSERT INTO darling_objects VALUES(?,?,?)" : "SELECT entity,revision FROM darling_objects WHERE identifier=?"];
    BOOL success = statement && bindString(statement, 1, reference) == SQLITE_OK;
    if (inserted) success = success && bindString(statement, 2, [[object entity] name]) == SQLITE_OK && sqlite3_bind_int64(statement, 3, _revision + 1) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
    else success = success && sqlite3_step(statement) == SQLITE_ROW && [columnString(statement, 0) isEqual:[[object entity] name]];
    NSMergePolicyType policyType = NSErrorMergePolicyType;
    BOOL objectTrump = !inserted && mergePolicyTypeForPolicy([[object managedObjectContext] mergePolicy], &policyType) && policyType == NSMergeByPropertyObjectTrumpMergePolicyType;
    if (success && !inserted && !objectTrump && sqlite3_column_int64(statement, 1) != [object _storeVersion]) success = NO;
    sqlite3_finalize(statement);
    if (!success) return NO;
    if (!inserted) {
        statement = [self _prepare:"UPDATE darling_objects SET revision=? WHERE identifier=?"];
        success = statement && sqlite3_bind_int64(statement, 1, _revision + 1) == SQLITE_OK && bindString(statement, 2, reference) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
        sqlite3_finalize(statement);
        if (!success) return NO;
    }
    const char *deletions[] = {"DELETE FROM darling_values WHERE object=?", "DELETE FROM darling_edges WHERE source=?"};
    for (NSUInteger index = 0; index < 2; index++) {
        statement = [self _prepare:deletions[index]];
        success = statement && bindString(statement, 1, reference) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
        sqlite3_finalize(statement);
        if (!success) return NO;
    }
    for (NSAttributeDescription *attribute in [[[object entity] attributesByName] allValues]) {
        if ([attribute isTransient]) continue;
        NSString *key = [attribute name];
        id value = !inserted && objectTrump && ![[object _changedIDs] objectForKey:key] ? [[self cacheNodeForObjectID:[object objectID]] valueForKey:key] : [object primitiveValueForKey:key];
        if (!value && [attribute isOptional]) continue;
        statement = [self _prepare:"INSERT INTO darling_values VALUES(?,?,?,?,?,?)"];
        success = statement && bindString(statement, 1, reference) == SQLITE_OK && bindString(statement, 2, [attribute name]) == SQLITE_OK && [self _bindValue:value attribute:attribute statement:statement] && sqlite3_step(statement) == SQLITE_DONE;
        sqlite3_finalize(statement);
        if (!success) return NO;
    }
    for (NSRelationshipDescription *relationship in [[[object entity] relationshipsByName] allValues]) {
        NSString *key = [relationship name];
        id value = [object _primitiveIDsForKey:key];
        if (!inserted && objectTrump && ![[object _changedIDs] objectForKey:key]) {
            id cacheValue = [[self cacheNodeForObjectID:[object objectID]] valueForKey:key];
            if ([relationship isToMany]) {
                NSMutableSet *ids = [NSMutableSet set];
                for (NSAtomicStoreCacheNode *node in cacheValue) [ids addObject:[node objectID]];
                value = ids;
            } else value = [cacheValue objectID];
        }
        value = [[object managedObjectContext] _storableIDs:value];
        NSSet *targets = [relationship isToMany] ? value : (value ? [NSSet setWithObject:value] : [NSSet set]);
        for (NSManagedObjectID *target in targets) {
            if ([target isTemporaryID] || [target persistentStore] != self || ![[target entity] _isKindOfEntity:[relationship destinationEntity]]) return NO;
            statement = [self _prepare:"INSERT INTO darling_edges VALUES(?,?,?)"];
            success = statement && bindString(statement, 1, reference) == SQLITE_OK && bindString(statement, 2, [relationship name]) == SQLITE_OK && bindString(statement, 3, rowKeyForObjectID(target)) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
            sqlite3_finalize(statement);
            if (!success) return NO;
        }
    }
    return YES;
}

- (BOOL)_commitInserted:(NSSet *)inserted updated:(NSSet *)updated deleted:(NSSet *)deleted error:(NSError **)error {
    @synchronized(self) {
        for (NSManagedObject *object in updated) {
            NSMergePolicyType policyType = NSErrorMergePolicyType;
            if (!mergePolicyTypeForPolicy([[object managedObjectContext] mergePolicy], &policyType) ||
                (policyType != NSErrorMergePolicyType && policyType != NSMergeByPropertyObjectTrumpMergePolicyType))
                return storeError(error, NSPersistentStoreOperationError);
        }
        if (_isReadOnly || ![self _execute:"BEGIN IMMEDIATE"]) return storeError(error, NSPersistentStoreSaveError);
        sqlite3_stmt *statement = [self _prepare:"UPDATE darling_metadata SET revision=revision+1 WHERE revision=?"];
        BOOL success = statement && sqlite3_bind_int64(statement, 1, _revision) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(_database) == 1;
        sqlite3_finalize(statement);
        // All new IDs must exist before inserting references between new objects.
        if (success) [self _execute:"PRAGMA defer_foreign_keys=ON"];
        for (NSManagedObject *object in inserted) {
            if ([deleted containsObject:object]) continue;
            if (success) success = [self _writeObject:object inserted:YES];
        }
        for (NSManagedObject *object in updated) {
            if ([inserted containsObject:object] || [deleted containsObject:object]) continue;
            if (success) success = [self _writeObject:object inserted:NO];
        }
        for (NSManagedObject *object in deleted) {
            if ([inserted containsObject:object]) continue;
            statement = success ? [self _prepare:"DELETE FROM darling_objects WHERE identifier=? AND revision=?"] : NULL;
            if (success) success = statement && bindString(statement, 1, rowKeyForObjectID([object objectID])) == SQLITE_OK && sqlite3_bind_int64(statement, 2, [object _storeVersion]) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
            BOOL missed = success && sqlite3_changes(_database) != 1;
            sqlite3_finalize(statement);
            // A row that is gone already is what was asked for; one with another revision is a conflict.
            if (missed) {
                statement = [self _prepare:"SELECT 1 FROM darling_objects WHERE identifier=?"];
                success = statement && bindString(statement, 1, rowKeyForObjectID([object objectID])) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
                sqlite3_finalize(statement);
            }
        }
        // Metadata set on the store since it was opened is saved with the objects.
        if (success) success = writeUserMetadata(_database, [self metadata]);
        for (NSString *name in [_lastNumbers allKeys]) {
            if (!success) break;
            statement = [self _prepare:"INSERT OR REPLACE INTO darling_counters VALUES(?,?)"];
            success = statement && bindString(statement, 1, name) == SQLITE_OK &&
                sqlite3_bind_int64(statement, 2, [[_lastNumbers objectForKey:name] longLongValue]) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
            sqlite3_finalize(statement);
        }
        NSDictionary *nodes = success ? [self _readNodes:error] : nil;
        if (!nodes || ![self _execute:"COMMIT"]) {
            [self _execute:"ROLLBACK"];
            return storeError(error, NSPersistentStoreSaveError);
        }
        _revision++;
        [self _installNodes:nodes];
        return YES;
    }
}

- (BOOL)save:(NSError **)error { return storeError(error, NSPersistentStoreOperationError); }
@end
