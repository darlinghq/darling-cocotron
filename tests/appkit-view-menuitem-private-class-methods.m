// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Licensed under the MIT license, the same as the rest of this project.
//
// QUIRK test (inference, nothing here was observed on macOS). An application launched
// under Darling was seen to look up, by selector at run time, a class method of NSView and to
// send a private class method to NSMenuItem. What is checked:
// - +[NSView clipsToBounds] exists (class_getClassMethod finds it) and answers NO; the
//   answer is a choice, macOS was not asked;
// - +[NSMenuItem _systemImageNameForAction:tag:] exists and answers nil instead of raising
//   for an unrecognized selector; that macOS answers nil is not observed.
// Prints PASS, or FAIL lines on stderr and exit status 1.
// No ARC.
// Build: clang -framework Cocoa appkit-view-menuitem-private-class-methods.m
#import <Cocoa/Cocoa.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void)
{
	@autoreleasepool {
		SEL clips = @selector(clipsToBounds);
		CHECK(class_getClassMethod([NSView class], clips) != NULL);
		CHECK(((BOOL (*)(id, SEL)) objc_msgSend)([NSView class], clips) == NO);

		SEL image = sel_registerName("_systemImageNameForAction:tag:");
		CHECK(class_getClassMethod([NSMenuItem class], image) != NULL);
		for (NSInteger tag = 0; tag < 2; tag++) {
			id name = ((id (*)(id, SEL, SEL, NSInteger)) objc_msgSend)([NSMenuItem class], image, @selector(copy:), tag);
			CHECK(name == nil);
		}
	}
	if (failures) {
		return 1;
	}
	printf("PASS\n");
	return 0;
}
