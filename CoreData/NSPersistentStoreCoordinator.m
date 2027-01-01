/* Copyright (c)2008 Dan Knapp

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import "NSInMemoryPersistentStore.h"
#import "NSManagedObjectModel-Private.h"
#import "NSManagedObjectID-Private.h"
#import "NSXMLPersistentStore.h"
#import "NSSQLitePersistentStore.h"
#import "NSManagedObjectContext-Private.h"
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSCoreDataAdditions.h>
#import <CoreData/NSManagedObjectContext.h>
#import <Foundation/NSException.h>
#import <CoreData/NSManagedObject.h>
#import <CoreData/CoreDataErrors.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import <Foundation/NSRaise.h>
#include <errno.h>
#include <limits.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#if __BLOCKS__
#include <dispatch/dispatch.h>
#endif

NSString *const NSStoreTypeKey = @"NSStoreType";
NSString *const NSStoreUUIDKey = @"NSStoreUUID";

NSString *const NSXMLStoreType = @"XML";
NSString *const NSInMemoryStoreType = @"InMemory";
NSString *const NSSQLiteStoreType = @"SQLite";
NSString *const NSBinaryStoreType = @"Binary";
NSString *const NSMigratePersistentStoresAutomaticallyOption =
        @"NSMigratePersistentStoresAutomaticallyOption";

NSString *const NSPersistentStoreCoordinatorStoresDidChangeNotification =
        @"NSPersistentStoreCoordinatorStoresDidChangeNotification";
NSString *const NSAddedPersistentStoresKey = @"NSAddedPersistentStoresKey";
NSString *const NSRemovedPersistentStoresKey = @"NSRemovedPersistentStoresKey";
NSString *const NSUUIDChangedPersistentStoresKey =
        @"NSUUIDChangedPersistentStoresKey";

NSString *const NSPersistentStoreSaveConflictsErrorKey = @"conflictList";

NSString *const NSInferMappingModelAutomaticallyOption =
        @"NSInferMappingModelAutomaticallyOption";
NSString *const NSReadOnlyPersistentStoreOption =
        @"NSReadOnlyPersistentStoreOption";
NSString *const NSSQLiteManualVacuumOption = @"NSSQLiteManualVacuumOption";
NSString *const NSSQLitePragmasOption = @"NSSQLitePragmasOption";
NSString *const NSPersistentStoreTimeoutOption = @"NSPersistentStoreTimeoutOption";
NSString *const NSStoreModelVersionHashesKey = @"NSStoreModelVersionHashes";
NSString *const NSStoreModelVersionIdentifiersKey = @"NSStoreModelVersionIdentifiers";
NSString *const NSPersistentStoreConnectionPoolMaxSizeKey = @"NSPersistentStoreConnectionPoolMaxSize";

@interface NSPersistentStore (DarlingDetach)
- (void) _detachFromCoordinator;
@end

static BOOL coordinatorError(NSError **error, NSInteger code) {
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: code userInfo: nil];
    return NO;
}

@interface _NSBinaryPersistentStore : NSInMemoryPersistentStore
@end

@implementation _NSBinaryPersistentStore
- (NSString *) type {
    return NSBinaryStoreType;
}
@end

@implementation NSPersistentStoreCoordinator

static NSMutableDictionary *_storeTypes = nil;

+ (void) initialize {
    if (self == [NSPersistentStoreCoordinator class]) {
        _storeTypes = [NSMutableDictionary new];
        [_storeTypes setObject: [NSInMemoryPersistentStore class]
                        forKey: NSInMemoryStoreType];
        [_storeTypes setObject: [NSSQLitePersistentStore class] forKey: NSSQLiteStoreType];
        [_storeTypes setObject: [NSXMLPersistentStore class]
                        forKey: NSXMLStoreType];
        [_storeTypes setObject: [_NSBinaryPersistentStore class]
                        forKey: NSBinaryStoreType];
    }
}

+ (NSDictionary *) registeredStoreTypes {
    return _storeTypes;
}

+ (void) registerStoreClass: (Class) storeClass
               forStoreType: (NSString *) storeType
{
    [_storeTypes setObject: storeClass forKey: storeType];
}

#if __BLOCKS__
static char CoordinatorQueueKey;
#endif

- initWithManagedObjectModel: (NSManagedObjectModel *) model {
    _lock = [[NSLock alloc] init];
#if __BLOCKS__
    dispatch_queue_t queue = dispatch_queue_create("NSPersistentStoreCoordinator", DISPATCH_QUEUE_SERIAL);
    dispatch_queue_set_specific(queue, &CoordinatorQueueKey, self, NULL);
    _queue = queue;
#endif
    _model = [model retain];
    [_model _setInUse];
    _stores = [[NSMutableArray alloc] init];
    return self;
}

- (void) dealloc {
#if __BLOCKS__
    if (_queue)
        dispatch_release((dispatch_queue_t) _queue);
#endif
    [_lock release];
    [_model release];
    [_stores release];
    [_name release];
    [super dealloc];
}

- (NSString *) name {
    NSString *result;
    @synchronized (self) {
        result = [_name retain];
    }
    return [result autorelease];
}

- (void) setName: (NSString *) value {
    NSString *copied = [value copy];
    NSString *old;
    @synchronized (self) {
        old = _name;
        _name = copied;
    }
    [old release];
}

// QUIRK: the request's entity is not looked up by name here: a fetch request made from a name raises
// NSObjectInaccessibleException, an asynchronous fetch NSInvalidArgumentException, and a fetch gives a plain array.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/coredata-execute-request.m
- (id) executeRequest: (NSPersistentStoreRequest *) request
          withContext: (NSManagedObjectContext *) context
                error: (NSError **) error
{
    if ([request isKindOfClass: [NSFetchRequest class]]) {
        [(NSFetchRequest *) request entity];
        return [context executeFetchRequest: (NSFetchRequest *) request error: error];
    }
#if __BLOCKS__ // the ppc slice has no asynchronous fetches
    if ([request isKindOfClass: [NSAsynchronousFetchRequest class]])
        [NSException raise: NSInvalidArgumentException
                    format: @"a persistent store coordinator takes no asynchronous fetch request"];
#endif
    return [context _executeRequest: request error: error];
}

- (NSManagedObjectModel *) managedObjectModel {
    return _model;
}

- (NSPersistentStore *) addPersistentStoreWithType: (NSString *) storeType
                                     configuration: (NSString *) configuration
                                               URL: (NSURL *) storeURL
                                           options: (NSDictionary *) options
                                             error: (NSError **) error
{
    /* It appears that this method will determine the store type if it is nil */
    if (storeType == nil) {

        for (Class class in [_storeTypes allValues]) {
            NSDictionary *metadata =
                    [class metadataForPersistentStoreWithURL: storeURL
                                                       error: nil];
            if ((storeType = [metadata objectForKey: NSStoreTypeKey]) != nil)
                break;
        }
    }

    if (storeType == nil) {
        if (error != NULL)
            *error = [NSError
                    errorWithDomain: NSCocoaErrorDomain
                               code: NSPersistentStoreInvalidTypeError
                           userInfo: [NSDictionary
                                             dictionaryWithObject:
                                                     @"unknown or nil storeType argument or otherwise unable to infer storeType argument.  Inference requires an existing file with valid metadata."
                                                           forKey: @"message"]];
        return nil;
    }

    Class class = [[[self class] registeredStoreTypes] objectForKey: storeType];
    if (class == Nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"Unsupported store type."];
    if (storeURL == nil && [storeType isEqual: NSSQLiteStoreType])
        [NSException raise: NSInvalidArgumentException
                    format: @"Cannot create an SQL store with a nil URL."];
    /* File-backed stores need a file URL; the in-memory store takes any URL. */
    if ([storeType isEqual: NSXMLStoreType] ||
        [storeType isEqual: NSSQLiteStoreType]) {
        if (storeURL != nil && ![storeURL isFileURL])
            [NSException raise: NSInvalidArgumentException
                        format: @"CoreData %@ stores only support file URLs (got %@).",
                                [storeType isEqual: NSXMLStoreType] ? @"XML" : @"SQL",
                                storeURL];
    }
    NSAtomicStore *store = [[[class alloc]
            initWithPersistentStoreCoordinator: self
                             configurationName: configuration
                                           URL: storeURL
                                       options: options] autorelease];

    if (![store load: error])
        return nil;

    @synchronized (self) {
        [_stores addObject: store];
    }

    return store;
}

