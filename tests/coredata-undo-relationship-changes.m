// Many changes of the same relationships in one undo group: one undo takes all of them back and one redo applies them
// again, and the memory taken does not grow with their number. Passes on macOS 10.14.4 and 26.7.3.
/* Copyright (C) 2026 Lubos Dolezel */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <sys/resource.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

// ru_maxrss is in bytes
static long peakMegabytes(void) {
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_maxrss >> 20;
}

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *destination, BOOL toMany) {
    NSRelationshipDescription *description = [[NSRelationshipDescription alloc] init];
    description.name = name;
    description.destinationEntity = destination;
    description.maxCount = toMany ? 0 : 1;
    description.optional = YES;
    description.deleteRule = NSNullifyDeleteRule;
    return description;
}

static void inverse(NSRelationshipDescription *a, NSRelationshipDescription *b) {
    a.inverseRelationship = b;
    b.inverseRelationship = a;
}

static NSManagedObjectModel *makeModel(void) {
    NSEntityDescription *team = [[NSEntityDescription alloc] init], *person = [[NSEntityDescription alloc] init];
    team.name = @"Team";
    person.name = @"Person";
    team.managedObjectClassName = person.managedObjectClassName = @"NSManagedObject";
    NSAttributeDescription *teamName = [[NSAttributeDescription alloc] init];
    NSAttributeDescription *personName = [[NSAttributeDescription alloc] init];
    teamName.name = personName.name = @"name";
    teamName.attributeType = personName.attributeType = NSStringAttributeType;
    // one to many, many to many, one to one
    NSRelationshipDescription *members = relationship(@"members", person, YES), *home = relationship(@"team", team, NO);
    NSRelationshipDescription *guests = relationship(@"guests", person, YES), *visits = relationship(@"visits", team, YES);
    NSRelationshipDescription *lead = relationship(@"lead", person, NO), *leads = relationship(@"leads", team, NO);
    inverse(members, home);
    inverse(guests, visits);
    inverse(lead, leads);
    team.properties = @[teamName, members, guests, lead];
    person.properties = @[personName, home, visits, leads];
    NSManagedObjectModel *model = [[NSManagedObjectModel alloc] init];
    model.entities = @[team, person];
    return model;
}

static NSString *names(id value) {
    if (value == nil)
        return @"-";
    if (![value isKindOfClass:[NSSet class]])
        return [value valueForKey:@"name"];
    NSMutableArray *all = [NSMutableArray array];
    for (id object in value)
        [all addObject:[object valueForKey:@"name"]];
    [all sortUsingSelector:@selector(compare:)];
    return [all componentsJoinedByString:@","];
}

// Every relationship of every object, and what of it is deleted.
static NSString *state(NSArray *teams, NSArray *people) {
    NSMutableString *text = [NSMutableString string];
    for (NSManagedObject *team in teams)
        [text appendFormat:@"%@%@[%@|%@|%@] ", [team valueForKey:@"name"], [team isDeleted] ? @"(deleted)" : @"",
            names([team valueForKey:@"members"]), names([team valueForKey:@"guests"]), names([team valueForKey:@"lead"])];
    for (NSManagedObject *person in people)
        [text appendFormat:@"%@%@[%@|%@|%@] ", [person valueForKey:@"name"], [person isDeleted] ? @"(deleted)" : @"",
            names([person valueForKey:@"team"]), names([person valueForKey:@"visits"]), names([person valueForKey:@"leads"])];
    return text;
}

static void check(int line, NSString *what, NSString *got, NSString *expected) {
    if (![got isEqualToString:expected]) {
        printf("FAIL line %d, %s:\n  got      %s\n  expected %s\n", line, what.UTF8String, got.UTF8String,
               expected.UTF8String);
        failures++;
    }
}

static unsigned seed;
static unsigned pick(unsigned count) {
    seed = seed * 1103515245u + 12345u;
    return (seed >> 16) % count;
}

