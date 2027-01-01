// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// The first menu of the main menu carries the application name, whatever title its item has (Apple Human Interface
// Guidelines, "The App Menu"); the menu strip inside a window follows the menu bar in this. The strip is AppKit of
// Darling, so its methods are reached by name. -setAppleMenu: (not public) leaves the main menu as it is (black-box,
// macOS 26.7.3). Prints one PASS or FAIL line per check; exits non-zero on a FAIL. With an argument, it instead stays on
// screen for that many seconds with a sample menu, to be looked at.
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static NSMenu *mainMenuWithFirstTitle(NSString *title) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Main"] autorelease];
    for (NSString *name in @[ title, @"File", @"Edit" ]) {
        NSMenuItem *item = [menu addItemWithTitle: name action: NULL keyEquivalent: @""];
        NSMenu *sub = [[[NSMenu alloc] initWithTitle: name] autorelease];
        [sub addItemWithTitle: @"Entry" action: NULL keyEquivalent: @""];
        [item setSubmenu: sub];
    }
    return menu;
}

static id stripOfWindow(NSWindow *window) {
    for (NSView *view in [[[window contentView] superview] subviews]) {
        if ([view isKindOfClass: NSClassFromString(@"NSMainMenuView")])
            return view;
    }
    return nil;
}

static NSString *stripTitle(id strip, NSUInteger index) {
    NSMenuItem *item = [[[strip menu] itemArray] objectAtIndex: index];
    return [strip performSelector: NSSelectorFromString(@"displayTitleForItem:") withObject: item];
}

static NSSize textSize(id strip, NSUInteger index) {
    NSMenuItem *item = [[[strip menu] itemArray] objectAtIndex: index];
    return ((NSSize(*)(id, SEL, id)) objc_msgSend)(strip, NSSelectorFromString(@"textSizeForItem:"), item);
}

static NSUInteger indexAt(id strip, CGFloat x) {
    return ((NSUInteger(*)(id, SEL, NSPoint)) objc_msgSend)(strip, NSSelectorFromString(@"itemIndexAtPoint:"),
                                                          NSMakePoint(x, 11));
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *name = @"Menu Strip Sample";
        [[NSProcessInfo processInfo] setProcessName: name];
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp setMainMenu: mainMenuWithFirstTitle(@"Apple")];
        [NSApp finishLaunching];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 420, 120)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"In-window menu"];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1.0]];

        if (argc > 1) {
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: atof(argv[1])]];
            return 0;
        }

        id strip = stripOfWindow(window);
        if (strip == nil || ![window hasMainMenu]) {
            printf("SKIP: no in-window menu strip\n");
            return 77;
        }

        expect([stripTitle(strip, 0) isEqualToString: name], @"the first title is the application name");
        expect([stripTitle(strip, 1) isEqualToString: @"File"], @"the second title is its own");
        expect([[[[NSApp mainMenu] itemAtIndex: 0] title] isEqualToString: @"Apple"], @"the item keeps its title");

        CGFloat plain = [name sizeWithAttributes: @{NSFontAttributeName : [NSFont menuBarFontOfSize: 0]}].width;
        expect(textSize(strip, 0).width > plain, @"the title is measured in bold");
        expect(indexAt(strip, 10 + 11 + textSize(strip, 0).width - 2) == 0, @"the end of the name selects the first menu");
        expect(indexAt(strip, 10 + 22 + textSize(strip, 0).width + 15) == 1, @"the next title begins after the name");

        NSMenu *apple = [[[NSMenu alloc] initWithTitle: @"Apple"] autorelease];
        [NSApp performSelector: NSSelectorFromString(@"setAppleMenu:") withObject: apple];
        expect([[NSApp mainMenu] numberOfItems] == 3 && [apple supermenu] == nil,
               @"-setAppleMenu: leaves the main menu as it is");

        [NSApp setMainMenu: mainMenuWithFirstTitle(@"")];
        expect([stripTitle(strip, 0) isEqualToString: name], @"a later main menu, first item without a title");

        [[[NSApp mainMenu] itemAtIndex: 0] setTitle: @"Other"];
        expect([stripTitle(strip, 0) isEqualToString: name], @"a changed title of the first item");
    }
    return failures ? 1 : 0;
}