- (BOOL) setURL: (NSURL *) url forPersistentStore: (NSPersistentStore *) store {
    [store setURL: url];
    return YES;
}

- (BOOL) removePersistentStore: (NSPersistentStore *) store
                         error: (NSError **) error
{
    // A store of another coordinator, or one already removed, is left alone.
    @synchronized (self) {
        if ([_stores indexOfObjectIdenticalTo: store] == NSNotFound)
            return coordinatorError(error, NSCoreDataError);
    }

    NSArray *remove = [NSArray arrayWithObject: store];
    NSDictionary *userInfo =
            [NSDictionary dictionaryWithObject: remove
                                        forKey: NSRemovedPersistentStoresKey];

    [store willRemoveFromPersistentStoreCoordinator: self];

    [[NSNotificationCenter defaultCenter]
            postNotificationName:
                    NSPersistentStoreCoordinatorStoresDidChangeNotification
                          object: self
                        userInfo: userInfo];

    @synchronized (self) {
        [store _detachFromCoordinator];
        [_stores removeObjectIdenticalTo: store];
    }

    return YES;
}

- (NSPersistentStore *) migratePersistentStore: (NSPersistentStore *) store
                                         toURL: (NSURL *) URL
                                       options: (NSDictionary *) options
                                      withType: (NSString *) storeType
                                         error: (NSError **) error
{
    NSUnimplementedMethod();
    return nil;
}

