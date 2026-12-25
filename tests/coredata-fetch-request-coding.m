/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Run without arguments for a round trip, or run with "write <path>" on one
 * platform and "read <path>" on another to check the archive format.
 */

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

#define CHECK(condition) do { \
    if (!(condition)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); return 1; } \
} while (0)

static NSData *makeArchive(void)
{
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Record"];
    request.predicate = [NSPredicate predicateWithFormat:@"name == $NAME"];
    request.sortDescriptors = @[[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:NO]];
    request.fetchLimit = 19;
    request.fetchOffset = 7;
    request.fetchBatchSize = 11;
    request.resultType = NSDictionaryResultType;
    request.includesPendingChanges = NO;
    request.includesPropertyValues = YES;
    request.includesSubentities = NO;
    request.returnsObjectsAsFaults = NO;
    request.returnsDistinctResults = YES;
    request.propertiesToFetch = @[@"name"];
    request.relationshipKeyPathsForPrefetching = @[@"parent"];
    return [NSKeyedArchiver archivedDataWithRootObject:request requiringSecureCoding:NO error:NULL];
}

static int checkArchive(NSData *archive)
{
    CHECK(archive != nil);
    NSFetchRequest *request = [NSKeyedUnarchiver unarchiveObjectWithData:archive];
    CHECK([request isKindOfClass:[NSFetchRequest class]]);
    CHECK([request.entityName isEqualToString:@"Record"]);
    CHECK(request.fetchLimit == 19 && request.fetchOffset == 7 && request.fetchBatchSize == 11);
    CHECK(request.resultType == NSDictionaryResultType);
    CHECK(!request.includesPendingChanges && request.includesPropertyValues && !request.includesSubentities);
    CHECK(!request.returnsObjectsAsFaults && request.returnsDistinctResults);
    CHECK([request.propertiesToFetch isEqualToArray:@[@"name"]]);
    CHECK([request.relationshipKeyPathsForPrefetching isEqualToArray:@[@"parent"]]);
    CHECK(request.sortDescriptors.count == 1);
    NSSortDescriptor *descriptor = request.sortDescriptors.firstObject;
    CHECK([descriptor.key isEqualToString:@"name"] && !descriptor.ascending);
    NSPredicate *predicate = [request.predicate predicateWithSubstitutionVariables:@{@"NAME": @"Ada"}];
    [predicate allowEvaluation];
    CHECK([predicate evaluateWithObject:@{@"name": @"Ada"}]);
    CHECK(![predicate evaluateWithObject:@{@"name": @"Grace"}]);
    puts("PASS: fetch request archive preserves the request");
    return 0;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc == 1)
            return checkArchive(makeArchive());
        if (argc != 3)
            return 2;

        NSString *path = [NSString stringWithUTF8String:argv[2]];
        if (strcmp(argv[1], "read") == 0)
            return checkArchive([NSData dataWithContentsOfFile:path]);
        if (strcmp(argv[1], "write") == 0) {
            NSData *data = makeArchive();
            CHECK([data writeToFile:path atomically:YES]);
            return 0;
        }
    }
    return 2;
}
