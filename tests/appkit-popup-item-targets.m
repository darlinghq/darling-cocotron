/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A pop-up button cell performs the items of its menu that have no action of
 * their own or the pop-up action, without which menu validation disables them:
 * it is their target and their action is the pop-up action. That holds for
 * items it unarchives (nib files hold them without a target), for a menu it is
 * given with -setMenu:, and for items added to the menu later. Items with
 * another action or a submenu are left alone. Observed on macOS 26.7.3.
 *
 * No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

// What a nib holds for a pop-up button cell, as far as it matters here.
@interface CellArchive : NSObject <NSCoding> {
@public
	NSMenu *menu;
}
@end

@implementation CellArchive
- (void) encodeWithCoder: (NSCoder *) coder
{
	[coder encodeObject: menu forKey: @"NSMenu"];
	[coder encodeObject: @"" forKey: @"NSContents"];
	[coder encodeBool: YES forKey: @"NSUsesItemFromMenu"];
}
- (id) initWithCoder: (NSCoder *) coder
{
	return [self init];
}
@end

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

int main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	// Menu validation asks the application for the target of an action.
	[NSApplication sharedApplication];

	NSPopUpButtonCell *cell = [[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO];
	[cell addItemsWithTitles: [NSArray arrayWithObjects: @"One", @"Two", nil]];
	for (NSMenuItem *item in [cell itemArray])
		[item setTarget: nil];

	CellArchive *archive = [[CellArchive new] autorelease];
	archive->menu = [cell menu];

	NSMutableData *data = [NSMutableData data];
	NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
	[archiver setClassName: @"NSPopUpButtonCell" forClass: [CellArchive class]];
	[archiver encodeObject: archive forKey: @"root"];
	[archiver finishEncoding];
	NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
	NSPopUpButtonCell *copy = [unarchiver decodeObjectForKey: @"root"];
	[unarchiver finishDecoding];

	expect([copy numberOfItems] == 2, "the items are unarchived");
	for (NSMenuItem *item in [copy itemArray]) {
		printf("item %s action %s target %s\n", [[item title] UTF8String],
		       [item action] ? sel_getName([item action]) : "(null)",
		       [item target] == copy ? "the cell" : [item target] ? "other" : "(nil)");
		expect([item action] != NULL, "the item has an action");
		expect([item target] == copy, "the cell is the target of the item");
	}
	[[copy menu] update];
	for (NSMenuItem *item in [copy itemArray])
		expect([item isEnabled], "the item is enabled after validation");

	NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
	[menu addItemWithTitle: @"Three" action: NSSelectorFromString(@"_popUpItemAction:") keyEquivalent: @""];
	NSPopUpButtonCell *later = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];
	[later setMenu: menu];
	expect([[later itemAtIndex: 0] target] == later, "the cell is the target after -setMenu:");
	[menu update];
	expect([[later itemAtIndex: 0] isEnabled], "the item of the given menu is enabled after validation");

	NSMenu *mixed = [[[NSMenu alloc] initWithTitle: @""] autorelease];
	NSMenuItem *plain = [mixed addItemWithTitle: @"Plain" action: NULL keyEquivalent: @""];
	NSMenuItem *owned = [mixed addItemWithTitle: @"Owned" action: NULL keyEquivalent: @""];
	[owned setTarget: NSApp];
	NSMenuItem *custom = [mixed addItemWithTitle: @"Custom" action: @selector(hide:) keyEquivalent: @""];
	NSMenuItem *parent = [mixed addItemWithTitle: @"Parent" action: NULL keyEquivalent: @""];
	[mixed setSubmenu: [[[NSMenu alloc] initWithTitle: @"sub"] autorelease] forItem: parent];
	NSPopUpButtonCell *given = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];
	[given setMenu: mixed];
	NSMenuItem *added = [mixed addItemWithTitle: @"Added" action: NULL keyEquivalent: @""];
	SEL popUp = NSSelectorFromString(@"_popUpItemAction:");
	for (NSMenuItem *item in [NSArray arrayWithObjects: plain, owned, added, nil]) {
		printf("item %s\n", [[item title] UTF8String]);
		expect([item action] == popUp && [item target] == given, "the cell performs an item without an action");
	}
	expect([custom action] == @selector(hide:) && [custom target] == nil, "an item with an action is left alone");
	expect([parent action] != popUp && [parent target] != given, "an item with a submenu is left alone");
	[mixed update];
	expect([plain isEnabled] && [added isEnabled], "the adopted items are enabled after validation");

	[pool drain];
	printf("%d failure(s)\n", failures);
	return failures != 0;
}
