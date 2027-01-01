// Copyright (C) 2026 Lubos Dolezel
//
// NSPopover's behavior (https://developer.apple.com/documentation/appkit/nspopover/behavior-swift.enum): a
// transient popover closes when the user clicks outside it, a semitransient one when the click is in the window
// of the view it was shown next to, and an application-defined one stays open. A click in the popover itself, or
// in a popover shown from it, closes nothing, and the delegate can keep a popover open (popoverShouldClose:).
// The clicks are posted events that go through -[NSApplication sendEvent:]. Needs a display connection.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void report(const char *name, BOOL ok) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

// Dispatches the queued events, as the application's run loop does.
static void pump(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    do {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    } while ([end timeIntervalSinceNow] > 0);
}

static void click(NSWindow *window, NSPoint point) {
    NSEventType types[] = {NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp};
    for (int i = 0; i < 2; i++)
        [NSApp postEvent: [NSEvent mouseEventWithType: types[i] location: point modifierFlags: 0 timestamp: 0
                                         windowNumber: [window windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]
                 atStart: NO];
    pump(0.3);
}

@interface Delegate : NSObject <NSPopoverDelegate> {
@public
    BOOL keepOpen;
    int asked;
}
@end
@implementation Delegate
- (BOOL) popoverShouldClose: (NSPopover *) popover {
    asked++;
    return !keepOpen;
}
@end

static NSPopover *show(NSPopoverBehavior behavior, NSView *anchor, Delegate *delegate) {
    NSPopover *popover = [[NSPopover alloc] init];
    NSViewController *controller = [[NSViewController alloc] init];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 80, 60)] autorelease]];
    [popover setContentViewController: controller];
    [controller release];
    [popover setBehavior: behavior];
    [popover setDelegate: delegate];
    [popover showRelativeToRect: [anchor bounds] ofView: anchor preferredEdge: NSMaxYEdge];
    pump(0.3);
    return popover;
}

static NSWindow *windowOf(NSPopover *popover) {
    return [[[popover contentViewController] view] window];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        NSWindow *main = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 400, 300) styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered defer: NO];
        NSWindow *other = [[NSWindow alloc] initWithContentRect: NSMakeRect(700, 200, 200, 200) styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: NO];
        NSView *anchor = [[NSView alloc] initWithFrame: NSMakeRect(20, 20, 40, 20)];
        [[main contentView] addSubview: anchor];
        [other orderFront: nil];
        [main makeKeyAndOrderFront: nil];
        pump(0.5);

        Delegate *delegate = [[Delegate alloc] init];
        NSPopover *popover = show(NSPopoverBehaviorTransient, anchor, delegate);
        report("a transient popover is shown", [popover isShown]);
        click(windowOf(popover), NSMakePoint(40, 30));
        report("a click inside it keeps it open", [popover isShown] && delegate->asked == 0);

        NSView *inner = [[windowOf(popover) contentView] retain];
        Delegate *nestedDelegate = [[Delegate alloc] init];
        NSPopover *nested = show(NSPopoverBehaviorTransient, inner, nestedDelegate);
        click(windowOf(nested), NSMakePoint(40, 30));
        report("a click in a popover shown from it keeps both open", [popover isShown] && [nested isShown]);
        click(windowOf(popover), NSMakePoint(10, 10));
        report("a click in the outer popover closes the inner one only", [popover isShown] && ![nested isShown]);
        [nested release];
        [nestedDelegate release];
        [inner release];

        delegate->keepOpen = YES;
        click(main, NSMakePoint(350, 250));
        report("the delegate is asked and can keep it open", [popover isShown] && delegate->asked == 1);
        delegate->keepOpen = NO;
        click(main, NSMakePoint(350, 250));
        report("a click outside it closes it", ![popover isShown] && delegate->asked == 2);
        [popover release];

        popover = show(NSPopoverBehaviorTransient, anchor, delegate);
        click(other, NSMakePoint(50, 50));
        report("a click in another window closes a transient popover", ![popover isShown]);
        [popover release];

        popover = show(NSPopoverBehaviorSemitransient, anchor, delegate);
        click(other, NSMakePoint(50, 50));
        report("a click in another window keeps a semitransient popover open", [popover isShown]);
        click(main, NSMakePoint(350, 250));
        report("a click in the window it was shown from closes it", ![popover isShown]);
        [popover release];

        popover = show(NSPopoverBehaviorApplicationDefined, anchor, delegate);
        click(main, NSMakePoint(350, 250));
        click(other, NSMakePoint(50, 50));
        report("an application-defined popover stays open", [popover isShown]);
        [popover close];
        report("until it is closed", ![popover isShown]);
        [popover release];
        [delegate release];
    }
    printf("%s\n", failures == 0 ? "PASS: appkit-popover-transient-close" : "FAIL: appkit-popover-transient-close");
    return failures == 0 ? 0 : 1;
}
