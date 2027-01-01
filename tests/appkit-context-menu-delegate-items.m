// Copyright (C) 2026 Lubos Dolezel
//
// A context menu tells its delegate and its view of a tracking session in this order: the begin notification,
// -menuNeedsUpdate:, -menuWillOpen:, -willOpenMenu:withEvent:, -menuDidClose:, -didCloseMenu:withEvent:, the end
// notification; also a menu that stays empty. Cancelled in -menuNeedsUpdate: or -menuWillOpen:, what follows is left
// out, up to -didCloseMenu:withEvent:. Observed on macOS 26.7.3, which also sends -willOpenMenu:withEvent: after the
// end of a cancelled menu; that is not asked for here. The items a delegate adds in -menuNeedsUpdate: are part of the
// menu when it opens, and the delegate is asked once for each opening
// (https://developer.apple.com/documentation/appkit/nsmenudelegate/menuneedsupdate(_:)).
// An open menu is ended by -cancelTracking from a timer. Needs a window server. Build without ARC.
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
static NSMutableArray *events;
static int asked;
static CGFloat shownHeight;
static BOOL addsInWillOpen, cancelsInUpdate, cancelsInWillOpen, addedWasDisabled;

@interface Filler : NSObject <NSMenuDelegate> {
@public
    int count;
}
@end
@implementation Filler
- (void) menuNeedsUpdate: (NSMenu *) menu {
    asked++;
    [events addObject: @"needsUpdate"];
    [menu removeAllItems];
    for (int i = 0; i < count; i++)
        [menu addItemWithTitle: [NSString stringWithFormat: @"Item %d", i] action: NULL keyEquivalent: @""];
    if (cancelsInUpdate)
        [menu cancelTracking];
}
- (void) menuWillOpen: (NSMenu *) menu {
    [events addObject: @"menuWillOpen"];
    if (cancelsInWillOpen)
        [menu cancelTracking];
}
- (void) menuDidClose: (NSMenu *) menu {
    [events addObject: @"menuDidClose"];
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
    [events addObject: @"viewWillOpen"];
    NSMenuItem *added = nil;
    if (addsInWillOpen) {
        added = [menu addItemWithTitle: @"Refused" action: @selector(refused:) keyEquivalent: @""];
        [added setTarget: self];
    }
    // An empty menu is not shown: a timer left over would end a later one.
    if ([menu numberOfItems] == 0)
        return;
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
    [events addObject: @"viewDidClose"];
}
- (void) refused: (id) sender {
}
- (BOOL) validateMenuItem: (NSMenuItem *) item {
    return [item action] != @selector(refused:);
}
@end

static void popUp(NSMenu *menu, NSView *view) {
    asked = 0;
    [events removeAllObjects];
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

static void expectOrder(NSString *want, const char *what) {
    NSString *got = [events componentsJoinedByString: @" "];
    expect([got isEqualToString: want], what);
    if (![got isEqualToString: want])
        printf("  got  %s\n  want %s\n", [got UTF8String], [want UTF8String]);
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

        events = [[NSMutableArray alloc] init];
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        id begin = [center addObserverForName: NSMenuDidBeginTrackingNotification object: nil queue: nil
                                   usingBlock: ^(NSNotification *n) { [events addObject: @"begin"]; }];
        id end = [center addObserverForName: NSMenuDidEndTrackingNotification object: nil queue: nil
                                 usingBlock: ^(NSNotification *n) { [events addObject: @"end"]; }];

        NSString *full = @"begin needsUpdate menuWillOpen viewWillOpen menuDidClose viewDidClose end";
        Filler *filler = [[Filler alloc] init];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Context"];
        [menu setDelegate: filler];

        filler->count = 4;
        popUp(menu, view);
        expectOrder(full, "an empty menu the delegate fills: the calls, in order");
        expect(asked == 1, "its delegate is asked once");
        expect(shownHeight == heightFor(4), "and it is as high as its four items");

        // Items of its own before the delegate adds more
        NSMenu *grown = [[NSMenu alloc] initWithTitle: @"Grown"];
        for (int i = 0; i < 4; i++)
            [grown addItemWithTitle: [NSString stringWithFormat: @"Item %d", i] action: NULL keyEquivalent: @""];
        [grown setDelegate: filler];
        filler->count = 8;
        popUp(grown, view);
        expect(asked == 1 && shownHeight == heightFor(8), "a menu of four items grown to eight is as high as eight");

        addsInWillOpen = YES;
        popUp(grown, view);
        expectOrder(full, "an item added in willOpenMenu:: the calls, in order");
        expect(addedWasDisabled, "the added item is validated, and refused");
        addsInWillOpen = NO;

        cancelsInUpdate = YES;
        popUp(grown, view);
        expectOrder(@"begin needsUpdate viewDidClose end", "cancelled in menuNeedsUpdate:");
        cancelsInUpdate = NO;

        cancelsInWillOpen = YES;
        popUp(grown, view);
        expectOrder(@"begin needsUpdate menuWillOpen viewDidClose end", "cancelled in menuWillOpen:");
        cancelsInWillOpen = NO;
        [grown setDelegate: nil];
        [grown release];

        filler->count = 0;
        popUp(menu, view);
        expectOrder(full, "a menu that stays empty: the calls, in order");

        [center removeObserver: begin];
        [center removeObserver: end];
        [events release];
        [menu setDelegate: nil];
        [menu release];
        [filler release];
    }
    printf(failures ? "FAILED: %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
