// Copyright (C) 2027 Lubos Dolezel
// guest test: selection in menus, palettes, subtitles, section headers, badges and the shortcuts of the user.
// Expected values were observed on macOS 26.7.3 and 27.3, the ones of older methods on 10.14.4 too.
// macOS shows a palette as one row; Darling one below the other.
// Build: clang -framework AppKit appkit-menu-selection-and-palettes.m
// https://developer.apple.com/documentation/appkit/nsmenu/selectionmode-swift.property
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

// Some checks are about what Darling does on purpose where macOS does something else.
static BOOL onDarling(void) {
    return access("/usr/libexec/darling", F_OK) == 0;
}

static int changes, actions;

@interface Target : NSObject
@end
@implementation Target
- (void) one: (id) sender { actions++; }
- (void) two: (id) sender { actions++; }
- (void) itemChanged: (NSNotification *) note { changes++; }
@end

static BOOL selected(NSMenu *menu, NSString *expected) {
    NSMutableString *digits = [NSMutableString string];
    for (NSMenuItem *item in [menu selectedItems])
        [digits appendFormat: @"%ld", (long) [menu indexOfItem: item]];
    if (![digits isEqualToString: expected])
        fprintf(stderr, "  selected: %s\n", [digits UTF8String]);
    return [digits isEqualToString: expected];
}

static NSMenu *makeMenu(Target *target) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Menu"] autorelease];
    for (int i = 0; i < 4; i++)
        [[menu addItemWithTitle: [NSString stringWithFormat: @"Item %d", i]
                         action: i < 2 ? @selector(one:) : @selector(two:) keyEquivalent: @""] setTarget: target];
    return menu;
}

static void checkSelection(Target *target) {
    NSMenu *menu = makeMenu(target);
    CHECK([menu selectionMode] == NSMenuSelectionModeAutomatic && selected(menu, @""));
    [menu performActionForItemAtIndex: 0];
    CHECK(selected(menu, @"") && actions == 1);

    // One for each action; choosing it again takes it back.
    [menu setSelectionMode: NSMenuSelectionModeSelectOne];
    [menu performActionForItemAtIndex: 0];
    [menu performActionForItemAtIndex: 2];
    CHECK(selected(menu, @"02"));
    [menu performActionForItemAtIndex: 1];
    CHECK(selected(menu, @"12"));
    [menu performActionForItemAtIndex: 1];
    CHECK(selected(menu, @"2"));
    [menu setSelectedItems: [NSArray arrayWithObjects: [menu itemAtIndex: 0], [menu itemAtIndex: 1], nil]];
    CHECK(selected(menu, @"01"));

    [menu setSelectionMode: NSMenuSelectionModeSelectAny];
    [menu setSelectedItems: [NSArray array]];
    [menu performActionForItemAtIndex: 0];
    [menu performActionForItemAtIndex: 1];
    CHECK(selected(menu, @"01"));
    // Changing the mode changes no item.
    [menu setSelectionMode: NSMenuSelectionModeSelectOne];
    CHECK(selected(menu, @"01"));
    [menu setSelectedItems: [NSArray arrayWithObject: [[NSMenuItem new] autorelease]]];
    CHECK(selected(menu, @""));
    [[menu itemAtIndex: 0] setState: NSControlStateValueMixed];
    [[menu itemAtIndex: 1] setState: NSControlStateValueOn];
    CHECK(selected(menu, @"1"));
    [menu setSelectedItems: [NSArray array]];
    CHECK([[menu itemAtIndex: 0] state] == NSControlStateValueMixed && [[menu itemAtIndex: 1] state] == NSControlStateValueOff);
    CHECK([[[menu copy] autorelease] selectionMode] == NSMenuSelectionModeSelectOne);
}

