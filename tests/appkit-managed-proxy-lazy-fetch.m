// Regression test for _NSManagedProxy lazy NSFetchRequest allocation.
// Non-CoreData nibs decode _NSManagedProxy with nil entityName and predicate;
// doing so must not allocate NSFetchRequest or look up NSEntityDescription.
#import <AppKit/AppKit.h>
#import <CoreData/CoreData.h>
#import <objc/runtime.h>
#include <stdlib.h>

static int gFetchAllocCount = 0;
static int gEntityLookupCount = 0;
static id (*gOrigFetchAlloc)(id, SEL) = NULL;
static id (*gOrigEntityForName)(id, SEL, NSString *, NSManagedObjectContext *) = NULL;

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

static id countingFetchAlloc(id self, SEL _cmd)
{
    if (self == [NSFetchRequest class])
        gFetchAllocCount++;
    return gOrigFetchAlloc(self, _cmd);
}

static id countingEntityForName(id self, SEL _cmd, NSString *name, NSManagedObjectContext *context)
{
    gEntityLookupCount++;
    return gOrigEntityForName(self, _cmd, name, context);
}

@interface KeyCoder : NSCoder {
    NSDictionary *_values;
}
- (instancetype)initWithValues:(NSDictionary *)values;
@end

@implementation KeyCoder
- (instancetype)initWithValues:(NSDictionary *)values
{
    if ((self = [super init]))
        _values = [values retain];
    return self;
}
- (BOOL)allowsKeyedCoding { return YES; }
- (id)decodeObjectForKey:(NSString *)key { return [_values objectForKey:key]; }
- (void)dealloc { [_values release]; [super dealloc]; }
@end

@interface UnkeyedCoder : NSCoder {
    NSArray *_values;
    NSUInteger _idx;
}
- (instancetype)initWithValues:(NSArray *)values;
@end

@implementation UnkeyedCoder
- (instancetype)initWithValues:(NSArray *)values
{
    if ((self = [super init]))
        _values = [values retain];
    return self;
}
- (BOOL)allowsKeyedCoding { return NO; }
- (id)decodeObject
{
    return _idx < [_values count] ? [_values objectAtIndex:_idx++] : nil;
}
- (void)dealloc { [_values release]; [super dealloc]; }
@end

@interface ProxyAccess : NSObject
- (id)entity;
- (id)entityName;
- (id)fetchPredicate;
- (void)setManagedObjectContext:(NSManagedObjectContext *)context;
@end

