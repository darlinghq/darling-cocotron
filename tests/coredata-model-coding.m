/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Link with CoreData and Foundation. Run without arguments for a round trip,
 * or write and read the generated model on separate runtimes.
 */

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

#define CHECK(condition) do { \
    if (!(condition)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); return 1; } \
} while (0)

static NSData *makeModel(void)
{
    NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
    name.name = @"name";
    name.attributeType = NSStringAttributeType;
    name.optional = YES;
    name.defaultValue = @"Untitled";

    NSAttributeDescription *scratch = [[[NSAttributeDescription alloc] init] autorelease];
    scratch.name = @"scratch";
    scratch.attributeType = NSStringAttributeType;
    scratch.transient = YES;
    scratch.optional = NO;

    NSEntityDescription *entry = [[[NSEntityDescription alloc] init] autorelease];
    entry.name = @"Entry";
    entry.managedObjectClassName = @"NSManagedObject";
    entry.properties = @[name, scratch];
    entry.userInfo = @{@"type": @"example"};

    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    model.entities = @[entry];
    [model setEntities:@[entry] forConfiguration:@"Default"];

    NSFetchRequest *request = [[[NSFetchRequest alloc] init] autorelease];
    request.entity = entry;
    request.predicate = [NSPredicate predicateWithFormat:@"name == $NAME"];
    request.fetchLimit = 3;
    [model setFetchRequestTemplate:request forName:@"byName"];

    return [NSKeyedArchiver archivedDataWithRootObject:model requiringSecureCoding:NO error:NULL];
}

static int checkModel(NSData *data)
{
    CHECK(data != nil);
    NSManagedObjectModel *model = [NSKeyedUnarchiver unarchiveObjectWithData:data];
    CHECK([model isKindOfClass:[NSManagedObjectModel class]]);
    NSEntityDescription *entry = model.entitiesByName[@"Entry"];
    CHECK(entry && entry.managedObjectModel == model);
    CHECK([entry.managedObjectClassName isEqualToString:@"NSManagedObject"]);
    CHECK([entry.userInfo[@"type"] isEqualToString:@"example"]);
    CHECK([[model entitiesForConfiguration:@"Default"] isEqualToArray:@[entry]]);

    NSAttributeDescription *name = entry.attributesByName[@"name"];
    CHECK(name && name.entity == entry && [name isOptional] && ![name isTransient]);
    CHECK(name.attributeType == NSStringAttributeType && [name.defaultValue isEqualToString:@"Untitled"]);
    NSAttributeDescription *scratch = entry.attributesByName[@"scratch"];
    CHECK(scratch && [scratch isTransient] && ![scratch isOptional]);

    NSFetchRequest *request = [model fetchRequestFromTemplateWithName:@"byName"
                                              substitutionVariables:@{@"NAME": @"Ada"}];
    CHECK(request && request.entity == entry && request.fetchLimit == 3);
    NSPredicate *predicate = request.predicate;
    [predicate allowEvaluation];
    CHECK([predicate evaluateWithObject:@{@"name": @"Ada"}]);
    CHECK(![predicate evaluateWithObject:@{@"name": @"Grace"}]);
    puts("PASS: Core Data archive preserves the model, entity, attributes, and fetch template");
    return 0;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc == 1)
            return checkModel(makeModel());
        if (argc != 3)
            return 2;

        NSString *path = [NSString stringWithUTF8String:argv[2]];
        if (strcmp(argv[1], "read") == 0)
            return checkModel([NSData dataWithContentsOfFile:path]);
        if (strcmp(argv[1], "write") == 0) {
            NSData *data = makeModel();
            CHECK([data writeToFile:path atomically:YES]);
            return 0;
        }
    }
    return 2;
}
