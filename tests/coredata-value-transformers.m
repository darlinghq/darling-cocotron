// CFLAGS: -framework Foundation -framework CoreData -fobjc-arc
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// In which direction the store uses the transformer of a transformable attribute, for each kind of transformer.
// Expected values are those of macOS 26.7.3.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static NSMutableString *calls;
@interface Color : NSObject <NSSecureCoding> { NSString *_name; } @property(copy) NSString *name; @end
@implementation Color
@synthesize name = _name;
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)c { [c encodeObject:_name forKey:@"n"]; }
- (instancetype)initWithCoder:(NSCoder *)c { if ((self = [super init])) _name = [c decodeObjectOfClass:[NSString class] forKey:@"n"]; return self; }
- (NSString *)description { return [@"Color " stringByAppendingString:_name ?: @"-"]; }
@end
// object to data in the forward direction
@interface ToData : NSValueTransformer @end
@implementation ToData
+ (Class)transformedValueClass { return [NSData class]; }
+ (BOOL)allowsReverseTransformation { return YES; }
- (id)transformedValue:(id)v { [calls appendFormat:@"f:%s ", [v isKindOfClass:[NSData class]] ? "data" : v ? "object" : "nil"]; return [v isKindOfClass:[NSString class]] ? [v dataUsingEncoding:NSUTF8StringEncoding] : nil; }
- (id)reverseTransformedValue:(id)v { [calls appendFormat:@"r:%s ", [v isKindOfClass:[NSData class]] ? "data" : v ? "object" : "nil"]; return [v isKindOfClass:[NSData class]] ? [[NSString alloc] initWithData:v encoding:NSUTF8StringEncoding] : nil; }
@end
// data to object in the forward direction, like the unarchiving transformers
@interface FromData : NSValueTransformer @end
@implementation FromData
+ (Class)transformedValueClass { return [NSString class]; }
+ (BOOL)allowsReverseTransformation { return YES; }
- (id)transformedValue:(id)v { [calls appendFormat:@"f:%s ", [v isKindOfClass:[NSData class]] ? "data" : v ? "object" : "nil"]; return [v isKindOfClass:[NSData class]] ? [[NSString alloc] initWithData:v encoding:NSUTF8StringEncoding] : [v dataUsingEncoding:NSUTF8StringEncoding]; }
- (id)reverseTransformedValue:(id)v { [calls appendFormat:@"r:%s ", [v isKindOfClass:[NSData class]] ? "data" : v ? "object" : "nil"]; return [v isKindOfClass:[NSData class]] ? [[NSString alloc] initWithData:v encoding:NSUTF8StringEncoding] : [v dataUsingEncoding:NSUTF8StringEncoding]; }
@end
@interface SecureSub : NSSecureUnarchiveFromDataTransformer @end
@implementation SecureSub
+ (NSArray<Class> *)allowedTopLevelClasses { return @[ [Color class], [NSArray class], [NSString class] ]; }
- (id)transformedValue:(id)v { [calls appendFormat:@"f:%s ", [v isKindOfClass:[NSData class]] ? "data" : v ? "object" : "nil"]; return [super transformedValue:v]; }
- (id)reverseTransformedValue:(id)v { [calls appendFormat:@"r:%s ", [v isKindOfClass:[NSData class]] ? "data" : v ? "object" : "nil"]; return [super reverseTransformedValue:v]; }
@end
static const char *expected[] = {
	"SQLite (null) string: saved 1 rows 1 value text error 0 calls | ",
	"SQLite (null) nil: saved 1 rows 1 value (null) error 0 calls | ",
	"SQLite (null) array: saved 1 rows 1 value a,b error 0 calls | ",
	"SQLite (null) own class: saved 1 rows 1 value Color red error 0 calls | ",
	"SQLite NSSecureUnarchiveFromData string: saved 1 rows 1 value text error 0 calls | ",
	"SQLite NSSecureUnarchiveFromData nil: saved 1 rows 1 value (null) error 0 calls | ",
	"SQLite NSSecureUnarchiveFromData array: saved 1 rows 1 value a,b error 0 calls | ",
	"SQLite NSSecureUnarchiveFromData own class: saved 0 rows 0 value (null) error 134060 calls | ",
	"SQLite NSSecureUnarchiveFromDataTransformer string: saved 1 rows 1 value text error 0 calls | ",
	"SQLite NSSecureUnarchiveFromDataTransformer nil: saved 1 rows 1 value (null) error 0 calls | ",
	"SQLite NSSecureUnarchiveFromDataTransformer array: saved 1 rows 1 value a,b error 0 calls | ",
	"SQLite NSSecureUnarchiveFromDataTransformer own class: saved 0 rows 0 value (null) error 134060 calls | ",
	"SQLite NSUnarchiveFromData string: saved 1 rows 1 value text error 0 calls | ",
	"SQLite NSUnarchiveFromData nil: saved 1 rows 1 value (null) error 0 calls | ",
	"SQLite NSUnarchiveFromData array: saved 1 rows 1 value a,b error 0 calls | ",
	"SQLite NSUnarchiveFromData own class: saved 0 rows 0 value (null) error 134060 calls | ",
	"SQLite NSKeyedUnarchiveFromData string: saved 1 rows 1 value text error 0 calls | ",
	"SQLite NSKeyedUnarchiveFromData nil: saved 1 rows 1 value (null) error 0 calls | ",
	"SQLite NSKeyedUnarchiveFromData array: saved 1 rows 1 value a,b error 0 calls | ",
	"SQLite NSKeyedUnarchiveFromData own class: saved 1 rows 1 value Color red error 0 calls | ",
	"SQLite ToData string: saved 1 rows 1 value text error 0 calls f:object | r:data ",
	"SQLite ToData nil: saved 1 rows 1 value (null) error 0 calls | ",
	"SQLite FromData string: saved 1 rows 1 value text error 0 calls f:object | r:data ",
	"SQLite FromData nil: saved 1 rows 1 value (null) error 0 calls | ",
	"SQLite SecureSub string: saved 1 rows 1 value text error 0 calls r:object | f:data ",
	"SQLite SecureSub nil: saved 1 rows 1 value (null) error 0 calls | ",
	"SQLite SecureSub array: saved 1 rows 1 value a,b error 0 calls r:object | f:data ",
	"SQLite SecureSub own class: saved 1 rows 1 value Color red error 0 calls r:object | f:data ",
	"InMemory (null) string: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory (null) nil: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory (null) array: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory (null) own class: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSSecureUnarchiveFromData string: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSSecureUnarchiveFromData nil: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSSecureUnarchiveFromData array: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSSecureUnarchiveFromData own class: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSSecureUnarchiveFromDataTransformer string: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSSecureUnarchiveFromDataTransformer nil: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSSecureUnarchiveFromDataTransformer array: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSSecureUnarchiveFromDataTransformer own class: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSUnarchiveFromData string: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSUnarchiveFromData nil: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSUnarchiveFromData array: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSUnarchiveFromData own class: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSKeyedUnarchiveFromData string: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSKeyedUnarchiveFromData nil: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSKeyedUnarchiveFromData array: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory NSKeyedUnarchiveFromData own class: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory ToData string: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory ToData nil: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory FromData string: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory FromData nil: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory SecureSub string: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory SecureSub nil: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory SecureSub array: saved 1 rows 0 value (null) error 0 calls | ",
	"InMemory SecureSub own class: saved 1 rows 0 value (null) error 0 calls | ",
	"SQLite NoSuchTransformer string: saved 1 rows 1 value text error 0 calls | ",
NULL};
static unsigned line; static int bad;
static void compare(NSString *s)
{
	if (getenv("PRINT") != NULL) { puts([s UTF8String]); return; }
	if (line >= sizeof expected / sizeof *expected - 1 || strcmp([s UTF8String], expected[line])) { bad++; printf("FAIL %s\n  instead of %s\n", [s UTF8String], line < sizeof expected / sizeof *expected - 1 ? expected[line] : "-"); }
	line++;
}
static void show(NSString *s) { compare(s); }
static NSString *text(id v) { return [v isKindOfClass:[NSArray class]] ? [v componentsJoinedByString:@","] : [v description]; }
static void roundTrip(NSString *storeType, NSString *name, id value, NSString *what)
{
	calls = [NSMutableString string]; NSString *got; NSError *e = nil; NSManagedObjectContext *x, *y; int saved = 0;
	NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]]];
	@try {
		NSEntityDescription *d = [[NSEntityDescription alloc] init]; [d setName:@"Thing"];
		NSAttributeDescription *a = [[NSAttributeDescription alloc] init]; [a setName:@"v"]; [a setAttributeType:NSTransformableAttributeType]; [a setOptional:YES]; if (name) [a setValueTransformerName:name];
		[d setProperties:@[ a ]]; NSManagedObjectModel *m = [[NSManagedObjectModel alloc] init]; [m setEntities:@[ d ]];
		NSPersistentStoreCoordinator *c = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:m]; [c addPersistentStoreWithType:storeType configuration:nil URL:url options:nil error:&e];
		x = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType]; [x setPersistentStoreCoordinator:c];
		[[NSEntityDescription insertNewObjectForEntityForName:@"Thing" inManagedObjectContext:x] setValue:value forKey:@"v"];
		saved = [x save:&e];
		// only the first call of the save: Darling asks the transformer once more when it reads the store back
		NSUInteger first = [calls rangeOfString:@" "].location; if (first != NSNotFound) [calls deleteCharactersInRange:NSMakeRange(first + 1, [calls length] - first - 1)];
		[calls appendString:@"| "];
		c = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:m]; [c addPersistentStoreWithType:storeType configuration:nil URL:url options:nil error:NULL];
		y = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType]; [y setPersistentStoreCoordinator:c];
		NSArray *f = [y executeFetchRequest:[NSFetchRequest fetchRequestWithEntityName:@"Thing"] error:NULL];
		got = [NSString stringWithFormat:@"saved %d rows %d value %@", saved, (int)[f count], text([[f lastObject] valueForKey:@"v"])];
	} @catch (NSException *q) { got = [NSString stringWithFormat:@"saved %d raises %@", saved, [q name]]; }
	show([NSString stringWithFormat:@"%@ %@ %@: %@ error %d calls %@", storeType, name, what, got, (int)[e code], calls]);
	[[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
}
int main(void)
{
	@autoreleasepool {
		[NSValueTransformer setValueTransformer:[[ToData alloc] init] forName:@"ToData"]; [NSValueTransformer setValueTransformer:[[FromData alloc] init] forName:@"FromData"]; [NSValueTransformer setValueTransformer:[[SecureSub alloc] init] forName:@"SecureSub"];
		Color *red = [[Color alloc] init]; red.name = @"red";
		for (NSString *type in @[ NSSQLiteStoreType, NSInMemoryStoreType ]) {
			for (id name in @[ [NSNull null], @"NSSecureUnarchiveFromData", @"NSSecureUnarchiveFromDataTransformer", @"NSUnarchiveFromData", @"NSKeyedUnarchiveFromData", @"ToData", @"FromData", @"SecureSub" ]) {
				NSString *n = name == [NSNull null] ? nil : name;
				roundTrip(type, n, @"text", @"string"); roundTrip(type, n, nil, @"nil");
				if (![n isEqual:@"ToData"] && ![n isEqual:@"FromData"]) { roundTrip(type, n, @[ @"a", @"b" ], @"array"); roundTrip(type, n, red, @"own class"); }
			}
		}
		roundTrip(NSSQLiteStoreType, @"NoSuchTransformer", @"text", @"string");
	}
	if (getenv("PRINT") == NULL) { if (line != sizeof expected / sizeof *expected - 1) bad++; puts(bad ? "FAIL" : "PASS"); }
	return bad != 0;
}
