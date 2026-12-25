#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

@interface CustomMergePolicy : NSMergePolicy
@end

@implementation CustomMergePolicy
- (instancetype)init {
    return [super initWithMergeType:NSMergeByPropertyObjectTrumpMergePolicyType];
}
@end

#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); \
        return 1; \
    } \
} while (0)

static NSManagedObjectModel *makeItemModel(void) {
    NSEntityDescription *item = [[NSEntityDescription alloc] init];
    [item setName:@"Item"];
    [item setManagedObjectClassName:@"NSManagedObject"];

    NSAttributeDescription *name = [[NSAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:NSStringAttributeType];
    [name setOptional:YES];

    [item setProperties:[NSArray arrayWithObject:name]];
    NSManagedObjectModel *model = [[NSManagedObjectModel alloc] init];
    [model setEntities:[NSArray arrayWithObject:item]];
    [name release];
    [item release];
    return [model autorelease];
}

static int checkSQLitePolicies(CustomMergePolicy *custom) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"coredata-mp-%d.sqlite", (int)getpid()]];
    NSURL *url = [NSURL fileURLWithPath:path];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:path error:nil];

    NSManagedObjectModel *model = makeItemModel();
    NSPersistentStoreCoordinator *psc = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    NSError *err = nil;
    id store = [psc addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&err];
    CHECK(store != nil);
    CHECK(err == nil);

    NSManagedObjectContext *ctx = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
    [ctx setPersistentStoreCoordinator:psc];

    NSManagedObject *obj = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:ctx];
    [obj setValue:@"v0" forKey:@"name"];
    CHECK([ctx save:&err]);

    NSMergePolicy *errPolicy = [[NSMergePolicy alloc] initWithMergeType:NSErrorMergePolicyType];
    [ctx setMergePolicy:errPolicy];
    [obj setValue:@"v1" forKey:@"name"];
    err = nil;
    CHECK([ctx save:&err]);
    [errPolicy release];

    NSMergePolicy *objTrumpPolicy = [[NSMergePolicy alloc] initWithMergeType:NSMergeByPropertyObjectTrumpMergePolicyType];
    [ctx setMergePolicy:objTrumpPolicy];
    [obj setValue:@"v2" forKey:@"name"];
    err = nil;
    CHECK([ctx save:&err]);
    [objTrumpPolicy release];

    NSMergePolicyType rejectedTypes[4] = {
        NSMergeByPropertyStoreTrumpMergePolicyType,
        NSOverwriteMergePolicyType,
        NSRollbackMergePolicyType,
        (NSMergePolicyType)99
    };
    for (int i = 0; i < 4; i++) {
        NSMergePolicy *bad = [[NSMergePolicy alloc] initWithMergeType:rejectedTypes[i]];
        [ctx setMergePolicy:bad];
        [obj setValue:[NSString stringWithFormat:@"bad-%d", i] forKey:@"name"];
        err = nil;
        CHECK(![ctx save:&err]);
        CHECK(err != nil && [err code] == NSPersistentStoreOperationError);
        [bad release];
    }

    id rejectedObjs[3] = { nil, @"not-a-policy", custom };
    for (int i = 0; i < 3; i++) {
        [ctx setMergePolicy:rejectedObjs[i]];
        [obj setValue:[NSString stringWithFormat:@"badobj-%d", i] forKey:@"name"];
        err = nil;
        CHECK(![ctx save:&err]);
        CHECK(err != nil && [err code] == NSPersistentStoreOperationError);
    }

    [ctx release];
    [psc release];
    [fm removeItemAtPath:path error:nil];
    return 0;
}

int main(void) {
    @autoreleasepool {
        CHECK(NSErrorMergePolicyType == 0x00);
        CHECK(NSMergeByPropertyStoreTrumpMergePolicyType == 0x01);
        CHECK(NSMergeByPropertyObjectTrumpMergePolicyType == 0x02);
        CHECK(NSOverwriteMergePolicyType == 0x03);
        CHECK(NSRollbackMergePolicyType == 0x04);

        [NSMergePolicy class];
        CHECK(NSErrorMergePolicy != nil);
        CHECK(NSMergeByPropertyStoreTrumpMergePolicy != nil);
        CHECK(NSMergeByPropertyObjectTrumpMergePolicy != nil);
        CHECK(NSOverwriteMergePolicy != nil);
        CHECK(NSRollbackMergePolicy != nil);

        CHECK([NSMergePolicy errorMergePolicy] == NSErrorMergePolicy);
        CHECK([NSMergePolicy mergeByPropertyStoreTrumpMergePolicy] == NSMergeByPropertyStoreTrumpMergePolicy);
        CHECK([NSMergePolicy mergeByPropertyObjectTrumpMergePolicy] == NSMergeByPropertyObjectTrumpMergePolicy);
        CHECK([NSMergePolicy overwriteMergePolicy] == NSOverwriteMergePolicy);
        CHECK([NSMergePolicy rollbackMergePolicy] == NSRollbackMergePolicy);

        NSMergePolicy *globals[5] = {
            NSErrorMergePolicy,
            NSMergeByPropertyStoreTrumpMergePolicy,
            NSMergeByPropertyObjectTrumpMergePolicy,
            NSOverwriteMergePolicy,
            NSRollbackMergePolicy
        };
        NSMergePolicyType types[5] = {
            NSErrorMergePolicyType,
            NSMergeByPropertyStoreTrumpMergePolicyType,
            NSMergeByPropertyObjectTrumpMergePolicyType,
            NSOverwriteMergePolicyType,
            NSRollbackMergePolicyType
        };
        for (int i = 0; i < 5; i++) {
            CHECK([globals[i] mergeType] == types[i]);
            for (int j = i + 1; j < 5; j++) {
                CHECK(globals[i] != globals[j]);
            }
            NSMergePolicy *created = [[NSMergePolicy alloc] initWithMergeType:types[i]];
            CHECK(created != nil);
            CHECK([created mergeType] == types[i]);
            [created release];
        }

        NSMergePolicy *def = [[NSMergePolicy alloc] init];
        CHECK(def != nil);
        CHECK([def mergeType] == NSErrorMergePolicyType);
        [def release];

        CustomMergePolicy *custom = [[CustomMergePolicy alloc] init];
        CHECK(custom != nil);
        CHECK([custom isKindOfClass:[NSMergePolicy class]]);
        CHECK([custom mergeType] == NSMergeByPropertyObjectTrumpMergePolicyType);

        NSManagedObjectContext *ctx = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
        CHECK([ctx mergePolicy] == NSErrorMergePolicy);
        CHECK([(NSMergePolicy *)[ctx mergePolicy] mergeType] == NSErrorMergePolicyType);
        [ctx setMergePolicy:custom];
        [custom release];
        CHECK([ctx mergePolicy] == custom);
        CHECK([(NSMergePolicy *)[ctx mergePolicy] mergeType] == NSMergeByPropertyObjectTrumpMergePolicyType);
        CHECK(checkSQLitePolicies([ctx mergePolicy]) == 0);
        [ctx release];

        puts("PASS_COREDATA_MERGE_POLICY");
    }
    return 0;
}
