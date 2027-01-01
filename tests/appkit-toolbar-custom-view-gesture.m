// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
#import <AppKit/AppKit.h>
#if __has_include(<AppKit/NSGestureRecognizerSubclass.h>)
#import <AppKit/NSGestureRecognizerSubclass.h>
#endif
#include <stdio.h>
#include <time.h>

static int failures;

static void expect(BOOL condition, const char *description)
{
    fprintf(stderr, "%s %s\n", condition ? "PASS" : "FAIL", description);
    if (!condition)
        failures++;
}

@interface ClickReceipt : NSGestureRecognizer {
@public
    NSInteger presses;
    NSInteger releases;
@private
    BOOL dragged;
}
@end

@implementation ClickReceipt
- (void) mouseDown: (NSEvent *) event {
    presses++;
    dragged = NO;
}
- (void) mouseDragged: (NSEvent *) event {
    dragged = YES;
}
- (void) mouseUp: (NSEvent *) event {
    releases++;
    NSPoint location = [[self view] convertPoint: [event locationInWindow] fromView: nil];
    if (!dragged && NSPointInRect(location, [[self view] bounds]))
        [self setState: NSGestureRecognizerStateEnded];
    else
        [self setState: NSGestureRecognizerStateFailed];
}
@end

@interface FixtureDelegate : NSObject <NSToolbarDelegate> {
@public
    NSInteger recognized;
    NSInteger standardActions;
    NSInteger buttonActions;
    NSToolbarItem *standard;
    NSView *custom;
    NSButton *button;
    ClickReceipt *receipt;
}
@end

@implementation FixtureDelegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"gesture", @"standard", @"button" ];
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSArray *) toolbarSelectableItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"standard" ];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier
    willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    [item setLabel: identifier];
    [item setAutovalidates: NO];
    if ([identifier isEqualToString: @"gesture"]) {
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 60, 28)] autorelease];
        ClickReceipt *gesture = [[[ClickReceipt alloc] initWithTarget: self action: @selector(gestureAction:)] autorelease];
        [view addGestureRecognizer: gesture];
        [item setView: view];
    } else if ([identifier isEqualToString: @"standard"]) {
        [item setImage: [[[NSImage alloc] initWithSize: NSMakeSize(24, 24)] autorelease]];
        [item setTarget: self];
        [item setAction: @selector(standardAction:)];
    } else {
        NSButton *view = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 60, 28)] autorelease];
        [view setTitle: @"Button"];
        [view setButtonType: NSButtonTypeMomentaryPushIn];
        [view setTarget: self];
        [view setAction: @selector(buttonAction:)];
        [item setView: view];
    }
    return item;
}
- (void) gestureAction: (NSGestureRecognizer *) sender {
    recognized++;
}
- (void) standardAction: (NSToolbarItem *) sender {
    expect(sender == standard, "standard action sender is its toolbar item");
    standardActions++;
}
- (void) buttonAction: (NSButton *) sender {
    expect(sender == button, "custom control action sender is its own button");
    buttonActions++;
}
@end

static NSEvent *mouse_event(NSWindow *window, NSEventType type, NSPoint point, NSInteger serial)
{
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    NSTimeInterval timestamp = time.tv_sec + time.tv_nsec / 1000000000.0;
    return [NSEvent mouseEventWithType: type location: point modifierFlags: 0
                            timestamp: timestamp
                         windowNumber: [window windowNumber] context: nil
                          eventNumber: serial clickCount: 1 pressure: type == NSEventTypeLeftMouseUp ? 0 : 1];
}

