// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Licensed under the MIT license, the same as the rest of this project.
//
// QUIRK test. On macOS 26.7.3, +[NSView clipsToBounds] exists and answers NO, and
// +[NSMenuItem _systemImageNameForAction:tag:] exists and answers nil for a NULL action and for an
// action it does not know (neither class method exists on macOS 10.14.4). What is checked:
// - +[NSView clipsToBounds] exists (class_getClassMethod finds it) and answers NO;
// - +[NSMenuItem _systemImageNameForAction:tag:] exists, and answers nil instead of raising for an
//   unrecognized selector, for NULL and for an unknown action (as macOS), and for a standard action
//   (macOS answers a system image name there; Darling draws no menu images).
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
			id unknown = ((id (*)(id, SEL, SEL, NSInteger)) objc_msgSend)([NSMenuItem class], image, sel_registerName("noSuchAction:"), tag);
			CHECK(unknown == nil);
			id none = ((id (*)(id, SEL, SEL, NSInteger)) objc_msgSend)([NSMenuItem class], image, NULL, tag);
			CHECK(none == nil);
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
