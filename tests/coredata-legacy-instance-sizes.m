/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Instance sizes of Core Data classes that applications subclass, on the legacy (i386) Objective-C ABI, where a
 * subclass's instance variables sit at offsets built from the superclass's instance size. The sizes are
 * class_getInstanceSize() of i386 processes on Mac OS X 10.14.4. Subclasses then fill their own instance variables
 * and use the superclass, which must leave them alone. Public API only.
 *
 * Build: clang -framework CoreData -framework Foundation (i386 and x86_64).
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define WORDS 16
#define GUARDED(cls, super) \
    @interface cls : super { @public unsigned guard[WORDS]; } @end \
    @implementation cls @end
#define FILL(o) do { for (int i = 0; i < WORDS; i++) (o)->guard[i] = 0x5a5a0000u + i; } while (0)
#define INTACT(o) do { for (int i = 0; i < WORDS; i++) CHECK((o)->guard[i] == 0x5a5a0000u + i); } while (0)

GUARDED(Fetch, NSFetchRequest)
GUARDED(Update, NSBatchUpdateRequest)
GUARDED(Container, NSPersistentContainer)
GUARDED(Description, NSPersistentStoreDescription)

int main(void) {
    @autoreleasepool {
#if !__OBJC2__
        CHECK(class_getInstanceSize([NSFetchRequest class]) <= 52);
        CHECK(class_getInstanceSize([NSBatchUpdateRequest class]) <= 24);
        CHECK(class_getInstanceSize([NSPersistentContainer class]) <= 20);
        CHECK(class_getInstanceSize([NSPersistentStoreDescription class]) <= 20);
#endif
        Fetch *fetch = [[Fetch alloc] init];
        FILL(fetch);
        [fetch setPropertiesToFetch:[NSArray arrayWithObject:@"a"]];
        [fetch setRelationshipKeyPathsForPrefetching:[NSArray arrayWithObject:@"b"]];
        [fetch setFetchLimit:3];
        NSFetchRequest *fetchCopy = [fetch copy];
        CHECK([[fetchCopy propertiesToFetch] count] == 1 && [fetchCopy fetchLimit] == 3);
        CHECK([[fetch relationshipKeyPathsForPrefetching] count] == 1);
        [fetchCopy release];
        INTACT(fetch);
        [fetch release];

        Update *update = [[Update alloc] initWithEntityName:@"E"];
        FILL(update);
        [update setPropertiesToUpdate:[NSDictionary dictionaryWithObject:@"v" forKey:@"k"]];
        [update setResultType:NSUpdatedObjectsCountResultType];
        [update setIncludesSubentities:NO];
        CHECK([[update propertiesToUpdate] count] == 1 && [update resultType] == NSUpdatedObjectsCountResultType);
        CHECK(![update includesSubentities] && [[update entityName] isEqualToString:@"E"]);
        INTACT(update);
        [update release];

        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        Container *container = [[Container alloc] initWithName:@"guard" managedObjectModel:model];
        FILL(container);
        CHECK([container viewContext] != nil && [[container persistentStoreDescriptions] count] == 1);
        [container setPersistentStoreDescriptions:[NSArray array]];
        CHECK([[container persistentStoreDescriptions] count] == 0);
        INTACT(container);
        [container release];

        Description *description = [[Description alloc] initWithURL:[NSURL fileURLWithPath:@"/dev/null"]];
        FILL(description);
        [description setShouldAddStoreAsynchronously:YES];
        [description setReadOnly:YES];
        CHECK([description shouldAddStoreAsynchronously] && [description isReadOnly]);
        INTACT(description);
        [description release];
        printf("%d failures\n", failures);
    }
    return failures != 0;
}
