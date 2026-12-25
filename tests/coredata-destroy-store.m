// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// -destroyPersistentStoreAtURL:: the store's files go, also through a symbolic link, an added store goes however its
// URL is spelled, and a failure returns NO with an error. Prints PASS when everything holds; the exit code is the
// number of failed checks.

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
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities: @[thing]];
        NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *error = nil;

        NSString *real = [dir stringByAppendingPathComponent: @"real.sqlite"], *link = [dir stringByAppendingPathComponent: @"link.sqlite"];
        CHECK([psc addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: [NSURL fileURLWithPath: real] options: nil error: &error] != nil);
        for (NSString *suffix in @[@"-journal", @"-wal", @"-shm"])
            touch([real stringByAppendingString: suffix]);
        CHECK(symlink([real fileSystemRepresentation], [link fileSystemRepresentation]) == 0);
        CHECK([psc destroyPersistentStoreAtURL: [NSURL fileURLWithPath: link] withType: NSSQLiteStoreType options: nil error: &error]);
        CHECK([[psc persistentStores] count] == 0);
        CHECK(!present(link) && !present(real));
        for (NSString *suffix in @[@"-journal", @"-wal", @"-shm"])
            CHECK(!present([real stringByAppendingString: suffix]));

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
