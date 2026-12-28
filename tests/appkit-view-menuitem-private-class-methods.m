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
// - +[NSMenuItem standardImportFromDeviceMenuItem] exists (encoding @16@0:8 on 64-bit, @8@0:4 on
//   32-bit), returns fresh, titled, enabled NSMenuItem instances with
//   NSMenuItemImportFromDeviceIdentifier and an empty NSMenu submenu that is the target of
//   submenuAction:.
// Prints PASS, or FAIL lines on stderr and exit status 1.
// No ARC.
// Build: clang -framework Cocoa appkit-view-menuitem-private-class-methods.m
#import <Cocoa/Cocoa.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <string.h>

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

		SEL importSel = sel_registerName("standardImportFromDeviceMenuItem");
		Method importMethod = class_getClassMethod([NSMenuItem class], importSel);
		CHECK(importMethod != NULL);
		if (importMethod != NULL) {
#if __LP64__
			CHECK(strcmp(method_getTypeEncoding(importMethod), "@16@0:8") == 0);
#else
			CHECK(strcmp(method_getTypeEncoding(importMethod), "@8@0:4") == 0);
#endif
			NSMenuItem *item1 = ((id (*)(id, SEL)) objc_msgSend)([NSMenuItem class], importSel);
			NSMenuItem *item2 = ((id (*)(id, SEL)) objc_msgSend)([NSMenuItem class], importSel);
			CHECK(item1 != nil && [item1 isKindOfClass:[NSMenuItem class]]);
			CHECK(item2 != nil && item2 != item1);
			CHECK([[item1 identifier] isEqualToString:NSMenuItemImportFromDeviceIdentifier]);
			CHECK([item1 submenu] != nil && [[item1 submenu] isKindOfClass:[NSMenu class]]);
			CHECK([[item1 submenu] numberOfItems] == 0);
			CHECK([[item1 submenu] autoenablesItems]);
			CHECK([[item1 title] length] > 0);
			CHECK(sel_isEqual([item1 action], sel_registerName("submenuAction:")));
			CHECK([item1 target] == [item1 submenu]);
			CHECK([item1 isEnabled] && ![item1 isHidden]);
			CHECK([item1 tag] == 0);
			CHECK([[item1 keyEquivalent] isEqualToString:@""]);

			[NSApplication sharedApplication]; // validation asks it for the target
			NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
			[menu addItem:item1];
			@try {
				[menu performActionForItemAtIndex:0];
			} @catch (NSException *exception) {
				CHECK(!"performing the item raises");
			}
			[menu update]; // after performing: a disabled item is not performed at all
			CHECK([item1 isEnabled]);
		}
	}
	if (failures) {
		return 1;
	}
	printf("PASS\n");
	return 0;
}
