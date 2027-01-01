// Copyright (C) 2026 Lubos Dolezel
//
// CFLAGS: -framework AppKit
//
// -toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar: gets YES for the default items that a toolbar takes, as
// its documentation says of an item on its way into the toolbar: a delegate may keep or set up only such items.
// It orders no window in. Exit status: the number of failed checks.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface Delegate : NSObject <NSToolbarDelegate> {
@public
    NSToolbarItem *inserted;
}
@end

@implementation Delegate
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"item" ];
}
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"item" ];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar
        itemForItemIdentifier: (NSString *) identifier
    willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    [item setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 20)] autorelease]];
    if (flag)
        inserted = item;
    return item;
}
@end

int main(void) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        Delegate *delegate = [[Delegate new] autorelease];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: YES] autorelease];
        [window setReleasedWhenClosed: NO];
        NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier: @"inserted-flag"] autorelease];
        [toolbar setDelegate: delegate];
        [window setToolbar: toolbar];

        BOOL ok = [[toolbar items] count] == 1 && [[toolbar items] objectAtIndex: 0] == delegate->inserted;
        printf("%s: the default item was asked for as one to be inserted\n", ok ? "PASS" : "FAIL");
        failures += !ok;
    }
    return failures;
}