// A change of one of the relationships, from either side.
static void change(NSArray *teams, NSArray *people) {
    NSManagedObject *team = teams[pick((unsigned)teams.count)], *person = people[pick((unsigned)people.count)];
    if ([team isDeleted] || [person isDeleted])
        return;
    switch (pick(9)) {
    case 0: [[team mutableSetValueForKey:@"members"] addObject:person]; break;
    case 1: [[team mutableSetValueForKey:@"members"] removeObject:person]; break;
    case 2: [person setValue:team forKey:@"team"]; break;
    case 3: [person setValue:nil forKey:@"team"]; break;
    case 4: [[team mutableSetValueForKey:@"guests"] addObject:person]; break;
    case 5: [[person mutableSetValueForKey:@"visits"] removeObject:team]; break;
    case 6: [team setValue:person forKey:@"lead"]; break;
    case 7: [person setValue:team forKey:@"leads"]; break;
    case 8: [team setValue:nil forKey:@"lead"]; break;
    }
}

int main(void) {
    @autoreleasepool {
        NSPersistentStoreCoordinator *psc = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:makeModel()];
        CHECK([psc addPersistentStoreWithType:NSInMemoryStoreType configuration:nil URL:nil options:nil error:NULL] != nil);
        NSManagedObjectContext *context =
            [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
        context.persistentStoreCoordinator = psc;

        NSMutableArray *teams = [NSMutableArray array], *people = [NSMutableArray array];
        for (int i = 0; i < 3 + 5; i++) {
            NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:i < 3 ? @"Team" : @"Person"
                                                                    inManagedObjectContext:context];
            [object setValue:[NSString stringWithFormat:@"%c%d", i < 3 ? 't' : 'p', i < 3 ? i : i - 3] forKey:@"name"];
            [i < 3 ? teams : people addObject:object];
        }
        CHECK([context save:NULL]);

        NSUndoManager *undo = [[NSUndoManager alloc] init];
        undo.groupsByEvent = NO;
        context.undoManager = undo;

        // groups of random changes, some with pending changes processed in between or with a deletion
        for (int round = 0; round < 60; round++) {
            seed = (unsigned)round * 2654435761u + 1;
            for (int i = 0; i < 25; i++)
                change(teams, people);
            [context processPendingChanges];
            CHECK([context save:NULL]);
            [undo removeAllActions];
            NSString *before = state(teams, people);

            [undo beginUndoGrouping];
            for (int i = 0; i < 40; i++) {
                change(teams, people);
                if (round % 3 == 1 && i == 20)
                    [context processPendingChanges];
                if (round % 3 == 2 && i == 20)
                    [context deleteObject:people[pick((unsigned)people.count)]];
            }
            [context processPendingChanges];
            [undo endUndoGrouping];
            NSString *after = state(teams, people);

            [context undo];
            check(__LINE__, [NSString stringWithFormat:@"round %d, undo", round], state(teams, people), before);
            [context redo];
            check(__LINE__, [NSString stringWithFormat:@"round %d, redo", round], state(teams, people), after);
            [context undo];
            check(__LINE__, [NSString stringWithFormat:@"round %d, second undo", round], state(teams, people), before);
            CHECK([context save:NULL]);
            if (failures)
                break;
        }

        // the same few values, many times
        [undo removeAllActions];
        NSString *before = state(teams, people);
        long peak = peakMegabytes();
        [undo beginUndoGrouping];
        for (int i = 0; i < 100000; i++) {
            @autoreleasepool {
                [people[0] setValue:teams[i & 1] forKey:@"team"];
            }
        }
        [context processPendingChanges];
        [undo endUndoGrouping];
        printf("100000 changes: peak grew by %ld MB\n", peakMegabytes() - peak);
        CHECK(peakMegabytes() - peak < 100);
        [context undo];
        check(__LINE__, @"undo of many changes", state(teams, people), before);
    }
    printf("%s coredata-undo-relationship-changes\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
