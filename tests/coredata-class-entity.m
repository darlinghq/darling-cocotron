// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// +[NSManagedObject entity] and +fetchRequest look among the models that a coordinator uses. Without exactly one match
// they log and return nil and a request without an entity; they do not raise. Also: a new store, in a new folder, with
// a model read from a file. Checked on macOS 26.7.3 (black-box). Prints PASS; the exit code is the number of failures.

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>

@interface Note : NSManagedObject
@end
@implementation Note
@end
@interface SubNote : Note
@end
@implementation SubNote
@end

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSManagedObjectModel *makeModel(NSString *entityName) {
    NSAttributeDescription *title = [[NSAttributeDescription new] autorelease];
    [title setName: @"title"];
    [title setAttributeType: NSStringAttributeType];
    NSEntityDescription *entity = [[NSEntityDescription new] autorelease];
    [entity setName: entityName];
    [entity setManagedObjectClassName: @"Note"];
    [entity setProperties: [NSArray arrayWithObject: title]];
    NSManagedObjectModel *model = [[NSManagedObjectModel new] autorelease];
    [model setEntities: [NSArray arrayWithObject: entity]];
    return model;
}

static NSManagedObjectContext *openStore(NSManagedObjectModel *model, NSURL *url) {
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    NSError *error = nil;
    if ([coordinator addPersistentStoreWithType: url ? NSSQLiteStoreType : NSInMemoryStoreType configuration: nil
                                            URL: url options: nil error: &error] == nil) {
        printf("no store: %s\n", [[error description] UTF8String]);
        return nil;
    }
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc]
            initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

static void testNoMatch(void) {
    CHECK([Note entity] == nil);
    CHECK([Note fetchRequest] != nil && [[[Note fetchRequest] entityName] length] == 0);
    NSManagedObjectModel *unused = makeModel(@"Note");
    CHECK([[unused entities] count] == 1 && [Note entity] == nil); // no coordinator uses it
    NSManagedObjectContext *context = openStore([[NSManagedObjectModel new] autorelease], nil);
    BOOL raised = NO;
    @try {
        [[[Note alloc] initWithContext: context] autorelease];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    CHECK(raised);
    raised = NO;
    @try {
        [[[Note alloc] initWithEntity: [Note entity] insertIntoManagedObjectContext: context] autorelease];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    CHECK(raised && [[context insertedObjects] count] == 0);
}

static void testNewStore(NSString *folder) {
    NSURL *modelFile = [NSURL fileURLWithPath: [folder stringByAppendingPathComponent: @"Notes.mom"]];
    CHECK([[NSKeyedArchiver archivedDataWithRootObject: makeModel(@"Note")] writeToURL: modelFile atomically: YES]);
    NSURL *store = [NSURL fileURLWithPath: [folder stringByAppendingPathComponent: @"NoteStore.sqlite"]];

    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] initWithContentsOfURL: modelFile] autorelease];
    CHECK(model != nil);
    NSManagedObjectContext *context = openStore(model, store);
    CHECK(context != nil);
    CHECK([Note entity] == [[model entitiesByName] objectForKey: @"Note"]);
    CHECK([SubNote entity] == nil);
    NSError *error = nil;
    NSArray *found = [context executeFetchRequest: [Note fetchRequest] error: &error];
    CHECK(found != nil && [found count] == 0);
    Note *note = [[[Note alloc] initWithContext: context] autorelease];
    [note setValue: @"first" forKey: @"title"];
    CHECK([context save: &error]);
    CHECK([[context executeFetchRequest: [Note fetchRequest] error: &error] count] == 1);

    // as an app that opens its store again without letting go of the first try
    NSManagedObjectModel *second = [[[NSManagedObjectModel alloc] initWithContentsOfURL: modelFile] autorelease];
    NSManagedObjectContext *again = openStore(second, store);
    CHECK([Note entity] == nil);
    CHECK([[[Note fetchRequest] entityName] isEqualToString: @"Note"]);
    CHECK([[[again executeFetchRequest: [Note fetchRequest] error: &error] valueForKey: @"title"]
            isEqual: [NSArray arrayWithObject: @"first"]]);

    openStore(makeModel(@"Other"), nil);
    CHECK([Note entity] == nil && [[[Note fetchRequest] entityName] length] == 0);
}

int main(void) {
    @autoreleasepool {
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"coredata-class-entity-%d", getpid()]];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath: folder withIntermediateDirectories: YES
                                                         attributes: nil error: NULL]);
        testNoMatch();
        testNewStore(folder);
        [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures;
}
