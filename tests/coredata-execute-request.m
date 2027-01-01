// CFLAGS: -framework Foundation -framework CoreData -fobjc-arc
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// What -executeRequest:error: gives for fetches, asynchronous fetches, batch inserts and save requests. Expected values
// are those of macOS 26.7.3.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static const char *expected[] = {
	"status: NSBatchInsertResult type 0 result 1 error 0 keys (null) hooks 0",
	"  rows 2/b/(null) 7/a/1",
	"  changes 0 registered 2",
	"count: NSBatchInsertResult type 2 result 2 error 0 keys (null) hooks 0",
	"  rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null)",
	"  changes 0 registered 4",
	"ids: NSBatchInsertResult type 1 result 1 ids 1 error 0 keys (null) hooks 0",
	"  rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/e/(null)",
	"  changes 0 registered 5",
	"nothing: nil type 0 result (null) error 0 keys (null) hooks 0",
	"  rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/e/(null)",
	"  changes 0 registered 5",
	"missing required: nil type 0 result (null) error 1570 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,reason hooks 0",
	"  rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/e/(null)",
	"  changes 0 registered 5",
	"unknown key: nil type 0 result (null) error 1605 keys NSValidationErrorKey,NSValidationErrorObject hooks 0",
	"  rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/e/(null)",
	"  changes 0 registered 5",
	"wrong type: nil type 0 result (null) error 1550 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value hooks 0",
	"  rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/e/(null)",
	"  changes 0 registered 5",
	"same unique value: NSBatchInsertResult type 2 result 1 error 0 keys (null) hooks 0",
	"  rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/e/(null) 7/j/(null)",
	"  changes 0 registered 6",
	"same unique value, object trumps: NSBatchInsertResult type 2 result 0 error 0 keys (null) hooks 0",
	"  rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/e/(null) 7/j/(null)",
	"  changes 0 registered 6",
	"dictionary count 0",
	"dictionary count 0",
	"dictionary handler: calls 3 result 1 rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/dh1/(null) 7/dh2/(null) 7/e/(null) 7/j/(null)",
	"handler object Thing s (null) n 7",
	"handler object Thing s (null) n 7",
	"handler object Thing s (null) n 7",
	"object handler: calls 3 result 1 rows 2/b/(null) 7/a/1 7/c/(null) 7/d/(null) 7/dh1/(null) 7/dh2/(null) 7/e/(null) 7/j/(null) 7/mh1/(null) 7/mh2/(null)",
	"fetch: array 0 class known 1 count -1",
	"fetch count: NSAsynchronousFetchResult 10",
	"asynchronous: NSAsynchronousFetchResult done at return 0 final nil error 0 request 1 context 1 progress 0",
	"completion: main 1 final 10 error 0",
	"later: done 1 same result 1 final 10",
	"asynchronous of an unknown name: raises NSInternalInconsistencyException",
	"private queue insert 1",
	"private queue asynchronous done at return 0",
	"policy 0: 1 error 0",
	"  1=1 3=3",
	"policy 1: 1 error 0",
	"  1=1 3=3",
	"policy 2: 1 error 0",
	"  1=1 3=3",
	"policy 3: 1 error 0",
	"  1=1 3=3",
	"policy 4: 1 error 0",
	"  1=1 3=3",
	"fetch type 0: NSAsynchronousFetchResult final set count 2 last -1 request NSAsynchronousFetchRequest context 1",
	"fetch type 1: NSAsynchronousFetchResult final set count 2 last -1 request NSAsynchronousFetchRequest context 1",
	"fetch type 2: NSAsynchronousFetchResult final set count 2 last -1 request NSAsynchronousFetchRequest context 1",
	"fetch type 4: NSAsynchronousFetchResult final set count 1 last 2 request NSAsynchronousFetchRequest context 1",
	"save request: (null) error 134060",
	"type 0 class (null)",
	"type 100 class NSNumber",
	"type 200 class NSNumber",
	"type 300 class NSNumber",
	"type 400 class NSDecimalNumber",
	"type 500 class NSNumber",
	"type 600 class NSNumber",
	"type 700 class NSString",
	"type 800 class NSNumber",
	"type 900 class NSDate",
	"type 1000 class NSData",
	"type 1100 class NSUUID",
	"type 1200 class NSURL",
	"type 1800 class (null)",
	"missing: 0 1570 object entity Item key s value <null> keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,reason",
	"unknown: 0 1605 object Item key zz value (null) keys NSValidationErrorKey,NSValidationErrorObject",
	"null required: 0 1570 object entity Item key s value <null> keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,reason",
	"i given 0: 0 1550 object entity Item key i value 12 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"i given 1: 1 0 object (null) key (null) value (null) keys (null)",
	"s given 0: 1 0 object (null) key (null) value (null) keys (null)",
	"s given 1: 0 1550 object entity Item key s value 5 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"date given 0: 0 1550 object entity Item key date value 12 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"date given 1: 0 1550 object entity Item key date value 5 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"dec given 0: 0 1550 object entity Item key dec value 12 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"dec given 1: 1 0 object (null) key (null) value (null) keys (null)",
	"data given 0: 0 1550 object entity Item key data value 12 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"data given 1: 0 1550 object entity Item key data value 5 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"uuid given 0: 0 1550 object entity Item key uuid value 12 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"uuid given 1: 0 1550 object entity Item key uuid value 5 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"uri given 0: 0 1550 object entity Item key uri value 12 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"uri given 1: 0 1550 object entity Item key uri value 5 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"second bad: 0 1550 object entity Item key i value 2001-01-01 00:00:00 +0000 keys NSValidationErrorKey,NSValidationErrorObject,NSValidationErrorValue,key,reason,value",
	"unknown entity: raises NSInternalInconsistencyException",
	"save request with object: 0 134060 changes 1",
	"coordinator 0: array of 3",
	"coordinator 1: raises NSObjectInaccessibleException",
	"coordinator 2: NSBatchDeleteResult",
	"coordinator 3: NSBatchUpdateResult",
	"coordinator 4: NSBatchInsertResult",
	"coordinator 5: raises NSInvalidArgumentException",
