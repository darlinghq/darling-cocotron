/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * A menu that is no longer the submenu of an item has no supermenu. The supermenu is not retained, so a menu
 * that kept it would give out a freed object once its former supermenu is gone.
 *
 * Checked on macOS 27.3 (arm64).
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void check(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    NSMenu *first = [[NSMenu alloc] initWithTitle: @"first"];
    NSMenu *second = [[NSMenu alloc] initWithTitle: @"second"];
    NSMenu *bar = [[NSMenu alloc] initWithTitle: @"bar"];
    NSMenuItem *item = [bar addItemWithTitle: @"item" action: NULL keyEquivalent: @""];

    [item setSubmenu: first];
    check([first supermenu] == bar, "a submenu has the menu of its item as its supermenu");
    [item setSubmenu: first];
    check([first supermenu] == bar, "setting the same submenu again keeps the supermenu");

    [item setSubmenu: second];
    check([first supermenu] == nil, "a submenu that was replaced has no supermenu");
    check([second supermenu] == bar, "the submenu that replaced it has one");

    [item setSubmenu: nil];
    check([second supermenu] == nil, "a submenu that was removed has no supermenu");

    // An item without a menu passes its menu on when it gets one, and takes it back
    NSMenuItem *loose = [[NSMenuItem alloc] initWithTitle: @"loose" action: NULL keyEquivalent: @""];
    [loose setSubmenu: first];
    check([first supermenu] == nil, "the submenu of an item outside a menu has no supermenu");
    [bar addItem: loose];
    check([first supermenu] == bar, "it gets one with its item");
    [bar removeItem: loose];
    check([first supermenu] == nil, "and loses it with its item");
    [loose setSubmenu: nil];
    [loose release];

    // The former supermenu is freed while the menu lives on
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    [item setSubmenu: first];
    [item setSubmenu: nil];
    [bar release];
    [inner drain];
    check([[[first supermenu] itemArray] count] == 0, "a menu outlives its former supermenu");

    [first release];
    [second release];
    [pool drain];
    return failures != 0;
}
