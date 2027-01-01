// Copyright (C) 2026 Lubos Dolezel
//
// A pop-up cell without a control of its own shows its menu with -attachPopUpWithFrame:inView: and
// -performClickWithFrame:inView:, and takes it away with -dismissPopUp
// (https://developer.apple.com/documentation/appkit/nspopupbuttoncell/performclick(withframe:in:)).
// The keys are queued before the menu opens, and the pointer must not be over it. Needs a window server. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

@interface Target : NSObject {
@public
    int itemActions, cellActions;
    NSInteger tag, indexInAction;
    NSPopUpButtonCell *cell;
}
@end
@implementation Target
- (void) choose: (id) sender { itemActions++; tag = [sender tag]; indexInAction = [cell indexOfSelectedItem]; }
- (void) cellAction: (id) sender { cellActions++; }
@end

static NSWindow *window;
static NSView *host;
static Target *target;
static NSRect menuFrame;

static void key(NSString *characters, unsigned short code) {
    [NSApp postEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 2
                                   windowNumber: [window windowNumber] context: nil characters: characters
                    charactersIgnoringModifiers: characters isARepeat: NO keyCode: code] atStart: NO];
}
static void downKey(void) { unichar c = NSDownArrowFunctionKey; key([NSString stringWithCharacters: &c length: 1], 125); }
static void returnKey(void) { key(@"\r", 36); }
static void escapeKey(void) { key(@"\033", 53); }

// One, Two, a separator, Disabled, Five, with their places as tags
static NSPopUpButtonCell *makeCell(BOOL pullsDown, SEL action) {
    NSPopUpButtonCell *cell = [[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: pullsDown];
    NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
    [menu setAutoenablesItems: NO];
    for (NSString *title in @[ @"One", @"Two", @"-", @"Disabled", @"Five" ]) {
        if ([title isEqual: @"-"]) {
            [menu addItem: [NSMenuItem separatorItem]];
            continue;
        }
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: title action: action keyEquivalent: @""];
        [item setTarget: action ? target : nil];
        [item setEnabled: ![title isEqual: @"Disabled"]];
        [item setTag: [menu numberOfItems]];
        [menu addItem: item];
    }
    [cell setMenu: menu];
    [cell setTarget: target];
    [cell setAction: @selector(cellAction:)];
    target->cell = cell;
    target->itemActions = target->cellActions = 0;
    target->tag = target->indexInAction = -1;
    return cell;
}

static void show(NSPopUpButtonCell *cell) {
    [cell attachPopUpWithFrame: [host bounds] inView: host];
    [cell performClickWithFrame: [host bounds] inView: host];
}

static void later(NSTimeInterval delay, void (^block)(void)) {
    [[NSRunLoop currentRunLoop] addTimer: [NSTimer timerWithTimeInterval: delay repeats: NO block: ^(NSTimer *t) { block(); }]
                                 forMode: NSEventTrackingRunLoopMode];
}

static void rememberMenuFrame(void) {
    menuFrame = NSZeroRect;
    for (NSWindow *each in [NSApp windows])
        if (each != window && [each isVisible] && [each level] > NSNormalWindowLevel)
            menuFrame = [each frame];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        target = [[Target alloc] init];
        // out of the menus' way: one that opens under the pointer has the item there highlighted, and Down goes on from there
        CGWarpMouseCursorPosition(CGPointZero);
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 500, 300) styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered defer: NO];
        host = [[NSView alloc] initWithFrame: NSMakeRect(20, 150, 260, 40)];
        [[window contentView] addSubview: host];
        [window makeKeyAndOrderFront: nil];
        NSRect onScreen = [window convertRectToScreen: [host convertRect: [host bounds] toView: nil]];

        if (![NSPopUpButtonCell instancesRespondToSelector: @selector(performClickWithFrame:inView:)]) {
            printf("FAIL the cell cannot show its menu\n");
            return 1;
        }

        __block int announced = 0;
        [[NSNotificationCenter defaultCenter] addObserverForName: NSPopUpButtonCellWillPopUpNotification object: nil queue: nil
                                                      usingBlock: ^(NSNotification *n) { announced += [n object] == target->cell; }];

        NSPopUpButtonCell *cell = makeCell(NO, @selector(choose:));
        [cell selectItemWithTag: 1];
        downKey(); returnKey();
        show(cell);
        expect(announced == 1, "the coming menu is announced once");
        expect([cell indexOfSelectedItem] == 4, "Down goes from the selected item to the next that can be chosen");
        expect(target->itemActions == 1 && target->tag == 4 && target->cellActions == 0, "the item's action is sent, from the item");
        expect(target->indexInAction == 4, "the item is selected by then");

        cell = makeCell(NO, @selector(choose:));
        [cell selectItemWithTag: 1];
        escapeKey();
        show(cell);
        expect([cell indexOfSelectedItem] == 1 && target->itemActions == 0 && target->cellActions == 0, "Escape chooses nothing");

        cell = makeCell(NO, NULL);
        [cell selectItemWithTag: 1];
        downKey(); returnKey();
        show(cell);
        expect([cell indexOfSelectedItem] == 4 && target->cellActions == 1, "without an action of the item, the cell's is sent");

        cell = makeCell(NO, @selector(choose:));
        [cell selectItemAtIndex: -1];
        downKey(); returnKey();
        show(cell);
        expect([cell indexOfSelectedItem] == 0, "with nothing selected, Down goes to the first item");

        cell = makeCell(NO, @selector(choose:));
        [[[cell menu] itemAtIndex: 0] setHidden: YES];
        [cell selectItemWithTag: 1];
        downKey(); returnKey();
        show(cell);
        expect([cell indexOfSelectedItem] == 4, "a hidden item does not shift the choice");

        // Ended by the program, and where the menu is until then
        cell = makeCell(NO, @selector(choose:));
        [cell selectItemWithTag: 1];
        later(0.5, ^{ rememberMenuFrame(); [cell dismissPopUp]; });
        show(cell);
        expect(target->itemActions == 0 && [cell indexOfSelectedItem] == 1, "-dismissPopUp ends the menu without a choice");
        expect(NSWidth(menuFrame) >= NSWidth(onScreen), "the menu is at least as wide as the cell");
        expect(NSMaxY(menuFrame) > NSMidY(onScreen) && NSMinY(menuFrame) < NSMinY(onScreen) && NSMinX(menuFrame) == NSMinX(onScreen),
               "the menu lies over the cell");
        expect([[cell menu] minimumWidth] == 0, "the menu keeps its own width");
        later(0.5, ^{ [[cell menu] cancelTrackingWithoutAnimation]; });
        show(cell);
        expect(target->itemActions == 0, "-cancelTrackingWithoutAnimation ends the menu without a choice");

        cell = makeCell(YES, @selector(choose:));
        later(0.5, ^{ rememberMenuFrame(); [cell dismissPopUp]; });
        show(cell);
        expect(NSMaxY(menuFrame) == NSMinY(onScreen), "the menu of a pull-down starts below the cell");
        downKey(); returnKey();
        show(cell);
        expect(target->tag == 1 && ![[[cell menu] itemAtIndex: 0] isHidden], "the title of a pull-down is not one of its choices");
        [cell dismissPopUp];
    }
    printf(failures ? "FAILED: %d\n" : "ALL PASSED\n", failures);
    return failures;
}
