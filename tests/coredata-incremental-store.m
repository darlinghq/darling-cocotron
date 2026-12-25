// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// Adding an NSIncrementalStore subclass fails with NSFeatureUnsupportedError (Darling refuses it; macOS passes on the
// error of this one's loadMetadata:). Prints PASS when everything holds; the
// exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface EmptyStore : NSIncrementalStore
@end
@implementation EmptyStore
- (BOOL) loadMetadata: (NSError **) error {
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFeatureUnsupportedError userInfo: nil];
    return NO;
}
@end

int main(void) {
    @autoreleasepool {
        [NSPersistentStoreCoordinator registerStoreClass: [EmptyStore class] forStoreType: @"Empty"];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *error = nil;
        CHECK([psc addPersistentStoreWithType: @"Empty" configuration: nil URL: nil options: nil error: &error] == nil);
        CHECK([error code] == NSFeatureUnsupportedError && [[psc persistentStores] count] == 0);
    }
    if (failures == 0) puts("PASS");
    return failures;
}
