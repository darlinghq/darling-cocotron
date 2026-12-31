// CFLAGS: -framework Foundation -framework CoreData -fobjc-arc
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// Which requests made from an entity name know their entity after a context has used them. Expected values are those of
// macOS 26.7.3.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static NSManagedObjectModel *model(void)
{
	NSEntityDescription *e = [[NSEntityDescription alloc] init]; [e setName:@"Thing"];
	NSAttributeDescription *a = [[NSAttributeDescription alloc] init]; [a setName:@"n"]; [a setAttributeType:NSInteger32AttributeType]; [a setOptional:YES];
	[e setProperties:@[ a ]];
	NSManagedObjectModel *m = [[NSManagedObjectModel alloc] init]; [m setEntities:@[ e ]]; return m;
}
static NSString *entityOf(id request)
{
	@try { NSEntityDescription *e = [request entity]; return e ? [e name] : @"nil"; }
	@catch (NSException *x) { return @"raises"; }
}
static const char *expected[] = {
	"outside fetch unused: raises",
	"outside fetch executed: Thing",
	"outside fetch counted: Thing",
	"outside fetch counted, copy: Thing",
	"outside fetch through executeRequest: Thing",
	"outside giving a fetch to the coordinator: raises",
	"outside fetch through the coordinator: raises",
	"outside fetch of an unknown name: raises",
	"outside batch delete keeps the fetch: other",
	"outside batch delete unused: raises",
	"outside batch delete executed: Thing",
	"outside batch delete executed, given fetch: raises",
	"outside batch delete through the coordinator: raises",
	"outside batch update unused: raises",
	"outside batch update executed: Thing",
	"outside batch insert unused: raises",
	"outside batch insert executed: Thing",
	"outside asynchronous keeps the fetch: same",
	"outside asynchronous executed: Thing",
	"outside results controller: Thing",
	"in block fetch unused: raises",
	"in block fetch executed: Thing",
	"in block fetch counted: Thing",
	"in block fetch counted, copy: Thing",
	"in block fetch through executeRequest: Thing",
	"in block giving a fetch to the coordinator: raises",
	"in block fetch through the coordinator: raises",
	"in block fetch of an unknown name: raises",
	"in block batch delete keeps the fetch: other",
	"in block batch delete unused: raises",
	"in block batch delete executed: Thing",
	"in block batch delete executed, given fetch: raises",
	"in block batch delete through the coordinator: raises",
	"in block batch update unused: raises",
	"in block batch update executed: Thing",
	"in block batch insert unused: raises",
	"in block batch insert executed: Thing",
	"in block asynchronous keeps the fetch: same",
	"in block asynchronous executed: Thing",
	"in block results controller: Thing",
NULL};
static unsigned line; static int bad;
static void compare(NSString *s)
{
	if (getenv("PRINT") != NULL) { puts([s UTF8String]); return; }
	if (line >= sizeof expected / sizeof *expected - 1 || strcmp([s UTF8String], expected[line])) { bad++; printf("FAIL %s\n  instead of %s\n", [s UTF8String], line < sizeof expected / sizeof *expected - 1 ? expected[line] : "-"); }
	line++;
}
static void show(NSString *what, NSString *got) { compare([NSString stringWithFormat:@"%@: %@", what, got]); }
int main(void)
{
	@autoreleasepool {
		NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
		[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
		NSPersistentStoreCoordinator *c = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()];
		NSError *error = nil;
		[c addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"s.sqlite"]] options:nil error:&error];
		NSManagedObjectContext *x = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSPrivateQueueConcurrencyType];
		[x setPersistentStoreCoordinator:c];
		for (int inside = 0; inside < 2; inside++) {
			void (^work)(void) = ^{
				NSString *w = inside ? @"in block" : @"outside";
				[NSEntityDescription insertNewObjectForEntityForName:@"Thing" inManagedObjectContext:x]; [x save:NULL];
#define N(s) [w stringByAppendingString:@" " s]
				NSFetchRequest *f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"]; show(N("fetch unused"), entityOf(f));
				[x executeFetchRequest:f error:NULL]; show(N("fetch executed"), entityOf(f));
				f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"]; [x countForFetchRequest:f error:NULL]; show(N("fetch counted"), entityOf(f)); show(N("fetch counted, copy"), entityOf([f copy]));
				f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"]; [x executeRequest:f error:NULL]; show(N("fetch through executeRequest"), entityOf(f));
				f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"]; @try { [c executeRequest:f withContext:x error:NULL]; } @catch (NSException *e) { show(N("giving a fetch to the coordinator"), @"raises"); } show(N("fetch through the coordinator"), entityOf(f));
				f = [NSFetchRequest fetchRequestWithEntityName:@"Nothing"]; @try { [x executeFetchRequest:f error:NULL]; } @catch (NSException *e) {} show(N("fetch of an unknown name"), entityOf(f));
				f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"];
				NSBatchDeleteRequest *d = [[NSBatchDeleteRequest alloc] initWithFetchRequest:f];
				show(N("batch delete keeps the fetch"), [d fetchRequest] == f ? @"same" : @"other"); show(N("batch delete unused"), entityOf([d fetchRequest]));
				[x executeRequest:d error:NULL]; show(N("batch delete executed"), entityOf([d fetchRequest])); show(N("batch delete executed, given fetch"), entityOf(f));
				f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"]; d = [[NSBatchDeleteRequest alloc] initWithFetchRequest:f]; @try { [c executeRequest:d withContext:x error:NULL]; } @catch (NSException *e) { show(N("giving a batch delete to the coordinator"), @"raises"); } show(N("batch delete through the coordinator"), entityOf([d fetchRequest]));
				NSBatchUpdateRequest *u = [NSBatchUpdateRequest batchUpdateRequestWithEntityName:@"Thing"]; [u setPropertiesToUpdate:@{ @"n": @3 }]; show(N("batch update unused"), entityOf(u));
				[x executeRequest:u error:NULL]; show(N("batch update executed"), entityOf(u));
				NSBatchInsertRequest *i = [NSBatchInsertRequest batchInsertRequestWithEntityName:@"Thing" objects:@[ @{ @"n": @1 } ]]; show(N("batch insert unused"), entityOf(i));
				[x executeRequest:i error:NULL]; show(N("batch insert executed"), entityOf(i));
				f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"];
				NSAsynchronousFetchRequest *a = [[NSAsynchronousFetchRequest alloc] initWithFetchRequest:f completionBlock:nil];
				show(N("asynchronous keeps the fetch"), [a fetchRequest] == f ? @"same" : @"other"); [x executeRequest:a error:NULL]; show(N("asynchronous executed"), entityOf([a fetchRequest]));
				f = [NSFetchRequest fetchRequestWithEntityName:@"Thing"]; [f setSortDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:@"n" ascending:YES] ]];
				NSFetchedResultsController *r = [[NSFetchedResultsController alloc] initWithFetchRequest:f managedObjectContext:x sectionNameKeyPath:nil cacheName:nil]; [r performFetch:NULL]; show(N("results controller"), entityOf(f));
			};
			if (inside) [x performBlockAndWait:work]; else work();
		}
		[[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
	}
	if (getenv("PRINT") == NULL) { if (line != sizeof expected / sizeof *expected - 1) bad++; puts(bad ? "FAIL" : "PASS"); }
	return bad != 0;
}
