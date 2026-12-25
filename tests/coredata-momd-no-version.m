// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// Opening a compiled model package whose VersionInfo.plist has no NSManagedObjectModel_CurrentVersionName,
// as momc writes it for a model of one version (XcodeCloudKit's XcodeCloudCoreDataModel.momd has this
// layout). The one .mom in the package is the model. INFERRED: macOS behaves the same for a package
// with a single .mom; the layout was read off a data file, no Apple code was run.
// Also pins that the decoded graph of entities, properties and inverse relationships (a cycle) is
// complete, that a property is optional only where the archive says so, and that a store takes
// objects of the model. Usage: coredata-momd-no-version Model.momd (from make-fixture.py). Prints PASS
// when everything holds; the exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <dlfcn.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

// Prints the file the CoreData image was loaded from, to tell which build ran.
static void printCoreDataImage(void) {
    Dl_info info;
    void *symbol = (void *) &NSStoreTypeKey;
    void *method = (void *) class_getMethodImplementation(NSClassFromString(@"NSManagedObjectModel"), @selector(entities));
    printf("CoreData image: %s (symbol %p, method %p)\n",
           dladdr(symbol, &info) && info.dli_fname ? info.dli_fname :
           (dladdr(method, &info) && info.dli_fname ? info.dli_fname : "unknown"), symbol, method);
}

int main(int argc, char **argv) {
    printCoreDataImage();
    if (argc != 2) return 99;
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSURL *url = [NSURL fileURLWithPath: [NSString stringWithUTF8String: argv[1]]];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] initWithContentsOfURL: url] autorelease];
        CHECK(model != nil);
        if (model == nil) { printf("FAIL: no model\n"); return 1; }

        NSEntityDescription *parent = [[model entitiesByName] objectForKey: @"Parent"];
        NSEntityDescription *child = [[model entitiesByName] objectForKey: @"Child"];
        CHECK([[model entities] count] == 2);
        CHECK(parent != nil && child != nil);
        CHECK([parent managedObjectModel] == model && [child managedObjectModel] == model);

        NSDictionary *attrs = [parent attributesByName];
        CHECK([[attrs objectForKey: @"title"] attributeType] == NSStringAttributeType);
        CHECK(![[attrs objectForKey: @"title"] isOptional]);
        CHECK([[attrs objectForKey: @"note"] isOptional]);
        CHECK([[[child attributesByName] objectForKey: @"when"] attributeType] == NSDateAttributeType);

        NSRelationshipDescription *children = [[parent relationshipsByName] objectForKey: @"children"];
        NSRelationshipDescription *owner = [[child relationshipsByName] objectForKey: @"owner"];
        CHECK([children entity] == parent && [owner entity] == child);
        CHECK([children destinationEntity] == child && [owner destinationEntity] == parent);
        CHECK([children inverseRelationship] == owner && [owner inverseRelationship] == children);
        CHECK([children isToMany] && ![owner isToMany]);
        CHECK([children isOptional] && ![owner isOptional]);
        CHECK([children deleteRule] == NSCascadeDeleteRule && [owner deleteRule] == NSNullifyDeleteRule);

        // a package with a second .mom has no sole model: the version cannot be told
        NSString *copy = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"momd-two-%d.momd", (int) getpid()]];
        CHECK([fm copyItemAtPath: [url path] toPath: copy error: NULL]);
        CHECK([fm copyItemAtPath: [[url path] stringByAppendingPathComponent: @"Model.mom"]
                          toPath: [copy stringByAppendingPathComponent: @"Other.mom"] error: NULL]);
        CHECK([[[NSManagedObjectModel alloc] initWithContentsOfURL: [NSURL fileURLWithPath: copy]] autorelease] == nil);
        [fm removeItemAtPath: copy error: NULL];

        NSPersistentStoreCoordinator *psc =
                [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *error = nil;
        CHECK([psc addPersistentStoreWithType: NSInMemoryStoreType configuration: nil URL: nil options: nil error: &error] != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: psc];

        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Parent"];
        NSArray *none = [context executeFetchRequest: request error: &error];
        CHECK(none != nil && [none count] == 0);

        NSManagedObject *p = [NSEntityDescription insertNewObjectForEntityForName: @"Parent" inManagedObjectContext: context];
        [p setValue: @"first" forKey: @"title"];
        NSManagedObject *c = [NSEntityDescription insertNewObjectForEntityForName: @"Child" inManagedObjectContext: context];
        [c setValue: [NSDate date] forKey: @"when"];
        [c setValue: p forKey: @"owner"];
        CHECK([context save: &error]);
        NSArray *found = [context executeFetchRequest: request error: &error];
        CHECK([found count] == 1 && [[[found objectAtIndex: 0] valueForKey: @"title"] isEqual: @"first"]);
        CHECK([[[found objectAtIndex: 0] valueForKey: @"children"] count] == 1);
        // the title is required, the note is not
        NSManagedObject *bad = [NSEntityDescription insertNewObjectForEntityForName: @"Parent" inManagedObjectContext: context];
        CHECK(![context save: &error]);
        [context deleteObject: bad];
        CHECK([context save: &error]);
    }
    if (failures == 0) puts("PASS");
    return failures;
}
