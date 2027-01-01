// Copyright (C) 2026 Darling Developers
//
// A menu delegate without -menuNeedsUpdate: fills its menu by naming the number of items (-numberOfItemsInMenu:)
// and then each one (-menu:updateItem:atIndex:shouldCancel:): the menu is cut or grown to that number, a negative
// number leaves it alone, and NO from an update ends the updates
// (https://developer.apple.com/documentation/appkit/nsmenudelegate/numberofitems(in:),
// https://developer.apple.com/documentation/appkit/nsmenudelegate/menu(_:update:at:shouldcancel:)).
// The menu is cancelled in -menuWillOpen:, so nothing is tracked. Needs a window server. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

@interface Filler : NSObject <NSMenuDelegate> {
@public
    NSInteger count, updates, stopAfter;
    BOOL inOrder;
}
@end
@implementation Filler
- (NSInteger) numberOfItemsInMenu: (NSMenu *) menu {
    return count;
}
- (BOOL) menu: (NSMenu *) menu updateItem: (NSMenuItem *) item atIndex: (NSInteger) index shouldCancel: (BOOL) cancel {
    if (index != updates || [menu indexOfItem: item] != index || cancel)
        inOrder = NO;
    updates++;
    [item setTitle: [NSString stringWithFormat: @"Item %ld", (long) index]];
    return updates != stopAfter;
}
- (void) menuWillOpen: (NSMenu *) menu {
    [menu cancelTracking];
}
@end

static BOOL leaverGone, updatedAfterGone;

// Gives up its only reference when it is asked for the number of items.
@interface Leaver : Filler
@end
@implementation Leaver
- (NSInteger) numberOfItemsInMenu: (NSMenu *) menu {
    [self release];
    return 2;
}
- (BOOL) menu: (NSMenu *) menu updateItem: (NSMenuItem *) item atIndex: (NSInteger) index shouldCancel: (BOOL) cancel {
    if (leaverGone)
        updatedAfterGone = YES;
    [item setTitle: @"Kept"];
    return YES;
}
- (void) dealloc {
    leaverGone = YES;
    [super dealloc];
}
@end

static NSString *titles(NSMenu *menu) {
    return [[[menu itemArray] valueForKey: @"title"] componentsJoinedByString: @","];
}

static void popUp(NSMenu *menu, NSWindow *window, Filler *filler, NSInteger count) {
    filler->count = count;
    filler->updates = 0;
    filler->inOrder = YES;
    [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(40, 150) inView: [window contentView]];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        alarm(60);
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window makeKeyAndOrderFront: nil];
        Filler *filler = [[Filler alloc] init];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Filled"];
        [menu setDelegate: filler];

        popUp(menu, window, filler, 3);
        expect([titles(menu) isEqualToString: @"Item 0,Item 1,Item 2"], "an empty menu is grown and filled");
        expect(filler->updates == 3 && filler->inOrder, "each item is updated once, in order");

        popUp(menu, window, filler, 1);
        expect([titles(menu) isEqualToString: @"Item 0"] && filler->updates == 1, "a longer menu is cut");

        popUp(menu, window, filler, -1);
        expect([menu numberOfItems] == 1 && filler->updates == 0, "a negative number leaves the items alone");

        filler->stopAfter = 1;
        popUp(menu, window, filler, 3);
        expect([menu numberOfItems] == 3 && filler->updates == 1, "NO ends the updates, the items stay");

        // Last: a delegate that is gone too early can crash what follows.
        Leaver *leaver = [[Leaver alloc] init];
        [menu setDelegate: leaver];
        [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(40, 150) inView: [window contentView]];
        expect(!updatedAfterGone && [titles(menu) isEqualToString: @"Kept,Kept"],
               "a delegate released in the callback lasts until the items are filled");

        [menu setDelegate: nil];
        [menu release];
        [filler release];
    }
    printf(failures ? "FAILED: %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