static BOOL replaceFileStore(NSURL *destinationURL, NSURL *sourceURL, NSError **error) {
    const char *srcPath = [[sourceURL path] fileSystemRepresentation];
    const char *rawDstPath = [[destinationURL path] fileSystemRepresentation];
    if (!srcPath || !rawDstPath)
        return coordinatorError(error, NSPersistentStoreOperationError);

    struct stat srcSt;
    if (stat(srcPath, &srcSt) != 0 || !S_ISREG(srcSt.st_mode))
        return coordinatorError(error, NSPersistentStoreOpenError);

    char *resolvedDst = NULL;
    const char *dstPath = rawDstPath;
    struct stat lst;
    if (lstat(rawDstPath, &lst) == 0 && S_ISLNK(lst.st_mode)) {
        resolvedDst = realpath(rawDstPath, NULL);
        if (!resolvedDst)
            return coordinatorError(error, NSPersistentStoreOperationError);
        dstPath = resolvedDst;
    }

    struct stat dstSt;
    BOOL dstExists = (stat(dstPath, &dstSt) == 0);
    if (dstExists && !S_ISREG(dstSt.st_mode)) {
        free(resolvedDst);
        return coordinatorError(error, NSPersistentStoreOperationError);
    }
    if (dstExists && srcSt.st_dev == dstSt.st_dev && srcSt.st_ino == dstSt.st_ino) {
        free(resolvedDst);
        return YES;
    }

    int srcFd = open(srcPath, O_RDONLY);
    if (srcFd < 0) {
        free(resolvedDst);
        return coordinatorError(error, NSPersistentStoreOpenError);
    }

    size_t dstLen = strlen(dstPath);
    size_t tmpCap = dstLen + sizeof(".rplXXXXXX");
    char *tmpPath = (char *)malloc(tmpCap);
    if (!tmpPath) {
        close(srcFd);
        free(resolvedDst);
        return coordinatorError(error, NSPersistentStoreOperationError);
    }
    snprintf(tmpPath, tmpCap, "%s.rplXXXXXX", dstPath);

    int dstFd = mkstemp(tmpPath);
    if (dstFd < 0) {
        free(tmpPath);
        close(srcFd);
        free(resolvedDst);
        return coordinatorError(error, NSPersistentStoreOperationError);
    }

    char buf[16384];
    BOOL ok = YES;
    for (;;) {
        ssize_t nread = read(srcFd, buf, sizeof(buf));
        if (nread == 0) break;
        if (nread < 0) {
            if (errno == EINTR) continue;
            ok = NO;
            break;
        }
        ssize_t written = 0;
        while (written < nread) {
            ssize_t nw = write(dstFd, buf + written, (size_t)(nread - written));
            if (nw < 0) {
                if (errno == EINTR) continue;
                ok = NO;
                break;
            }
            written += nw;
        }
        if (!ok) break;
    }

    if (ok && fsync(dstFd) != 0) ok = NO;
    if (close(dstFd) != 0) ok = NO;
    close(srcFd);

    if (ok && dstExists && chmod(tmpPath, dstSt.st_mode & 0777) != 0) ok = NO;

    if (ok && rename(tmpPath, dstPath) == 0) {
        free(tmpPath);
        free(resolvedDst);
        return YES;
    }

    unlink(tmpPath);
    free(tmpPath);
    free(resolvedDst);
    return coordinatorError(error, NSPersistentStoreOperationError);
}

