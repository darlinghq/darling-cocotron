/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * CoreData exports the class _NSPersistenceUtilities, a plain NSObject subclass (macOS 10.14.4 and 26.7.3 both
 * have it, with NSObject as the superclass). Darling's class answers any selector it does not know without
 * raising, like its other placeholder classes: the result is zero.
 *
 * Usage: coredata-persistence-utilities-class
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

int main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	Class cls = NSClassFromString(@"_NSPersistenceUtilities");
	expect(cls != Nil, "the class _NSPersistenceUtilities exists");
	if (cls != Nil) {
		expect(class_getSuperclass(cls) == [NSObject class], "its superclass is NSObject");
		id object = [[[cls alloc] init] autorelease];
		expect(object != nil, "an instance can be created");
		BOOL raised = NO;
		long result = -1;
		@try {
			result = ((long (*)(id, SEL))objc_msgSend)(object, sel_registerName("someSelectorNobodyImplements"));
		} @catch (NSException *exception) {
			raised = YES;
		}
		expect(!raised && result == 0, "an unknown selector does not raise and answers zero");
	}

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
