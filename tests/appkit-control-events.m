// Copyright (C) 2026 Darling contributors
//
// -[NSControl addTarget:action:forControlEvents:]: a control sends the actions of all its target-action pairs for the
// tracking events of the left button: it begins, moves inside or outside, enters, exits, ends inside or outside, or is
// cancelled. https://developer.apple.com/documentation/appkit/nscontrol/events
//
// Usage: appkit-control-events [nowindow]
// The first part needs no window; it was checked on macOS 26.7.3. The second presses controls in a window with events
// that it posts to the application itself; it follows the documentation and has not been run on macOS.
//
// Build: clang -framework AppKit appkit-control-events.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
static NSMutableString *said;

static void expect(const char *what, NSString *expected) {
    BOOL ok = [said isEqualToString: expected];
    printf("%s: %s: \"%s\"", ok ? "ok" : "FAIL", what, [said UTF8String]);
    if (!ok)
        printf(", expected \"%s\"", [expected UTF8String]);
    printf("\n");
    failures += !ok;
    [said setString: @""];
}

static void say(NSString *word) {
    [said appendFormat: [said length] > 0 ? @" %@" : @"%@", word];
}

@interface Target : NSObject {
    NSString *_name;
}
- (id) initWithName: (NSString *) name;
@end

@implementation Target

- (id) initWithName: (NSString *) name {
    if ((self = [super init]))
        _name = [name copy];
    return self;
}

- (void) dealloc {
    [_name release];
    [super dealloc];
}

- (void) own: (id) sender { say(@"action"); }
- (void) hit: (id) sender { say(_name); }
- (void) other: (id) sender { say([_name stringByAppendingString: @"-other"]); }
- (void) none { say([_name stringByAppendingString: @"-none"]); }
- (void) began: (id) sender { say(@"began"); }
- (void) inside: (id) sender { say(@"inside"); }
- (void) outside: (id) sender { say(@"outside"); }
- (void) entered: (id) sender { say(@"entered"); }
- (void) exited: (id) sender { say(@"exited"); }
- (void) endedInside: (id) sender { say(@"ended-inside"); }
- (void) endedOutside: (id) sender { say(@"ended-outside"); }
- (void) cancelled: (id) sender { say(@"cancelled"); }
- (void) disable: (id) sender { [sender setEnabled: NO]; }
- (void) removeAll: (id) sender {
    [sender removeTarget: nil action: NULL forControlEvents: NSControlEventAllEvents];
}
- (void) sender: (id) sender event: (NSEvent *) event {
    BOOL ok = [sender isKindOfClass: [NSControl class]] && event == [NSApp currentEvent];
    say([NSString stringWithFormat: @"%@-event-%d-%d", _name, ok, (int) [event type]]);
}

@end

static Target *x, *y;

static NSButton *button(void) {
    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(20, 20, 100, 30)] autorelease];

    [button setTarget: x];
    [button setAction: @selector(own:)];
    return button;
}

static NSString *raised(NSControl *control, id target, SEL action, NSControlEvents events) {
    @try {
        [control addTarget: target action: action forControlEvents: events];
    } @catch (NSException *exception) {
        return [exception name];
    }
    return nil;
}

