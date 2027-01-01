// CFLAGS: -fobjc-arc -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// The primitive accessors of a managed object class take and return objects, also for scalar properties and also when
// the class declares them with a scalar type (counter below). Checked on macOS 26.7.3 (black-box).

#import <CoreData/CoreData.h>
#include <objc/message.h>
@interface Item : NSManagedObject @end
@implementation Item @end
@interface Item (Dyn)
@property(nonatomic, strong) NSString *title; @property(nonatomic) int32_t counter, primitiveCounter; @property(nonatomic) BOOL flag; @property(nonatomic, strong) NSSet *subs; @property(nonatomic, strong) Item *owner;
@end
@implementation Item (Dyn) @dynamic title, counter, primitiveCounter, flag, subs, owner; @end
static NSAttributeDescription *attr(NSString *n, NSAttributeType t) { NSAttributeDescription *a = [NSAttributeDescription new]; a.name = n; a.attributeType = t; a.optional = YES; return a; }
static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)
static id get(id object, NSString *name) { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
static void set(id object, NSString *name, id value) { ((void (*)(id, SEL, id))objc_msgSend)(object, NSSelectorFromString(name), value); }

int main(void) { @autoreleasepool {
	NSEntityDescription *e = [NSEntityDescription new]; e.name = @"Item"; e.managedObjectClassName = @"Item";
	NSRelationshipDescription *subs = [NSRelationshipDescription new], *owner = [NSRelationshipDescription new];
	subs.name = @"subs"; subs.destinationEntity = e; subs.maxCount = 0; subs.optional = YES; owner.name = @"owner"; owner.destinationEntity = e; owner.maxCount = 1; owner.optional = YES; subs.inverseRelationship = owner; owner.inverseRelationship = subs;
	e.properties = @[attr(@"title", NSStringAttributeType), attr(@"counter", NSInteger32AttributeType), attr(@"flag", NSBooleanAttributeType), attr(@"uRL", NSStringAttributeType), subs, owner];
	NSManagedObjectModel *m = [NSManagedObjectModel new]; m.entities = @[e];
	NSPersistentStoreCoordinator *c = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:m]; [c addPersistentStoreWithType:NSInMemoryStoreType configuration:nil URL:nil options:nil error:0];
	NSManagedObjectContext *x = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType]; x.persistentStoreCoordinator = c;
	Item *i = [[Item alloc] initWithEntity:e insertIntoManagedObjectContext:x], *j = [[Item alloc] initWithEntity:e insertIntoManagedObjectContext:x];
	for (NSString *name in @[@"primitiveTitle", @"setPrimitiveTitle:", @"primitiveCounter", @"setPrimitiveCounter:", @"primitiveFlag", @"primitiveSubs", @"setPrimitiveOwner:", @"primitiveURL"])
		CHECK([i respondsToSelector:NSSelectorFromString(name)]);
	CHECK(![i respondsToSelector:NSSelectorFromString(@"primitiveIsFlag")]);
	CHECK(![i respondsToSelector:NSSelectorFromString(@"primitiveNothing")]);
	Method setter = class_getInstanceMethod(object_getClass(i), NSSelectorFromString(@"setPrimitiveCounter:"));
	CHECK(setter && strcmp(method_getTypeEncoding(setter), "v@:@") == 0);
	set(i, @"setPrimitiveCounter:", @7);
	CHECK(i.counter == 7 && [[i valueForKey:@"counter"] isEqual:@7] && [get(i, @"primitiveCounter") isEqual:@7]);
	set(i, @"setPrimitiveCounter:", nil);
	CHECK(i.counter == 0);
	set(i, @"setPrimitiveTitle:", @"x");
	CHECK([i.title isEqualToString:@"x"]);
	set(i, @"setPrimitiveOwner:", j);
	CHECK(i.owner == j);
	if (!failures) printf("PASS\n");
} return failures; }