- (NSPersistentStore *) _attachedStoreAtFileURL: (NSURL *) fileURL {
    const char *dstPath = [[fileURL path] fileSystemRepresentation];
    struct stat dstSt;
    BOOL haveDstStat = (dstPath != NULL && stat(dstPath, &dstSt) == 0);
    NSPersistentStore *found = nil;
    @synchronized (self) {
        for (NSPersistentStore *check in _stores) {
            NSURL *checkURL = [check URL];
            if ([checkURL isEqual: fileURL]) {
                found = [check retain];
                break;
            }
            if (haveDstStat && [checkURL isFileURL]) {
                const char *checkPath = [[checkURL path] fileSystemRepresentation];
                struct stat checkSt;
                if (checkPath != NULL && stat(checkPath, &checkSt) == 0 &&
                    checkSt.st_dev == dstSt.st_dev && checkSt.st_ino == dstSt.st_ino) {
                    found = [check retain];
                    break;
                }
            }
        }
    }
    return [found autorelease];
}

- (BOOL) replacePersistentStoreAtURL: (NSURL *) destinationURL
                  destinationOptions: (NSDictionary *) destinationOptions
          withPersistentStoreFromURL: (NSURL *) sourceURL
                       sourceOptions: (NSDictionary *) sourceOptions
                           storeType: (NSString *) storeType
                               error: (NSError **) error
{
    Class storeClass = storeType ? [[[self class] registeredStoreTypes] objectForKey: storeType] : Nil;
    if (storeClass == Nil)
        return coordinatorError(error, NSPersistentStoreInvalidTypeError);
    if ([storeType isEqual: NSInMemoryStoreType])
        return coordinatorError(error, NSPersistentStoreOperationError);
    if ([[destinationOptions objectForKey: NSReadOnlyPersistentStoreOption] boolValue])
        return coordinatorError(error, NSPersistentStoreOperationError);
    if (destinationURL == nil || sourceURL == nil ||
        ![destinationURL isFileURL] || ![sourceURL isFileURL])
        return coordinatorError(error, NSPersistentStoreOperationError);

    NSPersistentStore *attached = [self _attachedStoreAtFileURL: destinationURL];
    if (attached != nil) {
        if (![[attached type] isEqual: storeType])
            return coordinatorError(error, NSPersistentStoreTypeMismatchError);
        // QUIRK: a store that was attached at the replaced URL is no longer one of the coordinator's afterwards; the
        // program adds it again. Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3.
        // Test: coredata-replace-store.m.
        if ([attached isKindOfClass: [NSSQLitePersistentStore class]])
            return [(NSSQLitePersistentStore *)attached _replaceDatabaseFromURL: sourceURL
                                                                 sourceOptions: sourceOptions
                                                                         error: error] &&
                    [self removePersistentStore: attached error: error];
        return coordinatorError(error, NSPersistentStoreOperationError);
    }

    if ([storeClass isSubclassOfClass: [NSSQLitePersistentStore class]]) {
        return [storeClass _replacePersistentStoreAtURL: destinationURL
                                     destinationOptions: destinationOptions
                             withPersistentStoreFromURL: sourceURL
                                          sourceOptions: sourceOptions
                                                  error: error];
    }

    return replaceFileStore(destinationURL, sourceURL, error);
}

// Private on macOS; Notes calls it to back up a store that failed to load.
- (BOOL) _replacePersistentStoreAtURL: (NSURL *) destinationURL
                   destinationOptions: (NSDictionary *) destinationOptions
           withPersistentStoreFromURL: (NSURL *) sourceURL
                        sourceOptions: (NSDictionary *) sourceOptions
                            storeType: (NSString *) storeType
                                error: (NSError **) error
{
    return [self replacePersistentStoreAtURL: destinationURL destinationOptions: destinationOptions
                  withPersistentStoreFromURL: sourceURL sourceOptions: sourceOptions storeType: storeType error: error];
}