static void click(NSWindow *window, NSPoint point, NSPoint release, BOOL drag, NSInteger serial)
{
    fprintf(stderr, "click %ld at (%.1f, %.1f) drag=%d\n", (long) serial, point.x, point.y, drag);
    [window postEvent: mouse_event(window, NSEventTypeLeftMouseUp, release, serial) atStart: YES];
    if (drag)
        [window postEvent: mouse_event(window, NSEventTypeLeftMouseDragged, release, serial) atStart: YES];
    [window sendEvent: mouse_event(window, NSEventTypeLeftMouseDown, point, serial)];
    NSEventMask mask = NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp;
    while (true) {
        NSEvent *event = [NSApp nextEventMatchingMask: mask untilDate: [NSDate distantPast]
                                             inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event == nil)
            break;
        if ([event windowNumber] != [window windowNumber] || [event eventNumber] != serial) {
            expect(NO, "found unrelated pointer event in the fixture window queue");
            break;
        }
        [window sendEvent: event];
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        FixtureDelegate *delegate = [FixtureDelegate new];
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"org.darling.probe.custom-toolbar-gesture"];
        [toolbar setDisplayMode: NSToolbarDisplayModeIconOnly];
        [toolbar setDelegate: delegate];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 630, 200)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                         backing: NSBackingStoreBuffered defer: NO];
        [window setReleasedWhenClosed: NO];
        [window setToolbar: toolbar];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
        [window display];
        for (NSToolbarItem *item in [toolbar visibleItems]) {
            NSString *identifier = [item itemIdentifier];
            if ([identifier isEqualToString: @"gesture"]) {
                delegate->custom = [item view];
                delegate->receipt = [[delegate->custom gestureRecognizers] firstObject];
            } else if ([identifier isEqualToString: @"standard"]) {
                delegate->standard = item;
            } else if ([identifier isEqualToString: @"button"]) {
                delegate->button = (NSButton *)[item view];
            }
        }
        if (!delegate->receipt || !delegate->custom || !delegate->button || !delegate->standard || [delegate->custom window] != window ||
            [delegate->button window] != window || ![[toolbar visibleItems] containsObject: delegate->standard]) {
            expect(NO, "all three fixture toolbar items are visible in their window");
            return 1;
        }

        NSRect custom = [delegate->custom convertRect: [delegate->custom bounds] toView: nil];
        NSRect button = [delegate->button convertRect: [delegate->button bounds] toView: nil];
        NSPoint customPoint = NSMakePoint(NSMidX(custom), NSMidY(custom));
        NSPoint buttonPoint = NSMakePoint(NSMidX(button), NSMidY(button));
        // Exactly one visible item sits between the two known custom view frames.
        NSPoint standardPoint = NSMakePoint((NSMaxX(custom) + NSMinX(button)) / 2, NSMidY(custom));
        NSPoint outside = NSMakePoint(10, 10);
        expect(NSMaxX(custom) < NSMinX(button) && [delegate->standard view] == nil,
              "custom controls bracket the standard item in the toolbar");

        click(window, standardPoint, standardPoint, NO, 1);
        expect(delegate->standardActions == 1 && [[toolbar selectedItemIdentifier] isEqualToString: @"standard"],
              "ordinary item action and selection succeed");

        [toolbar setSelectedItemIdentifier: nil];
        click(window, standardPoint, outside, YES, 2);
        expect(delegate->standardActions == 1 && [toolbar selectedItemIdentifier] == nil,
              "dragging out cancels the standard item's action and selection");
        [delegate->standard setEnabled: NO];
        click(window, standardPoint, standardPoint, NO, 3);
        expect(delegate->standardActions == 1 && [toolbar selectedItemIdentifier] == nil,
              "disabled standard item neither acts nor becomes selected");

        click(window, customPoint, customPoint, NO, 4);
        expect(delegate->receipt->presses == 1 && delegate->receipt->releases == 1 && delegate->recognized == 1,
              "actionless custom view receives both phases and recognizes the click");
        expect([toolbar selectedItemIdentifier] == nil, "the nonselectable custom item does not affect toolbar selection");
        NSInteger presses = delegate->receipt->presses;
        NSInteger releases = delegate->receipt->releases;
        NSInteger actions = delegate->recognized;
        click(window, customPoint, outside, YES, 5);
        expect(delegate->receipt->presses == presses + 1 && delegate->receipt->releases == releases + 1 &&
               delegate->recognized == actions, "custom gesture sees the release outside and cancels");
        presses = delegate->receipt->presses;
        releases = delegate->receipt->releases;
        [delegate->receipt setEnabled: NO];
        click(window, customPoint, customPoint, NO, 6);
        expect(delegate->receipt->presses == presses && delegate->receipt->releases == releases &&
               delegate->recognized == actions, "disabled custom recognizer receives neither phase");

        click(window, buttonPoint, buttonPoint, NO, 7);
        expect(delegate->buttonActions == 1 && delegate->standardActions == 1,
              "native button in a custom item owns its action exactly once");
        [window close];
        [toolbar setDelegate: nil];
        [window release];
        [toolbar release];
        [delegate release];
        return failures == 0 ? 0 : 1;
    }
}
