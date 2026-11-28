// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// The in-window menu strip takes room in a titled window's frame only while the application's main menu has items to
// show: without a menu a titled window's frame is its content rect (plus whatever the window system adds around it, which
// is not part of AppKit's frame), the strip appears when items are added (the window grows by the strip, the content is
// untouched) and goes when the last one is removed. Prints one PASS or FAIL line per check; exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUInteger titled = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable;
        NSRect content = NSMakeRect(100, 100, 300, 200);

        expect([[NSApp mainMenu] numberOfItems] == 0, @"the program starts without main menu items");

        NSWindow *plain = [[NSWindow alloc] initWithContentRect: content styleMask: titled
                                                        backing: NSBackingStoreBuffered defer: NO];
        NSRect frame = [plain frame];
        expect(frame.size.width == 300 && frame.size.height == 200, @"no menu: the frame is the content size");
        expect(NSEqualSizes([plain contentRectForFrameRect: frame].size, content.size), @"no menu: content rect of the frame");
        expect(NSEqualSizes([NSWindow frameRectForContentRect: content styleMask: titled].size, content.size),
              @"no menu: class-level frame computation");
        expect(![plain hasMainMenu], @"no menu: the window has no strip");

        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Main"];
        [NSApp setMainMenu: menu];
        expect(![plain hasMainMenu] && NSEqualSizes([plain frame].size, content.size),
              @"an empty menu: the strip is still not there");

        [menu addItem: [[NSMenuItem alloc] initWithTitle: @"File" action: NULL keyEquivalent: @""]];
        NSRect grown = [plain frame];
        expect([plain hasMainMenu] && grown.size.height > frame.size.height && grown.size.width == frame.size.width,
              @"the first item: the window grows by the strip");
        expect(NSEqualSizes([plain contentRectForFrameRect: grown].size, content.size), @"the first item: the content keeps its size");
        expect(grown.origin.x == frame.origin.x && grown.origin.y == frame.origin.y, @"the first item: the frame origin stays");

        NSWindow *later = [[NSWindow alloc] initWithContentRect: content styleMask: titled
                                                        backing: NSBackingStoreBuffered defer: NO];
        expect([later hasMainMenu] && NSEqualSizes([later frame].size, grown.size),
              @"a window made with a menu in place has the strip");

        NSWindow *borderless = [[NSWindow alloc] initWithContentRect: content styleMask: NSWindowStyleMaskBorderless
                                                             backing: NSBackingStoreBuffered defer: NO];
        expect(NSEqualSizes([borderless frame].size, content.size), @"a borderless window never has the strip");

        [NSApp setMainMenu: nil];
        expect(![plain hasMainMenu] && NSEqualSizes([plain frame].size, content.size), @"no menu again: the strip goes");
        expect(![later hasMainMenu] && NSEqualSizes([later frame].size, content.size), @"no menu again: the other window too");
    }
    return failures ? 1 : 0;
}
