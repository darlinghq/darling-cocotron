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
#import <CoreData/NSManagedObject.h>
#import <CoreData/CoreDataErrors.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import <Foundation/NSRaise.h>
#include <stdio.h>
#include <unistd.h>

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
NSString *const NSStoreModelVersionHashesKey =
        @"NSStoreModelVersionHashesKey";

@implementation NSPersistentStoreCoordinator

static NSMutableDictionary *_storeTypes = nil;

+ (void) initialize {
    if (self == [NSPersistentStoreCoordinator class]) {
        _storeTypes = [NSMutableDictionary new];
        [_storeTypes setObject: [NSInMemoryPersistentStore class]
                        forKey: NSInMemoryStoreType];
        [_storeTypes setObject:[NSSQLitePersistentStore class] forKey:NSSQLiteStoreType];
        [_storeTypes setObject: [NSXMLPersistentStore class]
                        forKey: NSXMLStoreType];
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

- initWithManagedObjectModel: (NSManagedObjectModel *) model {
    _lock = [[NSLock alloc] init];
    _model = [model retain];
    [_model _setInUse];
    _stores = [[NSMutableArray alloc] init];
    return self;
}

- (void) dealloc {
    [_lock release];
    [_model release];
    [_stores release];
    [super dealloc];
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
            // Read only: metadata written by earlier Darling builds used the constants' names as the keys.
            if ((storeType = [metadata objectForKey: NSStoreTypeKey] ?: [metadata objectForKey: @"NSStoreTypeKey"]) != nil)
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

    [_stores addObject: store];

    return store;
}

- (BOOL) setURL: (NSURL *) url forPersistentStore: (NSPersistentStore *) store {
    [store setURL: url];
    return YES;
}

- (BOOL) removePersistentStore: (NSPersistentStore *) store
                         error: (NSError **) error
{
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

    [_stores removeObjectIdenticalTo: store];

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

static NSArray *storeFileSuffixes(NSString *storeType) {
    if ([storeType isEqualToString: NSSQLiteStoreType])
        return [NSArray arrayWithObjects: @"", @"-wal", @"-shm", nil];
    return [NSArray arrayWithObject: @""];
}

static BOOL storeFailure(NSError **error, NSInteger code, NSString *message) {
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: code
                                 userInfo: [NSDictionary dictionaryWithObject: message forKey: NSLocalizedDescriptionKey]];
    return NO;
}

static NSString *canonicalStorePath(NSURL *url) {
    return [[[url path] stringByStandardizingPath] stringByResolvingSymlinksInPath];
}

// None of the store types here is directory-based, so a directory at a store's path is not the store's file and is
// never removed or copied.
static BOOL isDirectoryAtPath(NSString *path) {
    BOOL isDirectory = NO;
    return [[NSFileManager defaultManager] fileExistsAtPath: path isDirectory: &isDirectory] && isDirectory;
}

- (BOOL) destroyPersistentStoreAtURL: (NSURL *) url
                            withType: (NSString *) storeType
                             options: (NSDictionary *) options
                               error: (NSError **) error
{
    if ([storeType isEqualToString: NSInMemoryStoreType])
        return YES;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *suffixes = storeFileSuffixes(storeType);
    for (NSString *suffix in suffixes)
        if (isDirectoryAtPath([[url path] stringByAppendingString: suffix]))
            return storeFailure(error, NSFileWriteUnknownError,
                    [NSString stringWithFormat: @"%@ is a directory, not the file of a %@ store.", [url path], storeType]);

    NSPersistentStore *added = [self persistentStoreForURL: url];
    if (added != nil && ![self removePersistentStore: added error: error])
        return NO;
    for (NSString *suffix in suffixes) {
        NSString *path = [[url path] stringByAppendingString: suffix];
        if ([fm fileExistsAtPath: path] && ![fm removeItemAtPath: path error: error])
            return NO;
    }
    return YES;
}

- (BOOL) replacePersistentStoreAtURL: (NSURL *) destinationURL
                  destinationOptions: (NSDictionary *) destinationOptions
          withPersistentStoreFromURL: (NSURL *) sourceURL
                       sourceOptions: (NSDictionary *) sourceOptions
                           storeType: (NSString *) storeType
                               error: (NSError **) error
{
    if ([canonicalStorePath(destinationURL) isEqualToString: canonicalStorePath(sourceURL)])
        return storeFailure(error, NSFileWriteInvalidFileNameError,
                @"The source and the destination of a persistent store replacement are the same file.");
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *suffixes = storeFileSuffixes(storeType);
    for (NSString *suffix in suffixes)
        if (isDirectoryAtPath([[sourceURL path] stringByAppendingString: suffix]))
            return storeFailure(error, NSFileWriteUnknownError,
                    [NSString stringWithFormat: @"%@ is a directory, not the file of a %@ store.", [sourceURL path], storeType]);
    // The main file of the source must exist; nothing is touched before that is known.
    if (![fm fileExistsAtPath: [sourceURL path]])
        return storeFailure(error, NSFileReadNoSuchFileError,
                [NSString stringWithFormat: @"The source store %@ does not exist.", [sourceURL path]]);
    // Copy to temporary names beside the destination first, so that a failed copy leaves the destination as it was; the
    // old destination goes (with the -wal and -shm the source lacks) and the copies are renamed into place only once
    // every copy has been made. A plain file copy is chosen over sqlite3_backup: the store here is only a file (or
    // three), whatever its type. The source must not be open in a coordinator (a precondition, as on macOS).
    NSString *destination = [destinationURL path];
    NSString *tempBase = [[destination stringByDeletingLastPathComponent]
            stringByAppendingPathComponent: [NSString stringWithFormat: @".replace-%d-%@", (int) getpid(), [destination lastPathComponent]]];
    NSMutableArray *copied = [NSMutableArray array];
    BOOL ok = YES;
    // copyItemAtPath: does not follow a symbolic link, so the link would be copied instead of the store; the -wal and
    // -shm are beside the link's target, so the main path is resolved once
    NSString *source = [[sourceURL path] stringByResolvingSymlinksInPath];
    for (NSString *suffix in suffixes) {
        NSString *from = [source stringByAppendingString: suffix];
        if (![fm fileExistsAtPath: from])
            continue;
        NSString *temp = [tempBase stringByAppendingString: suffix];
        [fm removeItemAtPath: temp error: NULL];
        if (!(ok = [fm copyItemAtPath: from toPath: temp error: error]))
            break;
        [copied addObject: suffix];
    }
    if (ok)
        ok = [self destroyPersistentStoreAtURL: destinationURL withType: storeType options: destinationOptions error: error];
    if (ok) {
        // the -wal and -shm first and the main file last: a crash in between never leaves a new main file with an old log
        for (NSString *suffix in [copied reverseObjectEnumerator]) {
            if (!(ok = rename([[tempBase stringByAppendingString: suffix] fileSystemRepresentation],
                              [[destination stringByAppendingString: suffix] fileSystemRepresentation]) == 0)) {
                storeFailure(error, NSFileWriteUnknownError,
                        [NSString stringWithFormat: @"Could not move the copy of the store into place at %@.", destination]);
                break;
            }
        }
    }
    for (NSString *suffix in copied)
        [fm removeItemAtPath: [tempBase stringByAppendingString: suffix] error: NULL];
    return ok;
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
