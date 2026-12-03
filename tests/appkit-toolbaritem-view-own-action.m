// Copyright (C) 2026 fr4nck
//
// -[NSToolbarItem setAction:] and -setTarget: on an item whose view is a control. An application gives a custom control (DEVONthink's toolbar
// search field) its own action and target, and then sets the item's action and target for validation: the item's values are not sent to the
// control in place of its own, or the field's action never runs (DEVONthink's search field then did nothing when Return was pressed). A control
// that has no action of its own still receives the item's, as before. GUESS (not confirmed on a Mac): the item hands its action on to a control
// whose action is not set, or is the one the item handed it before.
// Build: clang -fobjc-arc -framework AppKit appkit-toolbaritem-view-own-action.m
// Not covered: validation of the item; a view that is not a control.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Receiver : NSObject
- (void)ownAction:(id)sender;
- (void)itemAction:(id)sender;
- (void)otherAction:(id)sender;
@end
@implementation Receiver
- (void)ownAction:(id)sender {}
- (void)itemAction:(id)sender {}
- (void)otherAction:(id)sender {}
@end

int main(void) {
    @autoreleasepool {
        Receiver *window = [Receiver new], *delegate = [Receiver new];

        // a control with its own action keeps it
        NSSearchField *field = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
        [field setAction:@selector(ownAction:)];
        [field setTarget:window];
        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:@"search"];
        [item setView:field];
        [item setAction:@selector(itemAction:)];
        [item setTarget:delegate];
        CHECK([field action] == @selector(ownAction:));
        CHECK([field target] == window);

        // a control without an action takes the item's, and follows a change of it
        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 40, 22)];
        NSToolbarItem *plain = [[NSToolbarItem alloc] initWithItemIdentifier:@"plain"];
        [plain setView:button];
        [plain setTarget:delegate];
        [plain setAction:@selector(itemAction:)];
        CHECK([button action] == @selector(itemAction:));
        CHECK([button target] == delegate);
        [plain setAction:@selector(otherAction:)];
        CHECK([button action] == @selector(otherAction:));
        [plain setTarget:window];
        CHECK([button target] == window);

        // order does not matter: the action first, then the target
        NSButton *second = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 40, 22)];
        NSToolbarItem *reversed = [[NSToolbarItem alloc] initWithItemIdentifier:@"reversed"];
        [reversed setView:second];
        [reversed setAction:@selector(itemAction:)];
        [reversed setTarget:delegate];
        CHECK([second action] == @selector(itemAction:) && [second target] == delegate);

        // an item without a view still keeps its own values
        NSToolbarItem *bare = [[NSToolbarItem alloc] initWithItemIdentifier:@"bare"];
        [bare setAction:@selector(itemAction:)];
        [bare setTarget:delegate];
        CHECK([bare action] == @selector(itemAction:) && [bare target] == delegate);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
