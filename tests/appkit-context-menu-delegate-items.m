// Copyright (C) 2026 Lubos Dolezel
//
// The items a delegate adds in -menuNeedsUpdate: are part of a context menu when it opens: the menu window is sized
// for them and a menu that was empty before opens. The delegate is asked once for each opening
// (https://developer.apple.com/documentation/appkit/nsmenudelegate/menuneedsupdate(_:)).
// The menu is ended by -cancelTracking from a timer. Needs a window server. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static NSWindow *window;
static int asked, opened, closed, delegateClosed;
static CGFloat shownHeight;
static BOOL addsInWillOpen, cancelsInWillOpen, addedWasDisabled;

@interface Filler : NSObject <NSMenuDelegate> {
@public
    int count;
}
@end
@implementation Filler
- (void) menuNeedsUpdate: (NSMenu *) menu {
    asked++;
    [menu removeAllItems];
    for (int i = 0; i < count; i++)
        [menu addItemWithTitle: [NSString stringWithFormat: @"Item %d", i] action: NULL keyEquivalent: @""];
}
- (void) menuWillOpen: (NSMenu *) menu {
    if (cancelsInWillOpen)
        [menu cancelTracking];
}
- (void) menuDidClose: (NSMenu *) menu {
    delegateClosed++;
}
@end

static void later(NSTimeInterval delay, void (^block)(void)) {
    NSTimer *timer = [NSTimer timerWithTimeInterval: delay repeats: NO block: ^(NSTimer *t) { block(); }];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSEventTrackingRunLoopMode];
}

@interface Host : NSView
@end
@implementation Host
- (void) willOpenMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    opened++;
    NSMenuItem *added = nil;
    if (addsInWillOpen) {
        added = [menu addItemWithTitle: @"Refused" action: @selector(refused:) keyEquivalent: @""];
        [added setTarget: self];
    }
    later(0.5, ^{
        if (added != nil)
            addedWasDisabled = ![added isEnabled];
        for (NSWindow *each in [NSApp windows])
            if (each != window && [each isVisible] && [each level] > NSNormalWindowLevel)
                shownHeight = NSHeight([each frame]);
        [menu cancelTracking];
    });
}
- (void) didCloseMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    closed++;
}
- (void) refused: (id) sender {
}
- (BOOL) validateMenuItem: (NSMenuItem *) item {
    return [item action] != @selector(refused:);
}
@end

static void popUp(NSMenu *menu, NSView *view) {
    asked = opened = closed = delegateClosed = 0;
    shownHeight = 0;
    [NSMenu popUpContextMenu: menu
                   withEvent: [NSEvent mouseEventWithType: NSRightMouseDown
                                                 location: NSMakePoint(50, 250)
                                            modifierFlags: 0
                                                timestamp: [[NSProcessInfo processInfo] systemUptime]
                                             windowNumber: [window windowNumber]
                                                  context: nil
                                              eventNumber: 0
                                               clickCount: 1
                                                 pressure: 1]
                     forView: view];
}

// The height of a menu with that many items of the same kind
static CGFloat heightFor(int count) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
    for (int i = 0; i < count; i++)
        [menu addItemWithTitle: [NSString stringWithFormat: @"Item %d", i] action: NULL keyEquivalent: @""];
    NSWindow *sample = [[NSClassFromString(@"NSMenuWindow") alloc] initWithMenu: menu];
    CGFloat height = NSHeight([sample frame]);
    [sample close];
    [menu release];
    return height;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        alarm(60);
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 400, 300)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered defer: NO];
        Host *view = [[Host alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
        [window setContentView: view];
        [window makeKeyAndOrderFront: nil];

        Filler *filler = [[Filler alloc] init];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Context"];
        [menu setDelegate: filler];

        filler->count = 4;
        popUp(menu, view);
        expect(asked == 1, "the delegate of an empty menu is asked once");
        expect(opened == 1 && closed == 1, "the menu it fills opens and closes");
        expect(shownHeight == heightFor(4), "and is as high as its four items");

        filler->count = 8;
        popUp(menu, view);
        expect(asked == 1, "the delegate is asked once for the next opening");
        expect(shownHeight == heightFor(8), "the menu is as high as its eight items, not the four it had");

        // Items of its own before the delegate adds more
        NSMenu *grown = [[NSMenu alloc] initWithTitle: @"Grown"];
        for (int i = 0; i < 4; i++)
            [grown addItemWithTitle: [NSString stringWithFormat: @"Item %d", i] action: NULL keyEquivalent: @""];
        [grown setDelegate: filler];
        popUp(grown, view);
        expect(asked == 1 && shownHeight == heightFor(8), "a menu of four items grown to eight is as high as eight");

        addsInWillOpen = YES;
        popUp(grown, view);
        expect(addedWasDisabled, "an item added in willOpenMenu: is validated");
        addsInWillOpen = NO;

        cancelsInWillOpen = YES;
        popUp(grown, view);
        expect(delegateClosed == 1 && closed == 1, "cancelled from menuWillOpen:, the delegate and the view are told it closed");
        cancelsInWillOpen = NO;
        [grown setDelegate: nil];
        [grown release];

        filler->count = 0;
        popUp(menu, view);
        expect(asked == 1 && opened == 0 && closed == 0, "a menu the delegate leaves empty does not open");

        [menu setDelegate: nil];
        [menu release];
        [filler release];
    }
    printf(failures ? "FAILED: %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
