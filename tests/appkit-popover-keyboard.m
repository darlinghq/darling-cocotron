// Copyright (C) 2026 Lubos Dolezel
//
// The keyboard in an NSPopover: a text field is edited as soon as the popover is shown and gets what is typed, again when
// the popover is shown again, and the window of the popover never becomes the main window. The keys are posted events.
// Passes unchanged on macOS 26.7.3. Needs a display connection.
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

static void click(NSView *view) {
    NSEventType types[] = {NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp};
    NSPoint point = [view convertPoint: NSMakePoint(NSMidX([view bounds]), NSMidY([view bounds])) toView: nil];
    for (int i = 0; i < 2; i++)
        [NSApp postEvent: [NSEvent mouseEventWithType: types[i] location: point modifierFlags: 0 timestamp: 0
                                         windowNumber: [[view window] windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]
                 atStart: NO];
    pump(0.3);
}

@interface ClickView : NSView {
@public
    int downs, ups;
}
@end
@implementation ClickView
- (void) mouseDown: (NSEvent *) event { downs++; }
- (void) mouseUp: (NSEvent *) event { ups++; }
@end

// Gives a field the focus before the popover is shown or when its content appears.
@interface FocusController : NSViewController <NSPopoverDelegate> {
@public
    NSTextField *field;
    BOOL whenAppeared, closing;
    int asked, closed;
    NSPopover *again;
    NSWindow *ordersOut;
}
@end
@implementation FocusController
- (BOOL) popoverShouldClose: (NSPopover *) popover {
    asked++;
    return YES;
}
- (void) popoverDidClose: (NSNotification *) note { closed++; }
- (void) popoverWillClose: (NSNotification *) note {
    [ordersOut orderOut: nil];
}
- (void) keyMoved: (NSNotification *) note {
    if (closing)
        [again close];
}
- (void) popoverWillShow: (NSNotification *) note {
    if (!whenAppeared)
        [[field window] makeFirstResponder: field];
}
- (void) viewDidAppear {
    [super viewDidAppear];
    if (whenAppeared)
        [[field window] makeFirstResponder: field];
}
@end

static void type(NSWindow *window, NSString *character) {
    NSEventType types[] = {NSEventTypeKeyDown, NSEventTypeKeyUp};
    for (int i = 0; i < 2; i++)
        [NSApp postEvent: [NSEvent keyEventWithType: types[i] location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                       windowNumber: [window windowNumber] context: nil characters: character
                        charactersIgnoringModifiers: character isARepeat: NO keyCode: 0]
                 atStart: NO];
    pump(0.3);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 400, 300) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        pump(1);

        NSPopover *popover = [[NSPopover alloc] init];
        [popover setAnimates: NO];
        NSString *raised = nil;
        NSViewController *controller = [[NSViewController alloc] init];
        NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 80)];
        NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 30, 160, 24)];
        [content addSubview: field];
        [controller setView: content];
        [popover setContentViewController: controller];
        @try {
            [popover showRelativeToRect: NSZeroRect ofView: [[[NSView alloc] init] autorelease] preferredEdge: NSMinYEdge];
        } @catch (NSException *exception) {
            raised = [exception name];
        }
        report("a view outside a window raises", [raised isEqual: NSInvalidArgumentException]);

        for (int i = 0; i < 2; i++) {
            [field setStringValue: @""];
            [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
            report("the field is edited at once", [field currentEditor] != nil);
            pump(0.5);
            NSWindow *own = [content window];
            report("the popover can have the keyboard", [own canBecomeKeyWindow] && [own isKeyWindow]);
            report("the main window stays", ![own canBecomeMainWindow] && [NSApp mainWindow] == window);
            type(own, @"a");
            report("the field gets what is typed", [[field stringValue] isEqual: @"a"]);
            [popover close];
            pump(0.5);
            report("the window has the keyboard after it closed", [window isKeyWindow]);
        }

        // The focus can be chosen when the content appears, but not before.
        FocusController *chooser = [[FocusController alloc] init];
        [chooser setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 80)] autorelease]];
        NSTextField *fields[2];
        for (int i = 0; i < 2; i++) {
            fields[i] = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 45 - 40 * i, 160, 24)];
            [[chooser view] addSubview: fields[i]];
        }
        chooser->field = fields[1];
        [popover setContentViewController: chooser];
        [popover setDelegate: chooser];
        [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
        report("the first field is edited, whatever popoverWillShow: chose", [fields[0] currentEditor] != nil);
        [popover close];
        pump(0.3);
        chooser->whenAppeared = YES;
        [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
        report("the field that viewDidAppear chose is edited", [fields[1] currentEditor] != nil);
        [popover close];
        [popover setDelegate: nil];
        pump(0.3);

        // A plain view gets every click, and does not end the popover.
        ClickView *plain = [[ClickView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)];
        [controller setView: plain];
        [popover setContentViewController: controller];
        [popover setBehavior: NSPopoverBehaviorTransient];
        [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
        pump(0.3);
        click(plain);
        click(plain);
        report("a plain view gets every click", plain->downs == 2 && plain->ups == 2 && [popover isShown]);
        [popover close];
        pump(0.3);

        // A panel gets the keyboard back.
        NSPanel *panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(750, 300, 200, 150) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [panel makeKeyAndOrderFront: nil];
        pump(0.5);
        [controller setView: content];
        [popover showRelativeToRect: NSZeroRect ofView: [panel contentView] preferredEdge: NSMinYEdge];
        pump(0.5);
        [popover close];
        pump(0.5);
        report("the panel has the keyboard after it closed", [NSApp keyWindow] == panel);

        // Shown again while it is shown, it keeps its focus.
        [window makeKeyAndOrderFront: nil];
        [popover setBehavior: NSPopoverBehaviorApplicationDefined];
        chooser->whenAppeared = NO;
        [popover setContentViewController: chooser];
        [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
        [[fields[1] window] makeFirstResponder: fields[1]];
        [popover showRelativeToRect: NSMakeRect(0, 0, 20, 20) ofView: [window contentView] preferredEdge: NSMinYEdge];
        report("shown again, the same field is edited", [fields[1] currentEditor] != nil);
        [popover close];
        pump(0.3);

        // Fields that only have each other as next key view.
        FocusController *linked = [[FocusController alloc] init];
        [linked setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 80)] autorelease]];
        for (int i = 0; i < 2; i++) {
            fields[i] = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 45 - 40 * i, 160, 24)];
            [[linked view] addSubview: fields[i]];
        }
        [fields[0] setNextKeyView: fields[1]];
        [fields[1] setNextKeyView: fields[0]];
        [popover setContentViewController: linked];
        [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
        report("the first of two linked fields is edited", [fields[0] currentEditor] != nil);
        [popover close];
        pump(0.3);

        // The popover disappears with its window.
        NSPopoverBehavior behaviors[] = {NSPopoverBehaviorApplicationDefined, NSPopoverBehaviorSemitransient, NSPopoverBehaviorTransient};
        [popover setContentViewController: controller];
        [popover setDelegate: linked];
        for (int i = 0; i < 3; i++) {
            int transient = i == 2;
            linked->asked = linked->closed = 0;
            [window makeKeyAndOrderFront: nil];
            pump(0.3);
            [popover setBehavior: behaviors[i]];
            [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
            pump(0.3);
            [window orderOut: nil];
            pump(0.3);
            report(transient ? "a transient popover closes with its window" : "another popover disappears with its window",
                   ![[content window] isVisible] && [popover isShown] == !transient && linked->asked == transient && linked->closed == transient);
            [popover close];
        }

        // The delegate takes the window away while the popover closes.
        linked->closed = 0;
        linked->ordersOut = window;
        [window makeKeyAndOrderFront: nil];
        [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
        [popover close];
        linked->ordersOut = nil;
        report("one close is one message without the window", linked->closed == 1 && ![popover isShown]);

        // Closing it again when the keyboard moves on sends no second message.
        [window makeKeyAndOrderFront: nil];
        pump(0.3);
        linked->closed = 0;
        linked->again = popover;
        [[NSNotificationCenter defaultCenter] addObserver: linked selector: @selector(keyMoved:) name: NSWindowDidResignKeyNotification object: nil];
        [[NSNotificationCenter defaultCenter] addObserver: linked selector: @selector(keyMoved:) name: NSWindowDidBecomeKeyNotification object: nil];
        [popover showRelativeToRect: NSZeroRect ofView: [window contentView] preferredEdge: NSMinYEdge];
        pump(0.5);
        report("the popover has the keyboard before it closes", [[content window] isKeyWindow]);
        linked->closing = YES;
        [popover close];
        pump(0.3);
        [[NSNotificationCenter defaultCenter] removeObserver: linked];
        report("one close is one message", linked->closed == 1);
        printf("failures=%d\n", failures);
        return failures != 0;
    }
}
