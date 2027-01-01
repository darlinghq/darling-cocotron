// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// The fetch indexes of an entity: kept by the entity, copied with it onto the copy's properties, and decoded from an
// archive with the keys a compiled model uses. Prints PASS when everything holds; the exit code is the number of
// failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
        [name setName: @"name"];
        [name setAttributeType: NSStringAttributeType];
        NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
        [item setName: @"Item"];
        [item setProperties: @[name]];

        CHECK([[item indexes] count] == 0);
        // an entity without indexes archives and copies the same
        NSEntityDescription *plain = [[item copy] autorelease];
        CHECK([[NSKeyedArchiver archivedDataWithRootObject: item] isEqual: [NSKeyedArchiver archivedDataWithRootObject: plain]]);

        NSFetchIndexElementDescription *element =
                [[[NSFetchIndexElementDescription alloc] initWithProperty: name collationType: NSFetchIndexElementTypeBinary] autorelease];
        [element setAscending: NO];
        NSFetchIndexDescription *index = [[[NSFetchIndexDescription alloc] initWithName: @"byName" elements: @[element]] autorelease];
        [item setIndexes: @[index]];
        CHECK([[item indexes] count] == 1 && [[[item indexes] objectAtIndex: 0] entity] == item);

        NSEntityDescription *copy = [[item copy] autorelease];
        CHECK([[[copy indexes] objectAtIndex: 0] entity] == copy && [index entity] == item);

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: item];
        NSEntityDescription *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: data];
        NSFetchIndexDescription *read = [[decoded indexes] firstObject];
        NSFetchIndexElementDescription *readElement = [[read elements] firstObject];
        CHECK([[read name] isEqual: @"byName"] && [read entity] == decoded);
        CHECK([[readElement propertyName] isEqual: @"name"] && ![readElement isAscending]);
        CHECK([readElement property] == [[decoded propertiesByName] objectForKey: @"name"]);
    }
    if (failures == 0) puts("PASS");
    return failures;
}
