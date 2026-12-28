// Copyright (C) 2026 Lubos Dolezel
//
// Binding the value of a table column to an array controller binds the table's content to that controller (Cocoa
// Bindings). A column that is bound to anything else, such as the user defaults controller, does not: the table has no
// content to read from it.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

static void spin(void)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
}

static void run(Class tableClass, id controller, const char *name)
{
	NSTableView *table = [[[tableClass alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
	NSTableColumn *flag = [[[NSTableColumn alloc] initWithIdentifier: @"flag"] autorelease];
	NSTableColumn *title = [[[NSTableColumn alloc] initWithIdentifier: @"title"] autorelease];
	[table addTableColumn: flag];
	[table addTableColumn: title];
	printf("%s\n", name);
	@try {
		[flag bind: @"value" toObject: [NSUserDefaultsController sharedUserDefaultsController] withKeyPath: @"values.oaFlag"
				options: nil];
		spin(); // the table looks at its bindings on the next pass of the run loop
		expect([table infoForBinding: @"content"] == nil, "a user defaults binding does not bind the content");
		[title bind: @"value" toObject: controller withKeyPath: @"arrangedObjects.title" options: nil];
		spin();
		expect([[table infoForBinding: @"content"] objectForKey: NSObservedObjectKey] == controller,
				"the column bound to the controller binds the content to it");
		[table reloadData];
		expect([table numberOfRows] == 2, "two rows");
	} @catch (NSException *e) {
		printf("FAIL: %s\n", [[e reason] UTF8String]);
		failures++;
	}
}

int main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	[NSApplication sharedApplication];
	NSArray *rows = [NSArray arrayWithObjects: [NSDictionary dictionaryWithObject: @"a" forKey: @"title"],
			[NSDictionary dictionaryWithObject: @"b" forKey: @"title"], nil];
	NSArrayController *array = [[[NSArrayController alloc] initWithContent: rows] autorelease];
	run([NSTableView class], array, "table view");
	NSTreeController *tree = [[[NSTreeController alloc] init] autorelease];
	[tree setChildrenKeyPath: @"children"];
	[tree setContent: rows];
	run([NSOutlineView class], tree, "outline view");
	[pool release];
	printf(failures ? "FAIL: %d\n" : "PASS\n", failures);
	return failures != 0;
}