- (NSArray *) persistentStores {
    return _stores;
}

- (NSPersistentStore *) persistentStoreForURL: (NSURL *) URL {
    /* This only returns a store if it exists in the coordinator */

    for (NSPersistentStore *check in _stores) {
        if ([[check URL] isEqual: URL])
            return check;
    }

    return nil;
}

- (NSURL *) URLForPersistentStore: (NSPersistentStore *) store {
    return [store URL];
}

#if __BLOCKS__
// Blocks run one at a time on the coordinator's own serial queue. As documented, performBlockAndWait: may be
// called again from a block that is running on that queue: the inner block then runs at once.
- (void) performBlock: (void (^)(void)) block {
    dispatch_async((dispatch_queue_t) _queue, ^{
        @autoreleasepool {
            block();
        }
    });
}

- (void) performBlockAndWait: (void (^)(void)) block {
    void (^work)(void) = ^{
        @autoreleasepool {
            block();
        }
    };
    if (dispatch_get_specific(&CoordinatorQueueKey) == self)
        work();
    else
        dispatch_sync((dispatch_queue_t) _queue, work);
}
#endif /* __BLOCKS__ */

- (void) lock {
    [_lock lock];
}

- (BOOL) tryLock {
    return [_lock tryLock];
}

- (void) unlock {
    [_lock unlock];
}

- (NSDictionary *) metadataForPersistentStore: (NSPersistentStore *) store {
    return [store metadata];
}

- (void) setMetadata: (NSDictionary *) value
        forPersistentStore: (NSPersistentStore *) store
{
    [store setMetadata: value];
}

+ (BOOL) setMetadata: (NSDictionary *) metadata
        forPersistentStoreOfType: (NSString *) storeType
                             URL: (NSURL *) url
                           error: (NSError **) error
{
    Class check = [[self registeredStoreTypes] objectForKey: storeType];

    return [check setMetadata: metadata
            forPersistentStoreWithURL: url
                                error: error];
}

+ (NSDictionary *) metadataForPersistentStoreOfType: (NSString *) storeType
                                                URL: (NSURL *) url
                                              error: (NSError **) error
{
    Class check = [[self registeredStoreTypes] objectForKey: storeType];

    return [check metadataForPersistentStoreWithURL: url error: error];
}

// The forms with options (macOS 10.9) are the same as those without: no option changes how metadata is read or
// written. A store type that is not registered fails with NSPersistentStoreInvalidTypeError.
static Class storeClassOfType(NSString *storeType, NSError **error) {
    Class storeClass = storeType ? [[NSPersistentStoreCoordinator registeredStoreTypes] objectForKey: storeType] : Nil;
    if (storeClass == Nil && error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSPersistentStoreInvalidTypeError userInfo: nil];
    return storeClass;
}

+ (NSDictionary *) metadataForPersistentStoreOfType: (NSString *) storeType
                                                URL: (NSURL *) url
                                            options: (NSDictionary *) options
                                              error: (NSError **) error
{
    Class storeClass = storeClassOfType(storeType, error);
    return [storeClass metadataForPersistentStoreWithURL: url error: error];
}

+ (BOOL) setMetadata: (NSDictionary *) metadata
        forPersistentStoreOfType: (NSString *) storeType
                             URL: (NSURL *) url
                         options: (NSDictionary *) options
                           error: (NSError **) error
{
    Class storeClass = storeClassOfType(storeType, error);
    if (storeClass == Nil)
        return NO;
    return [storeClass setMetadata: metadata forPersistentStoreWithURL: url error: error];
}

static BOOL storeFailure(NSError **error, NSInteger code, NSString *message) {
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: code
                                 userInfo: [NSDictionary dictionaryWithObject: message forKey: NSLocalizedDescriptionKey]];
    return NO;
}

// Whether two paths lead to one file, however they are spelled.
static BOOL sameFile(NSString *path, NSString *other) {
    struct stat first, second;

    return [path isEqualToString: other] ||
           (stat([path fileSystemRepresentation], &first) == 0 && stat([other fileSystemRepresentation], &second) == 0 &&
            first.st_dev == second.st_dev && first.st_ino == second.st_ino);
}