NULL};
static unsigned line; static int bad;
static void compare(NSString *s)
{
	if (getenv("PRINT") != NULL) { puts([s UTF8String]); return; }
	if (line >= sizeof expected / sizeof *expected - 1 || strcmp([s UTF8String], expected[line])) { bad++; printf("FAIL %s\n  instead of %s\n", [s UTF8String], line < sizeof expected / sizeof *expected - 1 ? expected[line] : "-"); }
	line++;
}
#define show(...) compare([NSString stringWithFormat:__VA_ARGS__])
@interface Thing : NSManagedObject @end
static int hooks;
@implementation Thing
- (void)awakeFromInsert { [super awakeFromInsert]; hooks |= 1; }
- (void)willSave { [super willSave]; hooks |= 2; }
- (void)didSave { [super didSave]; hooks |= 4; }
- (BOOL)validateForInsert:(NSError **)e { hooks |= 8; return [super validateForInsert:e]; }
@end
static NSManagedObjectModel *model(void)
{
	NSEntityDescription *e = [[NSEntityDescription alloc] init]; [e setName:@"Thing"]; [e setManagedObjectClassName:@"Thing"];
	NSAttributeDescription *a = [[NSAttributeDescription alloc] init]; [a setName:@"n"]; [a setAttributeType:NSInteger32AttributeType]; [a setOptional:YES]; [a setDefaultValue:@7];
	NSAttributeDescription *s = [[NSAttributeDescription alloc] init]; [s setName:@"s"]; [s setAttributeType:NSStringAttributeType]; [s setOptional:NO];
	NSAttributeDescription *u = [[NSAttributeDescription alloc] init]; [u setName:@"u"]; [u setAttributeType:NSStringAttributeType]; [u setOptional:YES];
	[e setProperties:@[ a, s, u ]]; [e setUniquenessConstraints:@[ @[ @"u" ] ]];
	NSManagedObjectModel *m = [[NSManagedObjectModel alloc] init]; [m setEntities:@[ e ]]; return m;
}
static NSManagedObjectContext *x;
static NSString *rows(void)
{
	NSFetchRequest *f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"]; NSMutableArray *r = [NSMutableArray array];
	for (NSManagedObject *o in [x executeFetchRequest:f error:NULL]) [r addObject:[NSString stringWithFormat:@"%@/%@/%@", [o valueForKey:@"n"], [o valueForKey:@"s"], [o valueForKey:@"u"]]];
	return [[r sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}
static void insert(NSString *what, NSArray *objects, NSBatchInsertRequestResultType type)
{
	NSBatchInsertRequest *i = [NSBatchInsertRequest batchInsertRequestWithEntityName:@"Thing" objects:objects]; [i setResultType:type]; hooks = 0;
	@try {
		NSError *e = nil; NSBatchInsertResult *r = [x executeRequest:i error:&e]; id v = [r result];
		show(@"%@: %@ type %d result %@ error %d keys %@ hooks %d", what, r ? NSStringFromClass([r class]) : @"nil", (int)[r resultType], [v isKindOfClass:[NSArray class]] ? [NSString stringWithFormat:@"%d ids %d", (int)[v count], [[v lastObject] isKindOfClass:[NSManagedObjectID class]]] : v, (int)[e code], [[[[e userInfo] allKeys] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","], hooks);
	} @catch (NSException *e) { show(@"%@: raises %@", what, [e name]); }
	show(@"  rows %@", rows()); show(@"  changes %d registered %d", [x hasChanges], (int)[[x registeredObjects] count]); [x reset];
}
static void checkPolicies(void)
{
	@autoreleasepool {
		NSEntityDescription *e = [[NSEntityDescription alloc] init]; [e setName:@"Thing"];
		NSAttributeDescription *a = [[NSAttributeDescription alloc] init]; [a setName:@"n"]; [a setAttributeType:NSInteger32AttributeType]; [a setOptional:YES];
		NSAttributeDescription *u = [[NSAttributeDescription alloc] init]; [u setName:@"u"]; [u setAttributeType:NSStringAttributeType]; [u setOptional:YES];
		[e setProperties:@[ a, u ]]; [e setUniquenessConstraints:@[ @[ @"u" ] ]];
		NSManagedObjectModel *m = [[NSManagedObjectModel alloc] init]; [m setEntities:@[ e ]];
		NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]]];
		NSPersistentStoreCoordinator *c = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:m]; [c addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:NULL];
		NSManagedObjectContext *x = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType]; [x setPersistentStoreCoordinator:c];
		id policies[] = { NSErrorMergePolicy, NSMergeByPropertyStoreTrumpMergePolicy, NSMergeByPropertyObjectTrumpMergePolicy, NSOverwriteMergePolicy, NSRollbackMergePolicy };
		for (int i = 0; i < 5; i++) {
			[x executeRequest:[[NSBatchDeleteRequest alloc] initWithFetchRequest:[NSFetchRequest fetchRequestWithEntityName:@"Thing"]] error:NULL]; [x reset];
			[x setMergePolicy:policies[i]];
			for (int k = 0; k < 2; k++) {
				NSBatchInsertRequest *b = [NSBatchInsertRequest batchInsertRequestWithEntityName:@"Thing" objects:k ? @[ @{ @"u": @"1", @"n": @2 }, @{ @"u": @"3", @"n": @3 }, @{ @"u": @"1" } ] : @[ @{ @"u": @"1", @"n": @1 } ]]; [b setResultType:k == 1 ? NSBatchInsertRequestResultTypeObjectIDs : NSBatchInsertRequestResultTypeCount];
				NSError *q = nil; NSBatchInsertResult *r = [x executeRequest:b error:&q]; id v = [r result]; if (k) show(@"policy %d: %@ error %d", i, [v isKindOfClass:[NSArray class]] ? @([v count]) : v, (int)[q code]);
			}
			NSManagedObjectContext *y = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType]; [y setPersistentStoreCoordinator:c];
			NSMutableArray *s = [NSMutableArray array]; for (NSManagedObject *o in [y executeFetchRequest:[NSFetchRequest fetchRequestWithEntityName:@"Thing"] error:NULL]) { [y refreshObject:o mergeChanges:NO]; [s addObject:[NSString stringWithFormat:@"%@=%@", [o valueForKey:@"u"], [o valueForKey:@"n"]]]; }
			show(@"  %@", [[s sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "]);
		}
		NSFetchRequest *f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"];
		for (int t = 0; t < 4; t++) { int types[] = { NSManagedObjectResultType, NSManagedObjectIDResultType, NSDictionaryResultType, NSCountResultType }; [f setResultType:types[t]]; NSAsynchronousFetchResult *r = [x executeRequest:f error:NULL];
			show(@"fetch type %d: %@ final %@ count %d last %d request %@ context %d", types[t], NSStringFromClass([r class]), [r finalResult] ? @"set" : @"nil", (int)[[r finalResult] count], [[[r finalResult] lastObject] isKindOfClass:[NSNumber class]] ? [[[r finalResult] lastObject] intValue] : -1, [r fetchRequest] ? NSStringFromClass([[r fetchRequest] class]) : @"nil", [r managedObjectContext] == x); }
		NSSaveChangesRequest *s = [[NSSaveChangesRequest alloc] initWithInsertedObjects:nil updatedObjects:nil deletedObjects:nil lockedObjects:nil];
		@try { NSError *q = nil; id r = [x executeRequest:s error:&q]; show(@"save request: %@ error %d", NSStringFromClass([r class]), (int)[q code]); } @catch (NSException *q) { show(@"save request: raises %@", [q name]); }
		[[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
	}
}
// What a refusal says, save requests, and the coordinator's own -executeRequest:.
static void checkErrors(void)
{
	@autoreleasepool {
		NSAttributeType types[] = { 0, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 1100, 1200, 1800 };
		for (int i = 0; i < 14; i++) { NSAttributeDescription *a = [[NSAttributeDescription alloc] init]; [a setAttributeType:types[i]]; show(@"type %d class %@", (int)types[i], [a attributeValueClassName]); }
		NSEntityDescription *e = [[NSEntityDescription alloc] init]; [e setName:@"Item"];
		NSString *names[] = { @"i", @"s", @"date", @"dec", @"data", @"uuid", @"uri" };
		NSAttributeType kinds[] = { 200, 700, 900, 400, 1000, 1100, 1200 };
		NSMutableArray *properties = [NSMutableArray array];
		for (int i = 0; i < 7; i++) { NSAttributeDescription *a = [[NSAttributeDescription alloc] init]; [a setName:names[i]]; [a setAttributeType:kinds[i]]; [a setOptional:i != 1]; [properties addObject:a]; }
		[e setProperties:properties];
		NSManagedObjectModel *m = [[NSManagedObjectModel alloc] init]; [m setEntities:@[ e ]];
		NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]]];
		NSPersistentStoreCoordinator *c = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:m]; [c addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:NULL];
		NSManagedObjectContext *x = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType]; [x setPersistentStoreCoordinator:c];
		void (^insert)(NSString *, NSDictionary *) = ^(NSString *what, NSDictionary *d) {
			@try {
				NSError *q = nil; id r = [x executeRequest:[NSBatchInsertRequest batchInsertRequestWithEntityName:@"Item" objects:@[ d ]] error:&q];
				NSDictionary *info = [q userInfo]; id object = info[NSValidationObjectErrorKey];
				show(@"%@: %d %d object %@ key %@ value %@ keys %@", what, r != nil, (int)[q code], [object isKindOfClass:[NSEntityDescription class]] ? [@"entity " stringByAppendingString:[object name]] : object,
					info[NSValidationKeyErrorKey], info[NSValidationValueErrorKey], [[[info allKeys] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]);
			} @catch (NSException *q) { show(@"%@: raises %@", what, [q name]); }
		};
		insert(@"missing", @{ @"i": @1 });
		insert(@"unknown", @{ @"s": @"a", @"zz": @1 });
		insert(@"null required", @{ @"s": [NSNull null] });
		id values[] = { @"12", @5 };
		for (int k = 0; k < 7; k++)
			for (int v = 0; v < 2; v++)
				insert([NSString stringWithFormat:@"%@ given %d", names[k], v], k == 1 ? @{ @"s": values[v] } : @{ @"s": @"a", names[k]: values[v] });
		insert(@"second bad", @{ @"s": @"a", @"i": [NSDate dateWithTimeIntervalSinceReferenceDate:0] });
		@try { [x executeRequest:[NSBatchInsertRequest batchInsertRequestWithEntityName:@"Nothing" objects:@[ @{} ]] error:NULL]; show(@"unknown entity: no exception"); } @catch (NSException *q) { show(@"unknown entity: raises %@", [q name]); }
		NSManagedObject *o = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:x]; [o setValue:@"z" forKey:@"s"];
		NSError *q = nil; id r = [x executeRequest:[[NSSaveChangesRequest alloc] initWithInsertedObjects:[NSSet setWithObject:o] updatedObjects:nil deletedObjects:nil lockedObjects:nil] error:&q];
		show(@"save request with object: %d %d changes %d", r != nil, (int)[q code], [x hasChanges]); [x reset];
		NSFetchRequest *byEntity = [[NSFetchRequest alloc] init]; [byEntity setEntity:e];
		NSBatchUpdateRequest *u = [NSBatchUpdateRequest batchUpdateRequestWithEntityName:@"Item"]; [u setPropertiesToUpdate:@{ @"i": @3 }];
		NSBatchInsertRequest *bi = [NSBatchInsertRequest batchInsertRequestWithEntityName:@"Item" objects:@[ @{ @"s": @"c" } ]];
		NSArray *requests = @[ byEntity, [NSFetchRequest fetchRequestWithEntityName:@"Item"], [[NSBatchDeleteRequest alloc] initWithFetchRequest:[NSFetchRequest fetchRequestWithEntityName:@"Item"]], u, bi,
			[[NSAsynchronousFetchRequest alloc] initWithFetchRequest:byEntity completionBlock:nil] ];
		for (int k = 0; k < 6; k++) {
			@try { id res = [c executeRequest:requests[k] withContext:x error:NULL];
				show(@"coordinator %d: %@", k, [res isKindOfClass:[NSArray class]] ? [NSString stringWithFormat:@"array of %d", (int)[res count]] : res ? NSStringFromClass([res class]) : @"nil"); }
			@catch (NSException *ex) { show(@"coordinator %d: raises %@", k, [ex name]); }
		}
		[[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
	}
}
int main(void)
{
	@autoreleasepool {
		NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
		[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
		NSPersistentStoreCoordinator *c = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()];
		[c addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"s.sqlite"]] options:nil error:NULL];
		x = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType]; [x setPersistentStoreCoordinator:c];
		insert(@"status", @[ @{ @"s": @"a", @"u": @"1" }, @{ @"s": @"b", @"n": @2 } ], NSBatchInsertRequestResultTypeStatusOnly);
		insert(@"count", @[ @{ @"s": @"c" }, @{ @"s": @"d", @"n": [NSNull null] } ], NSBatchInsertRequestResultTypeCount);
		insert(@"ids", @[ @{ @"s": @"e" } ], NSBatchInsertRequestResultTypeObjectIDs);
		insert(@"nothing", @[], NSBatchInsertRequestResultTypeCount);
		insert(@"missing required", @[ @{ @"s": @"f" }, @{ @"n": @5 } ], NSBatchInsertRequestResultTypeCount);
		insert(@"unknown key", @[ @{ @"s": @"g", @"zz": @5 } ], NSBatchInsertRequestResultTypeCount);
		insert(@"wrong type", @[ @{ @"s": @"h", @"n": @"text" } ], NSBatchInsertRequestResultTypeCount);
		insert(@"same unique value", @[ @{ @"s": @"i", @"u": @"1" }, @{ @"s": @"j" } ], NSBatchInsertRequestResultTypeCount);
		[x setMergePolicy:NSMergeByPropertyObjectTrumpMergePolicy];
		insert(@"same unique value, object trumps", @[ @{ @"s": @"k", @"u": @"1" } ], NSBatchInsertRequestResultTypeCount);
		__block int calls = 0;
		NSBatchInsertRequest *i = [NSBatchInsertRequest batchInsertRequestWithEntityName:@"Thing" dictionaryHandler:^BOOL(NSMutableDictionary *d) { calls++; if (calls > 1) show(@"dictionary count %d", (int)[d count]); if (calls == 3) return YES; d[@"s"] = [NSString stringWithFormat:@"dh%d", calls]; return NO; }];
		NSBatchInsertResult *r = [x executeRequest:i error:NULL]; show(@"dictionary handler: calls %d result %@ rows %@", calls, [r result], rows()); [x reset];
		calls = 0; i = [NSBatchInsertRequest batchInsertRequestWithEntityName:@"Thing" managedObjectHandler:^BOOL(NSManagedObject *o) { calls++; show(@"handler object %@ s %@ n %@", NSStringFromClass([o class]), [o valueForKey:@"s"], [o valueForKey:@"n"]); if (calls == 3) return YES; [o setValue:[NSString stringWithFormat:@"mh%d", calls] forKey:@"s"]; return NO; }];
		r = [x executeRequest:i error:NULL]; show(@"object handler: calls %d result %@ rows %@", calls, [r result], rows()); [x reset];
		NSFetchRequest *f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"]; id v = [x executeRequest:f error:NULL];
		show(@"fetch: array %d class known %d count %d", [v isKindOfClass:[NSArray class]], [v isKindOfClass:[NSPersistentStoreResult class]], [v respondsToSelector:@selector(count)] ? (int)[v count] : -1);
		[f setResultType:NSCountResultType]; v = [x executeRequest:f error:NULL]; show(@"fetch count: %@ %@", NSStringFromClass([v class]), [v respondsToSelector:@selector(finalResult)] ? [[v finalResult] lastObject] : v);
		[f setResultType:NSManagedObjectResultType];
		__block int done = 0; __block NSAsynchronousFetchResult *got = nil;
		NSAsynchronousFetchRequest *a = [[NSAsynchronousFetchRequest alloc] initWithFetchRequest:f completionBlock:^(NSAsynchronousFetchResult *z) { done = 1; got = z; show(@"completion: main %d final %d error %d", [NSThread isMainThread], (int)[[z finalResult] count], (int)[[z operationError] code]); }];
		NSError *e = nil; NSAsynchronousFetchResult *z = [x executeRequest:a error:&e];
		show(@"asynchronous: %@ done at return %d final %@ error %d request %d context %d progress %d", NSStringFromClass([z class]), done, [z finalResult] ? @"set" : @"nil", (int)[e code], [z fetchRequest] == a, [z managedObjectContext] == x, [z progress] != nil);
		for (int k = 0; k < 50 && !done; k++) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
		show(@"later: done %d same result %d final %d", done, got == z, (int)[[z finalResult] count]);
		f = [NSFetchRequest fetchRequestWithEntityName:@"Nothing"]; a = [[NSAsynchronousFetchRequest alloc] initWithFetchRequest:f completionBlock:nil]; e = nil;
		@try { z = [x executeRequest:a error:&e]; show(@"asynchronous of an unknown name: %@ error %d", z ? @"result" : @"nil", (int)[e code]); } @catch (NSException *q) { show(@"asynchronous of an unknown name: raises %@", [q name]); }
		NSManagedObjectContext *p = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSPrivateQueueConcurrencyType]; [p setPersistentStoreCoordinator:c];
		[p performBlockAndWait:^{ NSBatchInsertRequest *b = [NSBatchInsertRequest batchInsertRequestWithEntityName:@"Thing" objects:@[ @{ @"s": @"z" } ]]; NSBatchInsertResult *q = [p executeRequest:b error:NULL]; show(@"private queue insert %@", [q result]);
			done = 0; NSAsynchronousFetchRequest *w = [[NSAsynchronousFetchRequest alloc] initWithFetchRequest:[NSFetchRequest fetchRequestWithEntityName:@"Thing"] completionBlock:^(NSAsynchronousFetchResult *y) { done = 1; }]; [p executeRequest:w error:NULL]; show(@"private queue asynchronous done at return %d", done); }];
		[[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
		checkPolicies();
		checkErrors();
	}
	if (getenv("PRINT") == NULL) { if (line != sizeof expected / sizeof *expected - 1) bad++; puts(bad ? "FAIL" : "PASS"); }
	return bad != 0;
}
