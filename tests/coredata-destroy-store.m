// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// -destroyPersistentStoreAtURL:: the URL of an added store opens as an empty store again, also when it is destroyed
// through a symbolic link with files beside the store; a URL that is no file URL and a directory are refused. macOS
// 26.7.3 keeps the link; Darling removes the files. Prints PASS when everything holds; the exit code is the number of failed
// checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static BOOL present(NSString *path) {
    struct stat status;
    return lstat([path fileSystemRepresentation], &status) == 0;
}

static void touch(NSString *path) {
    [@"x" writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
}

int main(void) {
    @autoreleasepool {
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent: [NSString stringWithFormat: @"cd-destroy-%d", (int) getpid()]];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
        NSEntityDescription *thing = [[[NSEntityDescription alloc] init] autorelease];
        [thing setName: @"Thing"];
        [thing setManagedObjectClassName: @"NSManagedObject"];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities: @[thing]];
        NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *error = nil;

        NSString *real = [dir stringByAppendingPathComponent: @"real.sqlite"];
        CHECK([psc addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: [NSURL fileURLWithPath: real] options: nil error: &error] != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: psc];
        [NSEntityDescription insertNewObjectForEntityForName: @"Thing" inManagedObjectContext: context];
        CHECK([context save: &error]);
        // An attached store is detached, and its URL opens as an empty store again. What is left of the files differs:
        // macOS keeps an empty database, Darling removes them.
        CHECK([psc destroyPersistentStoreAtURL: [NSURL fileURLWithPath: real] withType: NSSQLiteStoreType options: nil error: &error]);
        CHECK([[psc persistentStores] count] == 0);
        CHECK([psc addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: [NSURL fileURLWithPath: real] options: nil error: &error] != nil);
        context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: psc];
        CHECK([context countForFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Thing"] error: &error] == 0);
        CHECK([psc removePersistentStore: [[psc persistentStores] firstObject] error: &error]);

        // through a symbolic link, with the files a store may have beside it
        NSString *target = [dir stringByAppendingPathComponent: @"target.sqlite"], *link = [dir stringByAppendingPathComponent: @"link.sqlite"];
        CHECK([psc addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: [NSURL fileURLWithPath: target] options: nil error: &error] != nil);
        context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: psc];
        [NSEntityDescription insertNewObjectForEntityForName: @"Thing" inManagedObjectContext: context];
        CHECK([context save: &error]);
        NSArray *suffixes = @[@"-journal", @"-wal", @"-shm"];
        for (NSString *suffix in suffixes)
            if (!present([target stringByAppendingString: suffix]))
                touch([target stringByAppendingString: suffix]);
        CHECK(symlink([target fileSystemRepresentation], [link fileSystemRepresentation]) == 0);
        CHECK([psc destroyPersistentStoreAtURL: [NSURL fileURLWithPath: link] withType: NSSQLiteStoreType options: nil error: &error]);
        if ([fm fileExistsAtPath: @"/Volumes/SystemRoot"]) {
            CHECK([[psc persistentStores] count] == 0 && !present(link) && !present(target));
            for (NSString *suffix in suffixes)
                CHECK(!present([target stringByAppendingString: suffix]));
        } else
            CHECK(present(link)); // macOS also leaves the store attached
        NSPersistentStoreCoordinator *reopened = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        CHECK([reopened addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: [NSURL fileURLWithPath: link] options: nil error: &error] != nil);
        context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: reopened];
        CHECK([context countForFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Thing"] error: &error] == 0);

        // a URL that is not a file URL is refused, also where its path names a file
        NSString *kept = [dir stringByAppendingPathComponent: @"kept.sqlite"];
        touch(kept);
        error = nil;
        NSURL *web = [NSURL URLWithString: [@"http://localhost" stringByAppendingString: kept]];
        CHECK(![psc destroyPersistentStoreAtURL: web withType: NSSQLiteStoreType options: nil error: &error]);
        CHECK(error != nil && present(kept));

        // a directory at the store's path is not removed
        NSString *folder = [dir stringByAppendingPathComponent: @"folder.sqlite"];
        [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
        error = nil;
        CHECK(![psc destroyPersistentStoreAtURL: [NSURL fileURLWithPath: folder] withType: NSSQLiteStoreType options: nil error: &error]);
        CHECK(error != nil && present(folder));
        [fm removeItemAtPath: dir error: NULL];
    }
    if (failures == 0) puts("PASS");
    return failures;
}