- (BOOL) destroyPersistentStoreAtURL: (NSURL *) url
                            withType: (NSString *) storeType
                             options: (NSDictionary *) options
                               error: (NSError **) error
{
    if ([storeType isEqualToString: NSInMemoryStoreType])
        return YES;
    NSString *path = [url path];
    if (![url isFileURL] || [path length] == 0)
        return storeFailure(error, NSFileWriteInvalidFileNameError, @"A persistent store to destroy needs a file URL.");

    // Through a symbolic link the store is the file it leads to, and SQLite keeps its other files beside that one.
    char resolved[PATH_MAX];
    NSString *real = realpath([path fileSystemRepresentation], resolved) != NULL ? [NSString stringWithUTF8String: resolved] : path;
    NSArray *suffixes = [storeType isEqualToString: NSSQLiteStoreType]
            ? [NSArray arrayWithObjects: @"", @"-journal", @"-wal", @"-shm", nil]
            : [NSArray arrayWithObject: @""];
    // None of the store types is directory based: a directory here is not the store's file.
    for (NSString *suffix in suffixes) {
        struct stat status;
        if (stat([[real stringByAppendingString: suffix] fileSystemRepresentation], &status) == 0 && S_ISDIR(status.st_mode))
            return storeFailure(error, NSFileWriteUnknownError,
                    [NSString stringWithFormat: @"%@ is a directory, not the file of a %@ store.", path, storeType]);
    }

    for (NSPersistentStore *store in [[_stores copy] autorelease])
        if ([[store URL] isFileURL] && sameFile([[store URL] path], path) && ![self removePersistentStore: store error: error])
            return NO;

    NSMutableArray *files = [NSMutableArray array];
    for (NSString *suffix in suffixes)
        [files addObject: [real stringByAppendingString: suffix]];
    struct stat status;
    if (lstat([path fileSystemRepresentation], &status) == 0 && S_ISLNK(status.st_mode))
        [files addObject: path];
    for (NSString *file in files)
        if (unlink([file fileSystemRepresentation]) != 0 && errno != ENOENT)
            return storeFailure(error, NSFileWriteUnknownError,
                    [NSString stringWithFormat: @"Could not remove %@: %s.", file, strerror(errno)]);
    return YES;
}

- (NSPersistentStore *) _persistentStoreWithIdentifier: (NSString *) identifier
{
    for (NSPersistentStore *check in _stores)
        if ([[check identifier] isEqualToString: identifier])
            return check;

    return nil;
}

- (NSPersistentStore *) _persistentStoreForObjectID:
        (NSManagedObjectID *) objectID
{
    NSEntityDescription *entity = [objectID entity];
    NSString *storeIdentifier = [objectID storeIdentifier];
    NSPersistentStore *check =
            [self _persistentStoreWithIdentifier: storeIdentifier];

    if (check != nil)
        return check;

    NSManagedObjectModel *model = [self managedObjectModel];

    if ([_stores count] == 0) {
        [NSException
                 raise: NSInvalidArgumentException
                format: @"-[%@ %s] no persistent stores", [self class], _cmd];
        return nil;
    }

    for (check in _stores) {
        NSString *configurationName = [check configurationName];

        NSArray *entities = [model entitiesForConfiguration:configurationName];
        if ([entities containsObject:entity]) return check;
    }
    return nil;
}

- (NSPersistentStore *) _persistentStoreForObject: (NSManagedObject *) object {
    return [self _persistentStoreForObjectID: [object objectID]];
}

- (NSManagedObjectID *) managedObjectIDForURIRepresentation: (NSURL *) URL {
    NSString *host = [URL host];
    NSString *path = [URL path];
    NSString *component = [path lastPathComponent];
    NSString *entityName =
            [[path stringByDeletingLastPathComponent] lastPathComponent];
    NSManagedObjectModel *model = [self managedObjectModel];
    NSEntityDescription *entity =
            [[model entitiesByName] objectForKey: entityName];

    if (![[URL scheme] isEqualToString: @"x-coredata"] || [host length] == 0 || entity == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"The specified URI is not a valid Core Data URI: %@", URL];

    NSPersistentStore *store = [self _persistentStoreWithIdentifier: host];

    if (![store isKindOfClass: [NSAtomicStore class]])
        return nil;

    id referenceObject = [store _referenceObjectForURIComponent: component];

    if (referenceObject == nil)
        return nil;
    return [(NSAtomicStore *) store objectIDForEntity: entity
                                      referenceObject: referenceObject];
}

@end