int main(void)
{
    @autoreleasepool
    {
        Method allocM = class_getClassMethod([NSFetchRequest class], @selector(alloc));
        Method entityM = class_getClassMethod([NSEntityDescription class],
                                              @selector(entityForName:inManagedObjectContext:));
        expect(allocM != NULL && entityM != NULL, @"CoreData methods found");
        gOrigFetchAlloc = (id (*)(id, SEL))method_getImplementation(allocM);
        gOrigEntityForName = (id (*)(id, SEL, NSString *, NSManagedObjectContext *))method_getImplementation(entityM);
        method_setImplementation(allocM, (IMP)countingFetchAlloc);
        method_setImplementation(entityM, (IMP)countingEntityForName);

        Class proxyCls = NSClassFromString(@"_NSManagedProxy");
        expect(proxyCls != Nil, @"_NSManagedProxy class exists");

        // Keyed decode without entityName or predicate.
        gFetchAllocCount = 0;
        gEntityLookupCount = 0;
        KeyCoder *emptyKeyed = [[[KeyCoder alloc] initWithValues:@{}] autorelease];
        id p1 = [[[proxyCls alloc] initWithCoder:emptyKeyed] autorelease];
        expect(p1 != nil, @"empty keyed proxy created");
        expect(gFetchAllocCount == 0, @"empty keyed decode must not allocate NSFetchRequest");
        expect([p1 entityName] == nil && [p1 fetchPredicate] == nil, @"empty keyed proxy stays nil");

        // Nil context with nil entityName does not touch NSEntityDescription or NSFetchRequest.
        [p1 setManagedObjectContext:nil];
        expect(gEntityLookupCount == 0, @"nil context and nil entityName skip entity lookup");
        expect(gFetchAllocCount == 0, @"nil context and nil entityName skip fetch allocation");

        // Non-nil context with nil entityName also skips entity lookup and fetch allocation.
        NSManagedObjectContext *ctx = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
        [p1 setManagedObjectContext:ctx];
        expect(gEntityLookupCount == 0, @"non-nil context and nil entityName skip entity lookup");
        expect(gFetchAllocCount == 0 && [p1 entity] == nil, @"non-nil context and nil entityName skip fetch allocation");

        // Unkeyed decode without valid entityName or predicate.
        gFetchAllocCount = 0;
        gEntityLookupCount = 0;
        UnkeyedCoder *emptyUnkeyed = [[[UnkeyedCoder alloc] initWithValues:@[[NSNull null], [NSNull null], [NSNull null]]] autorelease];
        id p2 = [[[proxyCls alloc] initWithCoder:emptyUnkeyed] autorelease];
        expect(p2 != nil, @"empty unkeyed proxy created");
        expect(gFetchAllocCount == 0 && gEntityLookupCount == 0, @"empty unkeyed decode must not allocate NSFetchRequest or look up entity");

        // Keyed decode with entityName and predicate still allocates and preserves both.
        gFetchAllocCount = 0;
        NSPredicate *pred = [NSPredicate predicateWithFormat:@"name == %@", @"alpha"];
        KeyCoder *fullKeyed = [[[KeyCoder alloc] initWithValues:@{ @"NSEntityName": @"Item", @"NSFetchPredicate": pred }] autorelease];
        id p3 = [[[proxyCls alloc] initWithCoder:fullKeyed] autorelease];
        expect(gFetchAllocCount == 1, @"entity keyed decode allocates NSFetchRequest");
        expect([[p3 entityName] isEqualToString:@"Item"] && [[p3 fetchPredicate] isEqual:pred],
               @"entityName and fetchPredicate preserved");

        // Clearing context on a proxy with entityName skips lookup and preserves fetchPredicate.
        gEntityLookupCount = 0;
        [p3 setManagedObjectContext:nil];
        expect(gEntityLookupCount == 0, @"nil context with entityName skips entity lookup");
        expect([p3 entity] == nil && [[p3 fetchPredicate] isEqual:pred],
               @"clearing context clears entity and preserves fetchPredicate");

        // Predicate-only keyed decode allocates NSFetchRequest and preserves predicate.
        gFetchAllocCount = 0;
        KeyCoder *predOnly = [[[KeyCoder alloc] initWithValues:@{ @"NSFetchPredicate": pred }] autorelease];
        id pPred = [[[proxyCls alloc] initWithCoder:predOnly] autorelease];
        expect(gFetchAllocCount == 1, @"predicate-only keyed decode allocates NSFetchRequest");
        expect([pPred entityName] == nil && [[pPred fetchPredicate] isEqual:pred],
               @"predicate-only fetchPredicate preserved");

        // Unkeyed decode with entityName and predicate still allocates and preserves both.
        gFetchAllocCount = 0;
        UnkeyedCoder *fullUnkeyed = [[[UnkeyedCoder alloc] initWithValues:@[@"Note", pred, @"ignored"]] autorelease];
        id p4 = [[[proxyCls alloc] initWithCoder:fullUnkeyed] autorelease];
        expect(gFetchAllocCount == 1, @"unkeyed decode with entityName allocates NSFetchRequest");
        expect([[p4 entityName] isEqualToString:@"Note"] && [[p4 fetchPredicate] isEqual:pred],
               @"unkeyed entityName and fetchPredicate preserved");

        method_setImplementation(allocM, (IMP)gOrigFetchAlloc);
        method_setImplementation(entityM, (IMP)gOrigEntityForName);

        NSLog(@"PASS: _NSManagedProxy lazy fetch request");
    }
    return 0;
}
