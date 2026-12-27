// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Darling contributors
//
// A disabled button does not act: -performClick:, the space bar and the key equivalent send no action and change no
// state, whether the button, its cell or the toolbar item it belongs to was disabled. A disabled pop-up button does not
// open its menu, and a matrix does not click a disabled cell. No window is shown.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n. Passes on macOS 26.7.3 (arm64).
// Needs a window system (DISPLAY, or WAYLAND_DISPLAY with DARLING_APPKIT_BACKEND=wayland).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures, actions, menus;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

@interface Target : NSObject
@end
@implementation Target
- (void) hit: (id) sender {
    actions++;
}
@end

// Notes that the menu would open, and does not open it
@interface ClosedPopUpCell : NSPopUpButtonCell
@end
@implementation ClosedPopUpCell
- (void) attachPopUpWithFrame: (NSRect) frame inView: (NSView *) view {
    menus++;
}
- (BOOL) trackMouse: (NSEvent *) event inRect: (NSRect) rect ofView: (NSView *) view untilMouseUp: (BOOL) flag {
    menus++;
    return NO;
}
@end

static NSEvent *keyDown(NSWindow *window, NSString *characters, NSEventModifierFlags flags, unsigned short code) {
    return [NSEvent keyEventWithType: NSEventTypeKeyDown
                            location: NSZeroPoint
                       modifierFlags: flags
                           timestamp: 0
                        windowNumber: [window windowNumber]
                             context: nil
                          characters: characters
         charactersIgnoringModifiers: characters
                           isARepeat: NO
                             keyCode: code];
}

static void reset(NSButton *button) {
    actions = 0;
    [button setState: 0];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    Target *target = [Target new];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 300, 320, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES];
    NSRect frame = NSMakeRect(20, 20, 120, 30);

    NSButton *button = [[NSButton alloc] initWithFrame: frame];
    [button setButtonType: NSButtonTypeSwitch];
    [button setTarget: target];
    [button setAction: @selector(hit:)];
    [button setKeyEquivalent: @"k"];
    [button setKeyEquivalentModifierMask: NSEventModifierFlagCommand];
    [[window contentView] addSubview: button];

    [button setEnabled: NO];
    [button performClick: nil];
    expect(actions == 0 && [button state] == 0, "a disabled button: -performClick: sends no action and keeps the state");
    reset(button);
    [[button cell] performClick: nil];
    expect(actions == 0 && [button state] == 0, "a disabled button: -performClick: of its cell does the same");
    reset(button);
    [button keyDown: keyDown(window, @" ", 0, 49)];
    expect(actions == 0 && [button state] == 0, "a disabled button: the space bar sends no action");
    reset(button);
    BOOL taken = [window performKeyEquivalent: keyDown(window, @"k", NSEventModifierFlagCommand, 40)];
    expect(!taken && actions == 0, "a disabled button: the key equivalent is not taken and sends no action");

    [button setEnabled: YES];
    reset(button);
    [button performClick: nil];
    expect(actions == 1 && [button state] == 1, "an enabled button: -performClick: sends the action and changes the state");
    [[button cell] setEnabled: NO];
    reset(button);
    [button performClick: nil];
    expect(actions == 0 && [button state] == 0, "a button whose cell is disabled: -performClick: sends no action");

    NSButton *itemButton = [[NSButton alloc] initWithFrame: frame];
    [itemButton setTarget: target];
    [itemButton setAction: @selector(hit:)];
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier: @"item"];
    [item setView: itemButton];
    [item setEnabled: NO];
    actions = 0;
    [itemButton performClick: nil];
    expect(actions == 0, "the button of a disabled toolbar item: -performClick: sends no action");
    [item setEnabled: YES];
    actions = 0;
    [itemButton performClick: nil];
    expect(actions == 1, "the button of an enabled toolbar item: -performClick: sends the action");

    NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame: frame pullsDown: NO];
    [popUp setCell: [[[ClosedPopUpCell alloc] initTextCell: @"" pullsDown: NO] autorelease]];
    [popUp addItemWithTitle: @"item"];
    [popUp setTarget: target];
    [popUp setAction: @selector(hit:)];
    [[window contentView] addSubview: popUp];
    [popUp setEnabled: NO];
    actions = 0;
    [popUp performClick: nil];
    expect(menus == 0 && actions == 0, "a disabled pop-up button: -performClick: does not open the menu");

    NSMatrixMode modes[] = {NSRadioModeMatrix, NSHighlightModeMatrix, NSListModeMatrix};
    for (int i = 0; i < 3; i++) {
        NSMatrix *matrix = [[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)
                                                      mode: modes[i]
                                                 cellClass: [NSButtonCell class]
                                              numberOfRows: 1
                                           numberOfColumns: 2];
        [matrix setTarget: target];
        [matrix setAction: @selector(hit:)];
        [matrix selectCellAtRow: 0 column: 1];
        [matrix setKeyCell: [matrix cellAtRow: 0 column: 1]];
        [[window contentView] addSubview: matrix];
        [[matrix cellAtRow: 0 column: 1] setEnabled: NO];
        actions = 0;
        [matrix performClick: nil];
        [matrix setEnabled: NO];
        [matrix performClick: nil];
        expect(actions == 0, "a matrix with a disabled key cell, then disabled itself: -performClick: sends no action");
        [matrix removeFromSuperview];
        [matrix release];
    }

    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    [pool release];
    return failures != 0;
}
