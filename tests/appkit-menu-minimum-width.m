// Copyright (C) 2026 Lubos Dolezel
//
// NSMenu's minimumWidth: the menu is at least that wide, its height does not change, and any value is stored as it
// is. An archive keeps the width; a copy does not (QUIRK). Observed through the public API on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static NSDictionary *archivedMenu(NSData *data)
{
    NSDictionary *archive = [NSPropertyListSerialization propertyListWithData: data options: 0 format: NULL error: NULL];
    for (id object in [archive objectForKey: @"$objects"])
        if ([object isKindOfClass: [NSDictionary class]] && [object objectForKey: @"NSMenuItems"] != nil)
            return object;
    return nil;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Menu"];
        if (![menu respondsToSelector: @selector(setMinimumWidth:)]) {
            printf("FAIL: NSMenu has no minimumWidth\n");
            return 1;
        }
        [menu addItemWithTitle: @"Item" action: NULL keyEquivalent: @""];
        NSSize natural = [menu size];
        expect([menu minimumWidth] == 0, "a new menu has no minimum width");

        [menu setMinimumWidth: 300.5];
        expect([menu minimumWidth] == 300.5, "the width is returned");
        expect([menu size].width == 300.5 && [menu size].height == natural.height, "the menu is as wide as its minimum width");
        [menu setMinimumWidth: 10];
        expect([menu minimumWidth] == 10 && NSEqualSizes([menu size], natural), "a smaller minimum does not narrow the menu");
        [menu setMinimumWidth: -5];
        expect([menu minimumWidth] == -5 && NSEqualSizes([menu size], natural), "a negative width is stored and has no effect");
        [menu setMinimumWidth: NAN];
        expect(isnan([menu minimumWidth]), "NaN is stored");
        [menu setMinimumWidth: 0];
        expect(NSEqualSizes([menu size], natural), "0 restores the natural size");

        NSMenu *submenu = [[NSMenu alloc] initWithTitle: @"Submenu"];
        [submenu addItemWithTitle: @"Item" action: NULL keyEquivalent: @""];
        [[menu itemAtIndex: 0] setSubmenu: submenu];
        [menu setMinimumWidth: 250];
        expect([menu size].width == 250 && NSEqualSizes([submenu size], natural), "a submenu has a width of its own");

        NSMenu *copy = [menu copy];
        // QUIRK: a copy has no minimum width. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
        expect([copy minimumWidth] == 0, "test_quirk_menu_copy_minimum_width: a copy has no minimum width");

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: menu requiringSecureCoding: NO error: NULL];
        expect([[archivedMenu(data) objectForKey: @"NSMenuMinimumWidth"] doubleValue] == 250, "the archive has the width");
        NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData: data error: NULL];
        [unarchiver setRequiresSecureCoding: NO];
        NSMenu *decoded = [unarchiver decodeObjectForKey: NSKeyedArchiveRootObjectKey];
        expect([decoded minimumWidth] == 250 && [decoded size].width == 250, "an unarchived menu has the width");
        data = [NSKeyedArchiver archivedDataWithRootObject: copy requiringSecureCoding: NO error: NULL];
        expect(archivedMenu(data) != nil && [archivedMenu(data) objectForKey: @"NSMenuMinimumWidth"] == nil,
               "the archive of a menu without one has no width");

        [unarchiver release];
        [copy release];
        [submenu release];
        [menu release];
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
