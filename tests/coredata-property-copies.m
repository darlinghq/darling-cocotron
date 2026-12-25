// CFLAGS: -framework CoreData -framework Foundation
// Copies of derived and composite attributes keep their expression and elements: in a copy, in a merged model, in the
// copies sub-entities have, and after archiving. Public API only.
#import <CoreData/CoreData.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void checkAttributes(NSEntityDescription *entity, NSDerivedAttributeDescription *derived,
                            NSCompositeAttributeDescription *composite, BOOL ownElements) {
    NSDerivedAttributeDescription *d = [entity propertiesByName][@"derived"];
    NSCompositeAttributeDescription *c = [entity propertiesByName][@"composite"];
    CHECK([d isKindOfClass: [NSDerivedAttributeDescription class]]);
    CHECK([[d derivationExpression] isEqual: [derived derivationExpression]]);
    CHECK([c isKindOfClass: [NSCompositeAttributeDescription class]] && [[c elements] count] == 1);
    NSAttributeDescription *element = [[c elements] firstObject], *original = [[composite elements] firstObject];
    CHECK([[element name] isEqual: @"element"] && [element attributeType] == NSStringAttributeType);
    CHECK([[element defaultValue] isEqual: @"inside"]);
    if (ownElements)
        CHECK(element != original);
}

int main(void) {
    @autoreleasepool {
        NSDerivedAttributeDescription *derived = [[[NSDerivedAttributeDescription alloc] init] autorelease];
        [derived setName: @"derived"];
        [derived setAttributeType: NSStringAttributeType];
        // macOS wants a function or a path through a relationship, and the attribute it names
        [derived setDerivationExpression: [NSExpression expressionForFunction: @"lowercase:"
            arguments: @[[NSExpression expressionForKeyPath: @"title"]]]];
        NSAttributeDescription *title = [[[NSAttributeDescription alloc] init] autorelease];
        [title setName: @"title"];
        [title setAttributeType: NSStringAttributeType];
        NSAttributeDescription *element = [[[NSAttributeDescription alloc] init] autorelease];
        [element setName: @"element"];
        [element setAttributeType: NSStringAttributeType];
        [element setDefaultValue: @"inside"];
        NSCompositeAttributeDescription *composite = [[[NSCompositeAttributeDescription alloc] init] autorelease];
        [composite setName: @"composite"];
        [composite setElements: @[element]];

        NSEntityDescription *parent = [[[NSEntityDescription alloc] init] autorelease];
        NSEntityDescription *child = [[[NSEntityDescription alloc] init] autorelease];
        [parent setName: @"Parent"];
        [child setName: @"Child"];
        [parent setProperties: @[title, derived, composite]];
        [parent setSubentities: @[child]];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities: @[parent, child]];

        checkAttributes(parent, derived, composite, NO);
        checkAttributes(child, derived, composite, YES);

        NSCompositeAttributeDescription *copy = [[composite copy] autorelease];
        CHECK([[copy elements] count] == 1 && [[copy elements] firstObject] != element);
        CHECK([[(NSDerivedAttributeDescription *) [[derived copy] autorelease] derivationExpression]
            isEqual: [derived derivationExpression]]);

        NSManagedObjectModel *merged = [NSManagedObjectModel modelByMergingModels: @[model]];
        for (NSString *name in @[@"Parent", @"Child"])
            checkAttributes([merged entitiesByName][name], derived, composite, YES);

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: model requiringSecureCoding: NO error: NULL];
        NSManagedObjectModel *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: data];
        CHECK(decoded != nil);
        for (NSString *name in @[@"Parent", @"Child"])
            checkAttributes([decoded entitiesByName][name], derived, composite, YES);

        // The sub-entity's copy of an element stays when the model comes into use, and takes the source's changes.
        NSAttributeDescription *kept = [[(NSCompositeAttributeDescription *) [child propertiesByName][@"composite"] elements] firstObject];
        [element setDefaultValue: @"changed"];
        // a model in use is immutable: what is changed below is copied before
        NSCompositeAttributeDescription *spare = [[composite copy] autorelease];
        NSDerivedAttributeDescription *spareDerived = [[derived copy] autorelease];
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *error = nil;
        // macOS takes composite attributes in a SQLite store only; Darling's SQLite store does not take them yet
        BOOL onDarling = [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
        NSURL *url = onDarling ? nil : [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
            [[NSProcessInfo processInfo] globallyUniqueString]]];
        CHECK([coordinator addPersistentStoreWithType: onDarling ? NSInMemoryStoreType : NSSQLiteStoreType configuration: nil
                                                  URL: url options: nil error: &error] != nil);
        CHECK([[(NSCompositeAttributeDescription *) [child propertiesByName][@"composite"] elements] firstObject] == kept);
        CHECK([[kept name] isEqual: @"element"] && [[kept defaultValue] isEqual: @"changed"]);
        NSAttributeDescription *now = [[(NSCompositeAttributeDescription *) [child propertiesByName][@"composite"] elements] firstObject];
        if (now != kept || ![[kept defaultValue] isEqual: @"changed"])   // what macOS does instead is to be seen
            NSLog(@"element: same object %d, kept %@=%@, now %@=%@", now == kept, [kept name], [kept defaultValue],
                  [now name], [now defaultValue]);

        // A decoded value of another class is left out.
        [spare setElements: (NSArray *) @[@"wrong"]];
        [spareDerived setDerivationExpression: (NSExpression *) @"wrong"];
        NSData *bad = [NSKeyedArchiver archivedDataWithRootObject: @[spare, spareDerived] requiringSecureCoding: NO error: NULL];
        NSArray *read = [NSKeyedUnarchiver unarchiveObjectWithData: bad];
        CHECK([read count] == 2 && [read[0] elements] == nil && [read[1] derivationExpression] == nil);
    }
    if (!failures)
        printf("PASS\n");
    return failures;
}
