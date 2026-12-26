// Copyright (C) 2026 Lubos Dolezel
//
// -[NSMenu _isUpdatedExcludingContentTypes:], a private method an application sends to each menu of its main menu
// tree with an integer mask while an action that collects the menu commands runs. A menu answers YES for any mask and does not update
// itself, validate its items or ask its delegate to do so. Provenance: the name and the shape of the call were
// observed in a guest app that raised "unrecognized selector" for it. Needs no window server. Build without ARC.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

@interface Delegate : NSObject <NSMenuDelegate> {
@public
    int updates, validations;
}
@end

@implementation Delegate
- (void) menuNeedsUpdate: (NSMenu *) menu {
    updates++;
}
- (BOOL) validateMenuItem: (NSMenuItem *) item {
    validations++;
    return YES;
}
- (void) act: (id) sender {
}
@end

static BOOL isUpdated(NSMenu *menu, NSUInteger mask) {
    return ((BOOL (*)(id, SEL, NSUInteger)) objc_msgSend)(menu, NSSelectorFromString(@"_isUpdatedExcludingContentTypes:"), mask);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        Delegate *delegate = [[[Delegate alloc] init] autorelease];
        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"M"] autorelease];
        NSMenu *submenu = [[[NSMenu alloc] initWithTitle: @"S"] autorelease];
        NSMenuItem *item = [menu addItemWithTitle: @"Item" action: @selector(act:) keyEquivalent: @""];
        NSMenuItem *host = [menu addItemWithTitle: @"Sub" action: NULL keyEquivalent: @""];
        [submenu addItemWithTitle: @"Inner" action: @selector(act:) keyEquivalent: @""];
        [item setTarget: delegate];
        [host setSubmenu: submenu];
        [menu setDelegate: delegate];

        SEL sel = NSSelectorFromString(@"_isUpdatedExcludingContentTypes:");
        expect([menu respondsToSelector: sel], "a menu responds to -_isUpdatedExcludingContentTypes:");
        if ([menu respondsToSelector: sel]) {
            expect(isUpdated(menu, 0x40000), "a menu is up to date for the mask an application passes (0x40000)");
            expect(isUpdated(menu, 0), "a menu is up to date for an empty mask");
            expect(isUpdated(menu, ~(NSUInteger) 0), "a menu is up to date for a full mask");
            expect(isUpdated(submenu, 0x40000), "a submenu is up to date");
            expect(isUpdated([[[NSMenu alloc] init] autorelease], 0x40000), "an empty untitled menu is up to date");
            expect(delegate->updates == 0, "the question does not send -menuNeedsUpdate: to the delegate");
            expect(delegate->validations == 0, "the question does not validate the items");
        }
    }
    return failures ? 1 : 0;
}