static void testPairs(void) {
    const NSControlEvents press = NSControlEventTrackingBegan | NSControlEventTrackingEndedInside;
    NSButton *b = button();

    [b addTarget: x action: @selector(began:) forControlEvents: NSControlEventTrackingBegan];
    [b addTarget: x action: @selector(endedInside:) forControlEvents: NSControlEventTrackingEndedInside];
    [b addTarget: x action: @selector(hit:) forControlEvents: NSControlEventAllEvents & ~press];
    [b performClick: nil];
    expect("performClick: is a tracking around the action", @"began action ended-inside");
    if ([b target] != x || [b action] != @selector(own:))
        say(@"changed");
    expect("the control's own target and action stay", @"");

    b = button();
    [b setAction: NULL];
    [b addTarget: x action: @selector(hit:) forControlEvents: press];
    [b performClick: nil];
    expect("a button without an action", @"x x");

    b = button();
    [b setEnabled: NO];
    [b addTarget: x action: @selector(hit:) forControlEvents: press];
    [b performClick: nil];
    expect("a disabled button", @"");

    b = button();
    [b addTarget: x action: @selector(disable:) forControlEvents: NSControlEventTrackingBegan];
    [b addTarget: y action: @selector(hit:) forControlEvents: press];
    [b performClick: nil];
    expect("a button that is disabled when the tracking begins", @"y action y");

    b = button();
    [b addTarget: x action: @selector(hit:) forControlEvents: NSControlEventTrackingBegan];
    [b addTarget: x action: @selector(other:) forControlEvents: NSControlEventTrackingBegan];
    [b addTarget: x action: @selector(none) forControlEvents: NSControlEventTrackingBegan];
    [b addTarget: y action: @selector(hit:) forControlEvents: NSControlEventTrackingBegan];
    [b performClick: nil];
    expect("several pairs, in the order they were added", @"x x-other x-none y action");

    b = button();
    [b addTarget: x action: @selector(hit:) forControlEvents: NSControlEventTrackingBegan];
    [b addTarget: y action: @selector(hit:) forControlEvents: press];
    [b addTarget: x action: @selector(hit:) forControlEvents: NSControlEventTrackingEndedInside];
    [b performClick: nil];
    expect("a pair added again has the events of both and is last", @"y x action y x");

    b = button();
    say(raised(b, x, NULL, press) ?: @"nothing");
    expect("a NULL action", NSInternalInconsistencyException);
    say(raised(b, x, @selector(hit:), 0) ?: @"nothing");
    expect("no events", NSInternalInconsistencyException);

    [NSApp setDelegate: (id) y];
    b = button();
    [b addTarget: nil action: @selector(hit:) forControlEvents: NSControlEventTrackingBegan];
    [b performClick: nil];
    expect("a nil target is the responder chain", @"y action");

    b = button();
    @autoreleasepool {
        Target *gone = [[Target alloc] initWithName: @"gone"];
        [b addTarget: gone action: @selector(hit:) forControlEvents: NSControlEventTrackingBegan];
        [b performClick: nil];
        [gone release];
    }
    expect("a target", @"gone action");
    [b performClick: nil];
    expect("the control does not keep it alive", @"y action");
    [NSApp setDelegate: nil];

    for (int i = 0; i < 6; i++) {
        static NSString *const left[] = {@"x-other y action x-other y", @"y action y", @"x-other action x-other",
                                         @"action", @"x-other y action x x-other y", @"x x-other y action x x-other y"};
        static const char *const names[] = {"remove a target and an action", "remove a target", "remove an action",
                                            "remove all", "remove one event of a pair", "remove events it does not have"};
        b = button();
        [b addTarget: x action: @selector(hit:) forControlEvents: press];
        [b addTarget: x action: @selector(other:) forControlEvents: press];
        [b addTarget: y action: @selector(hit:) forControlEvents: press];
        [b removeTarget: i == 2 || i == 3 ? nil : x
                      action: i == 1 || i == 3 ? NULL : @selector(hit:)
            forControlEvents: i == 4 ? NSControlEventTrackingBegan
                              : i == 5 ? NSControlEventTrackingExited : NSControlEventAllEvents];
        [b performClick: nil];
        expect(names[i], left[i]);
    }

    b = button();
    [b addTarget: x action: @selector(removeAll:) forControlEvents: NSControlEventTrackingBegan];
    [b addTarget: y action: @selector(hit:) forControlEvents: press];
    [b performClick: nil];
    expect("pairs removed by an earlier one", @"action");

    NSSlider *slider = [[[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 100, 30)] autorelease];
    [slider setTarget: x];
    [slider setAction: @selector(own:)];
    [slider addTarget: x action: @selector(hit:) forControlEvents: NSControlEventAllEvents];
    [slider sendAction: [slider action] to: [slider target]];
    expect("-sendAction:to: is not a tracking", @"action");
}

static void watch(NSControl *control) {
    [control setTarget: x];
    [control setAction: @selector(own:)];
    [control addTarget: x action: @selector(began:) forControlEvents: NSControlEventTrackingBegan];
    [control addTarget: x action: @selector(entered:) forControlEvents: NSControlEventTrackingEntered];
    [control addTarget: x action: @selector(exited:) forControlEvents: NSControlEventTrackingExited];
    [control addTarget: x action: @selector(inside:) forControlEvents: NSControlEventTrackingInside];
    [control addTarget: x action: @selector(outside:) forControlEvents: NSControlEventTrackingOutside];
    [control addTarget: x action: @selector(endedInside:) forControlEvents: NSControlEventTrackingEndedInside];
    [control addTarget: x action: @selector(endedOutside:) forControlEvents: NSControlEventTrackingEndedOutside];
    [control addTarget: x action: @selector(cancelled:) forControlEvents: NSControlEventTrackingCancelled];
}

static NSEvent *mouse(NSEventType type, NSWindow *window, NSPoint point) {
    return [NSEvent mouseEventWithType: type
                              location: point
                         modifierFlags: 0
                             timestamp: [[NSProcessInfo processInfo] systemUptime]
                          windowNumber: [window windowNumber]
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: type != NSEventTypeLeftMouseUp];
}

