/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

#define CHECK(condition) do { \
    if (!(condition)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); return 1; } \
} while (0)

int main(void)
{
    @autoreleasepool {
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
        [entity setName:@"Record"];
        [model setEntities:@[entity]];

        NSFetchRequest *request = [[[NSFetchRequest alloc] init] autorelease];
        [request setEntity:entity];
        [request setFetchLimit:3];
        [request setPredicate:[NSPredicate predicateWithFormat:@"name == $NAME"]];
        [model setFetchRequestTemplate:request forName:@"byName"];

        NSFetchRequest *ada = [model fetchRequestFromTemplateWithName:@"byName"
                                               substitutionVariables:@{@"NAME": @"Ada"}];
        NSFetchRequest *grace = [model fetchRequestFromTemplateWithName:@"byName"
                                                 substitutionVariables:@{@"NAME": @"Grace"}];
        CHECK(ada && grace && ada != request && ada != grace);
        CHECK([ada entity] == entity && [ada fetchLimit] == 3);
        CHECK([[ada predicate] evaluateWithObject:@{@"name": @"Ada"}]);
        CHECK(![[grace predicate] evaluateWithObject:@{@"name": @"Ada"}]);
        [ada setFetchLimit:7];
        CHECK([grace fetchLimit] == 3 && [request fetchLimit] == 3);
        CHECK([model fetchRequestFromTemplateWithName:@"missing" substitutionVariables:@{}] == nil);

        NSFetchRequest *unfiltered = [[[NSFetchRequest alloc] init] autorelease];
        [unfiltered setEntity:entity];
        [model setFetchRequestTemplate:unfiltered forName:@"all"];
        NSFetchRequest *all = [model fetchRequestFromTemplateWithName:@"all" substitutionVariables:@{}];
        CHECK(all && all != unfiltered && [all predicate] == nil);
    }
    puts("PASS: Core Data fetch request template substitution");
    return 0;
}
