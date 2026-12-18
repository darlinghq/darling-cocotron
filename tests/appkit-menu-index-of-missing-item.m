/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSMenu indexOfItem:] answers the index of the item, or -1 when the item is not in the menu
 * (the public NSMenu documentation), not NSNotFound. -[NSPopUpButton indexOfItem:] answers the
 * same.
 *
 * Usage: appkit-menu-index-of-missing-item
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <AppKit/AppKit.h>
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

	NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"M"] autorelease];
	NSMenuItem *a = [menu addItemWithTitle: @"A" action: NULL keyEquivalent: @""];
	NSMenuItem *b = [menu addItemWithTitle: @"B" action: NULL keyEquivalent: @""];
	NSMenuItem *stray = [[[NSMenuItem alloc] initWithTitle: @"Stray" action: NULL keyEquivalent: @""] autorelease];

	expect([menu indexOfItem: a] == 0 && [menu indexOfItem: b] == 1, "an item in the menu answers its index");
	expect([menu indexOfItem: stray] == -1, "NSMenu indexOfItem: of an item not in the menu is -1");

	NSPopUpButton *button = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24) pullsDown: NO] autorelease];
	[button addItemWithTitle: @"One"];
	[button addItemWithTitle: @"Two"];
	NSMenuItem *two = [button itemAtIndex: 1];
	expect([button indexOfItem: two] == 1, "an item in the pop-up button answers its index");
	expect([button indexOfItem: stray] == -1, "NSPopUpButton indexOfItem: of an item not in the menu is -1");

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
