// NSObjectController add:/remove: and NSUserInterfaceValidations
// (validateUserInterfaceItem: / validateMenuItem:) on NSObjectController,
// NSArrayController, and NSTreeController. Needs no window server. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

extern void CGSSetDenyWindowServerConnections(int);

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

int main(void) {
    @autoreleasepool {
        CGSSetDenyWindowServerConnections(1);
        [NSApplication sharedApplication];

        NSObjectController *oc =
                [[[NSObjectController alloc] init] autorelease];
        expect([oc isEditable] == NO && [oc canAdd] == NO && [oc canRemove] == NO,
               "OC default init is not editable and cannot add or remove");
        [oc setEditable: YES];
        [oc setObjectClass: [NSMutableDictionary class]];

        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"OC"] autorelease];
        NSMenuItem *addItem = [menu addItemWithTitle: @"Add"
                                              action: @selector(add:)
                                       keyEquivalent: @""];
        [addItem setTarget: oc];
        NSMenuItem *removeItem = [menu addItemWithTitle: @"Remove"
                                                 action: @selector(remove:)
                                          keyEquivalent: @""];
        [removeItem setTarget: oc];
        NSMenuItem *insertItem = [menu addItemWithTitle: @"Insert"
                                                 action: @selector(insert:)
                                          keyEquivalent: @""];
        [insertItem setTarget: oc];
        NSMenuItem *nullItem = [menu addItemWithTitle: @"Null"
                                               action: NULL
                                        keyEquivalent: @""];
        [nullItem setTarget: oc];
        NSMenuItem *lifecycleItem = [menu addItemWithTitle: @"SetEditable"
                                                    action: @selector(setEditable:)
                                             keyEquivalent: @""];
        [lifecycleItem setTarget: oc];
        NSMenuItem *copyItem = [menu addItemWithTitle: @"Copy"
                                               action: @selector(copy:)
                                        keyEquivalent: @""];
        [copyItem setTarget: oc];

        expect([oc conformsToProtocol: @protocol(NSUserInterfaceValidations)],
               "NSObjectController conforms to NSUserInterfaceValidations");
        expect([oc validateUserInterfaceItem: nil] == NO,
               "OC validateUserInterfaceItem nil item is NO");
        expect([oc validateUserInterfaceItem: addItem] == YES,
               "OC validateUserInterfaceItem add: is YES when editable");
        expect([oc validateMenuItem: addItem] == YES,
               "OC validateMenuItem add: is YES when editable");
        expect([oc validateUserInterfaceItem: removeItem] == NO,
               "OC validateUserInterfaceItem remove: is NO when content is nil");
        expect([oc validateUserInterfaceItem: insertItem] == NO,
               "OC validateUserInterfaceItem insert: is NO on NSObjectController");
        expect([oc validateUserInterfaceItem: nullItem] == NO,
               "OC validateUserInterfaceItem NULL action is NO");
        expect([oc validateUserInterfaceItem: lifecycleItem] == NO,
               "OC validateUserInterfaceItem setEditable: is NO");
        expect([oc validateUserInterfaceItem: copyItem] == NO,
               "OC validateUserInterfaceItem unknown copy: is NO");

        NSToolbarItem *tbAdd = [[[NSToolbarItem alloc] initWithItemIdentifier: @"add"] autorelease];
        [tbAdd setAction: @selector(add:)];
        [tbAdd setTarget: oc];
        NSToolbarItem *tbLifecycle = [[[NSToolbarItem alloc] initWithItemIdentifier: @"ed"] autorelease];
        [tbLifecycle setAction: @selector(setEditable:)];
        [tbLifecycle setTarget: oc];
        expect([oc validateUserInterfaceItem: tbAdd] == YES,
               "OC validates NSToolbarItem add:");
        expect([oc validateUserInterfaceItem: tbLifecycle] == NO,
               "OC rejects NSToolbarItem setEditable:");

        [menu update];
        expect([addItem isEnabled] == YES, "menu update enables OC add:");
        expect([removeItem isEnabled] == NO, "menu update disables OC remove:");
        expect([lifecycleItem isEnabled] == NO, "menu update disables OC setEditable:");

        [oc add: nil];
        id added = [oc content];
        expect(added != nil, "OC add: populates content via newObject");
        expect([oc validateUserInterfaceItem: removeItem] == YES,
               "OC validateUserInterfaceItem remove: is YES after add:");

        [oc setObjectClass: [NSMutableArray class]];
        [oc add: nil];
        id replaced = [oc content];
        expect(replaced != nil && replaced != added &&
               [replaced isKindOfClass: [NSMutableArray class]],
               "OC add: replaces existing content using custom objectClass");

        [oc setEditable: NO];
        expect([oc validateUserInterfaceItem: addItem] == NO,
               "OC add: disabled when not editable");
        expect([oc validateUserInterfaceItem: removeItem] == NO,
               "OC remove: disabled when not editable");
        [oc remove: nil];
        expect([oc content] == replaced,
               "OC remove: is a no-op when not editable");
        [oc add: nil];
        expect([oc content] == replaced,
               "OC add: is a no-op when not editable");

        [oc setEditable: YES];
        [menu update];
        expect([removeItem isEnabled] == YES,
               "menu update re-enables OC remove: when editable");
        [oc remove: nil];
        expect([oc content] == nil, "OC remove: clears content");
        expect([oc validateUserInterfaceItem: removeItem] == NO,
               "OC remove: disabled after remove:");

        NSArrayController *ac = [[[NSArrayController alloc]
                initWithContent: [NSMutableArray array]] autorelease];
        [ac setEditable: YES];
        NSMenu *acMenu = [[[NSMenu alloc] initWithTitle: @"AC"] autorelease];
        NSMenuItem *acAdd = [acMenu addItemWithTitle: @"Add" action: @selector(add:) keyEquivalent: @""];
        [acAdd setTarget: ac];
        NSMenuItem *acRemove = [acMenu addItemWithTitle: @"Remove" action: @selector(remove:) keyEquivalent: @""];
        [acRemove setTarget: ac];
        NSMenuItem *acInsert = [acMenu addItemWithTitle: @"Insert" action: @selector(insert:) keyEquivalent: @""];
        [acInsert setTarget: ac];
        NSMenuItem *acNext = [acMenu addItemWithTitle: @"Next" action: @selector(selectNext:) keyEquivalent: @""];
        [acNext setTarget: ac];
        NSMenuItem *acPrev = [acMenu addItemWithTitle: @"Prev" action: @selector(selectPrevious:) keyEquivalent: @""];
        [acPrev setTarget: ac];
        NSMenuItem *acLifecycle = [acMenu addItemWithTitle: @"SetEditable" action: @selector(setEditable:) keyEquivalent: @""];
        [acLifecycle setTarget: ac];

        expect([ac validateUserInterfaceItem: acAdd] == YES,
               "AC add: is YES when editable");
        expect([ac validateUserInterfaceItem: acInsert] == YES,
               "AC insert: is YES when editable");
        expect([ac validateMenuItem: acInsert] == YES,
               "AC validateMenuItem insert: is YES when editable");
        expect([ac validateUserInterfaceItem: acRemove] == NO,
               "AC remove: is NO when empty");
        expect([ac validateUserInterfaceItem: acNext] == NO,
               "AC selectNext: is NO when empty");
        expect([ac validateUserInterfaceItem: acPrev] == NO,
               "AC selectPrevious: is NO when empty");
        expect([ac validateUserInterfaceItem: acLifecycle] == NO,
               "AC validateUserInterfaceItem setEditable: is NO");
        [acMenu update];
        expect([acAdd isEnabled] == YES && [acNext isEnabled] == NO && [acPrev isEnabled] == NO &&
               [acLifecycle isEnabled] == NO,
               "AC menu update enables add: and disables empty next/prev/setEditable:");

        [ac addObject: @"one"];
        [ac addObject: @"two"];
        [ac setSelectionIndex: 0];
        expect([ac validateUserInterfaceItem: acRemove] == YES,
               "AC remove: is YES with selection");
        expect([ac validateUserInterfaceItem: acNext] == YES,
               "AC selectNext: is YES at index 0 of 2");
        expect([ac validateUserInterfaceItem: acPrev] == NO,
               "AC selectPrevious: is NO at index 0");

        [ac setSelectionIndex: 1];
        expect([ac validateUserInterfaceItem: acNext] == NO,
               "AC selectNext: is NO at last index");
        expect([ac validateUserInterfaceItem: acPrev] == YES,
               "AC selectPrevious: is YES at index 1");

        [ac setAvoidsEmptySelection: NO];
        [ac setContent: [NSMutableArray arrayWithObjects: @"one", @"two", nil]];
        [ac setSelectionIndexes: nil];
        expect([ac canSelectNext] == NO,
               "AC canSelectNext is NO when selectionIndexes is nil");
        expect([ac canSelectPrevious] == NO,
               "AC canSelectPrevious is NO when selectionIndexes is nil");

        [ac setEditable: NO];
        expect([ac validateUserInterfaceItem: acAdd] == NO,
               "AC add: is NO when not editable");
        expect([ac validateUserInterfaceItem: acInsert] == NO,
               "AC insert: is NO when not editable");
        expect([ac validateUserInterfaceItem: acRemove] == NO,
               "AC remove: is NO when not editable");

        NSTreeController *tc = [[[NSTreeController alloc] init] autorelease];
        NSArray *treeContent = @[ @{ @"name": @"root" } ];
        [tc setContent: treeContent];
        [tc setEditable: YES];
        expect([tc validateUserInterfaceItem: addItem] == NO,
               "NSTreeController validateUserInterfaceItem add: is NO");
        expect([tc validateUserInterfaceItem: removeItem] == NO,
               "NSTreeController validateUserInterfaceItem remove: is NO");
        [tc remove: nil];
        expect([tc content] == treeContent,
               "NSTreeController remove: does not wipe tree content");
    }

    printf("%s\n", failures == 0 ? "ALL PASSED" : "FAILED");
    return failures == 0 ? 0 : 1;
}