static void checkItems(Target *target) {
    NSMenu *menu = makeMenu(target);
    NSMenuItem *item = [menu itemAtIndex: 1];
    [[NSNotificationCenter defaultCenter] addObserver: target selector: @selector(itemChanged:)
                                                 name: NSMenuDidChangeItemNotification object: menu];
    CHECK(![menu menuChangedMessagesEnabled]);
    [menu setMenuChangedMessagesEnabled: NO];
    changes = 0;
    [item setTitle: @"One"];
    CHECK(changes == 1);
    [menu setMenuChangedMessagesEnabled: YES];
    CHECK(![menu menuChangedMessagesEnabled]);
    [[NSNotificationCenter defaultCenter] removeObserver: target];

    NSSize size = [menu size];
    [item setSubtitle: @""];
    CHECK([menu size].height == size.height);
    [item setSubtitle: @"Details"];
    CHECK([menu size].height > size.height);
    [item setSubtitle: nil];
    [item setBadge: [[[NSMenuItemBadge alloc] initWithString: @"New"] autorelease]];
    CHECK([menu size].height == size.height && [menu size].width > size.width);
    [item setBadge: nil];
    CHECK(NSEqualSizes([menu size], size));

    NSMenuItem *header = [NSMenuItem sectionHeaderWithTitle: @"Group"];
    [menu insertItem: header atIndex: 0];
    CHECK([menu size].height > size.height);
    CHECK(![header isSeparatorItem] && [header action] == NULL && [[[header copy] autorelease] isSectionHeader]);
    [menu setSelectedItems: [NSArray arrayWithObject: header]];
    CHECK(selected(menu, @"0"));
    [menu setSelectedItems: [NSArray array]];

    // What is archived. A badge cannot be: macOS raises, Darling leaves it out.
    [item setSubtitle: @"Details"];
    if (onDarling())
        [item setBadge: [[[NSMenuItemBadge alloc] initWithCount: 3] autorelease]];
    [menu setSelectionMode: NSMenuSelectionModeSelectAny];
    [menu setPresentationStyle: NSMenuPresentationStylePalette];
    NSMenu *back = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: menu]];
    CHECK([[back itemAtIndex: 0] isSectionHeader] && ![[back itemAtIndex: 1] isSectionHeader]);
    CHECK([[[back itemWithTitle: @"One"] subtitle] isEqualToString: @"Details"] && [[back itemWithTitle: @"One"] badge] == nil);
    CHECK([back selectionMode] == NSMenuSelectionModeSelectAny && [back presentationStyle] == NSMenuPresentationStylePalette);

    CHECK([menu highlightedItem] == nil && [menu attachedMenu] == nil && ![menu isAttached] && ![menu isTornOff]);
    NSObject *representation = [[[NSObject alloc] init] autorelease];
    [menu setContextMenuRepresentation: representation];
    [menu setTearOffMenuRepresentation: representation];
    if (onDarling())
        CHECK([menu contextMenuRepresentation] == representation && [menu tearOffMenuRepresentation] == representation);
    NSMenu *submenu = [[[NSMenu alloc] initWithTitle: @"More"] autorelease];
    CHECK(NSEqualPoints([menu locationForSubmenu: submenu], NSZeroPoint));
    NSMenuItem *child = [submenu addItemWithTitle: @"Child" action: NULL keyEquivalent: @""];
    [menu setSubmenu: submenu forItem: item];
    [item setHidden: YES];
    CHECK([child isHiddenOrHasHiddenAncestor]);
    [item setHidden: NO];
    CHECK(![child isHiddenOrHasHiddenAncestor]);
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void checkUserKeys(Target *target) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMenu *bar = [[[NSMenu alloc] initWithTitle: @"Bar"] autorelease];
    NSMenu *menu = makeMenu(target);
    [[bar addItemWithTitle: @"Edit" action: NULL keyEquivalent: @""] setSubmenu: menu];
    for (NSMenuItem *item in [menu itemArray])
        [item setKeyEquivalent: @"q"];
    CHECK([[[menu itemAtIndex: 0] userKeyEquivalent] isEqualToString: @""]);

    NSDictionary *keys = [NSDictionary dictionaryWithObjectsAndKeys: @"@~x", @"Item 0", @"@y", @"\033Edit\033Item 1",
                                                                     @"^$y", @"Item 2", @"@z", @"\033File\033Item 3", nil];
    [defaults setObject: keys forKey: @"NSUserKeyEquivalents"];
    spin(.3); // for the notification
    NSMenuItem *item = [menu itemAtIndex: 0];
    CHECK([[item userKeyEquivalent] isEqualToString: @"x"] && [[item keyEquivalent] isEqualToString: @"x"]);
    CHECK([item keyEquivalentModifierMask] == (NSEventModifierFlagCommand | NSEventModifierFlagOption));
    item = [menu itemAtIndex: 1];
    CHECK([[item keyEquivalent] isEqualToString: @"y"] && [item keyEquivalentModifierMask] == NSEventModifierFlagCommand);
    item = [menu itemAtIndex: 2];
    CHECK([item keyEquivalentModifierMask] == (NSEventModifierFlagControl | NSEventModifierFlagShift));
    item = [menu itemAtIndex: 3];
    CHECK([[item userKeyEquivalent] isEqualToString: @""] && [[item keyEquivalent] isEqualToString: @"q"]);
    // The application's own one comes back.
    [defaults removeObjectForKey: @"NSUserKeyEquivalents"];
    spin(.3);
    item = [menu itemAtIndex: 0];
    CHECK([[item keyEquivalent] isEqualToString: @"q"] && [item keyEquivalentModifierMask] == NSEventModifierFlagCommand);
}

static void checkPalettes(void) {
    NSArray *colors = [NSArray arrayWithObjects: [NSColor redColor], [NSColor greenColor], [NSColor blueColor], nil];
    __block int handled = 0;
    __block NSMenu *given = nil;
    NSMenu *palette = [NSMenu paletteMenuWithColors: colors titles: [NSArray arrayWithObject: @"Red"]
                                   selectionHandler: ^(NSMenu *menu) { handled++; given = menu; }];
    CHECK([palette presentationStyle] == NSMenuPresentationStylePalette && [palette numberOfItems] == 3);
    CHECK([palette selectionMode] == NSMenuSelectionModeSelectAny && ![palette autoenablesItems]);
    CHECK([[[palette itemAtIndex: 0] title] isEqualToString: @"Red"] && [[[palette itemAtIndex: 1] title] isEqualToString: @""]);
    CHECK([[palette itemAtIndex: 0] image] == nil && [[palette itemAtIndex: 0] action] == NULL);
    [palette performActionForItemAtIndex: 1];
    CHECK(handled == 1 && given == palette && selected(palette, @"1"));
    [palette performActionForItemAtIndex: 1];
    CHECK(handled == 2 && selected(palette, @""));
    // macOS has no size before the menu is shown.
    if (onDarling())
        CHECK([palette size].width > 14 && [palette size].height > 14);
    CHECK([[NSMenu paletteMenuWithColors: [NSArray array] titles: nil templateImage: nil selectionHandler: nil] numberOfItems] == 0);
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    alarm(60);
    Target *target = [[Target new] autorelease];
    checkSelection(target);
    checkItems(target);
    // macOS reads them once, when the program starts.
    if (onDarling())
        checkUserKeys(target);
    checkPalettes();
    [pool drain];
    if (failures == 0)
        printf("PASS appkit-menu-selection-and-palettes\n");
    return failures != 0;
}