// Presses in the middle of the view. Each character of path is one more event: "i" and "o" a drag to a point inside and
// outside the view, "I" and "O" the release there, "W" the release in the other window.
static void press(NSView *view, const char *path, NSWindow *otherWindow) {
    NSWindow *window = [view window];
    NSRect bounds = [view bounds];
    NSPoint in = [view convertPoint: NSMakePoint(NSMidX(bounds), NSMidY(bounds)) toView: nil];
    NSPoint out = [view convertPoint: NSMakePoint(NSMaxX(bounds) + 30, NSMidY(bounds)) toView: nil];

    [NSApp postEvent: mouse(NSEventTypeLeftMouseDown, window, in) atStart: NO];
    for (const char *p = path; *p != 0; p++) {
        BOOL drag = *p == 'i' || *p == 'o';
        [NSApp postEvent: mouse(drag ? NSEventTypeLeftMouseDragged : NSEventTypeLeftMouseUp,
                                *p == 'W' ? otherWindow : window, *p == 'i' || *p == 'I' ? in : out)
                 atStart: NO];
    }
    @autoreleasepool {
        NSEvent *event;
        while ((event = [NSApp nextEventMatchingMask: NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp |
                                                      NSEventMaskLeftMouseDragged
                                           untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                              inMode: NSDefaultRunLoopMode
                                             dequeue: YES]))
            [NSApp sendEvent: event];
    }
}

// Takes the events of a press as they come, without a loop of its own.
@interface PlainControl : NSControl
@end
@implementation PlainControl
- (void) mouseDown: (NSEvent *) event { say(@"down"); }
- (void) mouseDragged: (NSEvent *) event { say(@"dragged"); }
- (void) mouseUp: (NSEvent *) event { say(@"up"); }
@end

static NSWindow *makeWindow(CGFloat left) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(left, 100, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window makeKeyAndOrderFront: nil];
    return window;
}

static void testTracking(void) {
    NSWindow *other = makeWindow(500), *window = makeWindow(100);
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];

    NSButton *b = button();
    [[window contentView] addSubview: b];
    watch(b);
    press(b, "I", nil);
    expect("click", @"began action ended-inside");
    press(b, "iI", nil);
    expect("drag inside", @"began inside action ended-inside");
    press(b, "ooO", nil);
    expect("drag out and release", @"began exited outside outside ended-outside");
    press(b, "oiI", nil);
    expect("drag out and back", @"began exited outside entered inside action ended-inside");
    press(b, "W", other);
    // whether the button takes a release in another window for its own is not the point here
    [said replaceOccurrencesOfString: @" action" withString: @"" options: 0 range: NSMakeRange(0, [said length])];
    expect("release in another window", @"began cancelled");
    press(b, "I", nil);
    expect("click after that", @"began action ended-inside");

    [b setAction: NULL];
    press(b, "I", nil);
    expect("click on a button without an action", @"began ended-inside");
    [b setAction: @selector(own:)];

    [b addTarget: y
                  action: @selector(hit:)
        forControlEvents: NSControlEventTrackingExited | NSControlEventTrackingOutside];
    press(b, "oO", nil);
    expect("one event with two reasons is one message", @"began exited outside y ended-outside");

    [b removeTarget: nil action: NULL forControlEvents: NSControlEventAllEvents];
    [b addTarget: y action: @selector(sender:event:) forControlEvents: NSControlEventAllEvents];
    [b setAction: NULL];
    press(b, "iI", nil);
    expect("an action with an event", ([NSString stringWithFormat: @"y-event-1-%d y-event-1-%d y-event-1-%d",
            (int) NSEventTypeLeftMouseDown, (int) NSEventTypeLeftMouseDragged, (int) NSEventTypeLeftMouseUp]));
    [b setEnabled: NO];
    press(b, "I", nil);
    expect("a disabled control", @"");

    PlainControl *plain = [[[PlainControl alloc] initWithFrame: NSMakeRect(20, 80, 100, 30)] autorelease];
    [[window contentView] addSubview: plain];
    watch(plain);
    press(plain, "oI", nil);
    expect("a control with its own -mouseDown:", @"began down exited outside dragged up ended-inside");
    NSView *child = [[[NSView alloc] initWithFrame: [plain bounds]] autorelease];
    [plain addSubview: child];
    press(child, "I", nil);
    expect("press on a view in the control", @"began down up ended-inside");

    static NSString *const classes[] = {@"NSSlider", @"NSStepper", @"NSSwitch", @"NSSegmentedControl"};
    for (int i = 0; i < 4; i++) {
        NSControl *control =
                [[[NSClassFromString(classes[i]) alloc] initWithFrame: NSMakeRect(20, 130, 100, 30)] autorelease];
        [[window contentView] addSubview: control];
        watch(control);
        [control setAction: NULL];
        press(control, "ioO", nil);
        expect([classes[i] UTF8String], @"began inside exited outside ended-outside");
        [control removeFromSuperview];
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        said = [[NSMutableString alloc] init];
        x = [[Target alloc] initWithName: @"x"];
        y = [[Target alloc] initWithName: @"y"];

        testPairs();
        if (argc < 2 || strcmp(argv[1], "nowindow") != 0)
            testTracking();
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
