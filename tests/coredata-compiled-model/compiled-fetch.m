/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Compile Model.xcdatamodeld with xcrun momc. Link this test with Foundation
 * and CoreData, then run it once with Model.momd and once with Model.momd/V2.mom.
 */
#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

int main(int argc, char **argv)
{
    if (argc != 2) {
        return 2;
    }
    @autoreleasepool {
        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] initWithContentsOfURL:url] autorelease];
        if (!model) {
            fprintf(stderr, "FAIL: initialize model from compiled resource\n");
            return 1;
        }
        NSEntityDescription *entity = [[model entitiesByName] objectForKey:@"Record"];
        NSFetchRequest *request = [model fetchRequestFromTemplateWithName:@"byName"
                                                  substitutionVariables:@{@"NAME": @"Ada"}];
        [[request predicate] allowEvaluation];
        if (![[entity attributesByName] objectForKey:@"title"] ||
            ![[request predicate] evaluateWithObject:@{@"name": @"Ada"}] ||
            [[request predicate] evaluateWithObject:@{@"name": @"Grace"}]) {
            fprintf(stderr, "FAIL: active model version or named fetch request\n");
            return 1;
        }
    }
    puts("PASS: fetch template in the compiled Core Data model");
    return 0;
}
