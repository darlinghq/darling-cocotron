/*
 * NSMenu's indexOfItem: family and NSPopUpButtonCell's answer -1 when nothing matches (documented contract), not
 * NSNotFound. -removeItemWithTitle: of an absent title leaves the items alone. NSPopUpButton
 * itself is not tested: creating items there synchronizes the title, which needs a display.
 *
 * Needs no display. No ARC.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Target : NSObject
- (void) act: (id) sender;
- (void) other: (id) sender;
@end

@implementation Target
- (void) act: (id) sender {}
- (void) other: (id) sender {}
@end

int main(void)
{
	@autoreleasepool {
		Target *target = [[[Target alloc] init] autorelease];
		NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"M"] autorelease];
		NSMenu *sub = [[[NSMenu alloc] initWithTitle: @"Sub"] autorelease];
		NSMenuItem *a = [menu addItemWithTitle: @"A" action: @selector(act:) keyEquivalent: @""];
		NSMenuItem *b = [menu addItemWithTitle: @"B" action: @selector(other:) keyEquivalent: @""];
		[a setTarget: target];
		[b setTag: 7];
		[b setRepresentedObject: @"rep"];
		[b setSubmenu: sub];
		NSMenuItem *foreign = [[[NSMenuItem alloc] initWithTitle: @"A" action: NULL keyEquivalent: @""] autorelease];

		CHECK([menu indexOfItem: a] == 0 && [menu indexOfItem: b] == 1);
		CHECK([menu indexOfItem: foreign] == -1);
		CHECK([menu indexOfItem: nil] == -1);
		CHECK([menu indexOfItemWithTitle: @"B"] == 1 && [menu indexOfItemWithTitle: @"Z"] == -1);
		CHECK([menu indexOfItemWithTag: 7] == 1 && [menu indexOfItemWithTag: 99] == -1);
		CHECK([menu indexOfItemWithRepresentedObject: @"rep"] == 1 && [menu indexOfItemWithRepresentedObject: @"nope"] == -1);
		CHECK([menu indexOfItemWithTarget: target andAction: @selector(act:)] == 0);
		CHECK([menu indexOfItemWithTarget: target andAction: @selector(other:)] == -1);
		CHECK([menu indexOfItemWithSubmenu: sub] == 1 && [menu indexOfItemWithSubmenu: menu] == -1);

		// NSPopUpButtonCell: the items are added through its menu, which avoids title synchronization (it
		// needs a display, which the unit runner lacks). The cell's indexOf* forward to the menu.
		NSPopUpButtonCell *cell = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];
		NSMenu *cellMenu = [cell menu];
		[cellMenu addItemWithTitle: @"One" action: NULL keyEquivalent: @""];
		NSMenuItem *two = [cellMenu addItemWithTitle: @"Two" action: NULL keyEquivalent: @""];
		[two setTag: 2];
		[two setRepresentedObject: @"two"];
		CHECK([cell indexOfItem: two] == 1 && [cell indexOfItem: foreign] == -1);
		CHECK([cell indexOfItemWithTitle: @"Two"] == 1 && [cell indexOfItemWithTitle: @"Three"] == -1);
		CHECK([cell indexOfItemWithTag: 2] == 1 && [cell indexOfItemWithTag: 50] == -1);
		CHECK([cell indexOfItemWithRepresentedObject: @"two"] == 1 && [cell indexOfItemWithRepresentedObject: @"x"] == -1);
		CHECK([cell indexOfItemWithTarget: nil andAction: @selector(zzz:)] == -1);

		// Removing an absent title changes nothing (it used to remove an invalid index).
		[cell removeItemWithTitle: @"Three"];
		CHECK([cellMenu numberOfItems] == 2 && [cellMenu itemAtIndex: 1] == two);
	}
	if (failures != 0) { printf("%d failures\n", failures); return 1; }
	printf("PASS: NSMenu indexOfItem family answers -1 when not found\n");
	return 0;
}
