// Copyright (C) 2026 Lubos Dolezel
//
// Return in a text field being edited ends the editing (the field's action and end-editing notification
// run) and then activates the default button. A multi-line text
// view being edited keeps Return: it inserts a newline and the default button does not fire.
// Documented: Cocoa Event Handling Guide, "The Path of Key Events"; NSWindow defaultButtonCell.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static NSMutableArray *order;
static NSButton *lastButton;

@interface Counter : NSObject { @public int clicks, fieldActions, endEditings; }
- (void) fire: (id) sender;
- (void) fieldAction: (id) sender;
- (void) closingAction: (id) sender;
- (void) ended: (NSNotification *) note;
@end
@implementation Counter
- (void) fire: (id) sender { clicks++; [order addObject: @"button"]; }
- (void) fieldAction: (id) sender { fieldActions++; [order addObject: @"action"]; }
- (void) closingAction: (id) sender { fieldActions++; [[sender window] close]; }
- (BOOL) control: (NSControl *) control textShouldEndEditing: (NSText *) text { return NO; }
- (void) ended: (NSNotification *) note { endEditings++; [order addObject: @"ended"]; }
@end

static NSEvent *returnEvent(NSWindow *window) {
    return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                        windowNumber: [window windowNumber] context: nil characters: @"\r"
         charactersIgnoringModifiers: @"\r" isARepeat: NO keyCode: 36];
}

static NSWindow *makeWindow(Counter *counter, NSView *content) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                    styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered
                                                        defer: YES];
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(10, 10, 80, 24)];
    [button setTitle: @"OK"];
    [button setKeyEquivalent: @"\r"];
    [button setTarget: counter];
    [button setAction: @selector(fire:)];
    [[window contentView] addSubview: button];
    [[window contentView] addSubview: content];
    [window setDefaultButtonCell: [button cell]];
    [window orderFront: nil];
    lastButton = button;
    return window;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        order = [[NSMutableArray alloc] init];
        Counter *counter = [[Counter alloc] init];
        NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *window = makeWindow(counter, field);
        [field setTarget: counter];
        [field setAction: @selector(fieldAction:)];
        [[NSNotificationCenter defaultCenter] addObserver: counter selector: @selector(ended:)
                                                     name: NSControlTextDidEndEditingNotification object: field];
        BOOL ok = [window makeFirstResponder: field];
        CHECK(ok, "text field did not become first responder");
        id editor = [window firstResponder];
        CHECK([editor isKindOfClass: [NSText class]] && [editor isFieldEditor], "the field is not being edited: %s",
              [[editor description] UTF8String]);
        [window sendEvent: returnEvent(window)];
        CHECK(counter->clicks == 1, "Return in an edited text field did not press the default button: %d", counter->clicks);

        CHECK(counter->fieldActions == 1, "field action ran %d times", counter->fieldActions);
        CHECK(counter->endEditings == 1, "editing ended %d times", counter->endEditings);
        NSArray *wantA = [NSArray arrayWithObjects: @"ended", @"action", @"button", nil];
        NSArray *wantB = [NSArray arrayWithObjects: @"action", @"ended", @"button", nil];
        BOOL orderOk = [order isEqualToArray: wantA] || [order isEqualToArray: wantB];
        CHECK(orderOk,
              "button did not fire last, after editing ended: %s", [[order description] UTF8String]);

        Counter *counter2 = [[Counter alloc] init];
        NSTextView *textView = [[NSTextView alloc] initWithFrame: NSMakeRect(10, 100, 200, 60)];
        [textView setEditable: YES];
        NSWindow *window2 = makeWindow(counter2, textView);
        CHECK([window2 makeFirstResponder: textView], "text view did not become first responder");
        [window2 sendEvent: returnEvent(window2)];
        CHECK(counter2->clicks == 0, "Return in a multi-line text view pressed the default button: %d", counter2->clicks);
        CHECK([[textView string] isEqualToString: @"\n"], "Return in a multi-line text view did not insert a newline: '%s'",
              [[textView string] UTF8String]);

        // A disabled default button is not clicked.
        Counter *c3 = [[Counter alloc] init];
        NSTextField *f3 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *w3 = makeWindow(c3, f3);
        [lastButton setEnabled: NO];
        [f3 setTarget: c3];
        [f3 setAction: @selector(fieldAction:)];
        [w3 makeFirstResponder: f3];
        [w3 sendEvent: returnEvent(w3)];
        CHECK(c3->fieldActions == 1 && c3->clicks == 0, "disabled default button: action %d clicks %d", c3->fieldActions, c3->clicks);

        // A delegate that refuses to end editing: no action, no click.
        Counter *c4 = [[Counter alloc] init];
        NSTextField *f4 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *w4 = makeWindow(c4, f4);
        [f4 setTarget: c4];
        [f4 setAction: @selector(fieldAction:)];
        [f4 setDelegate: (id) c4];
        [w4 makeFirstResponder: f4];
        [w4 sendEvent: returnEvent(w4)];
        CHECK(c4->fieldActions == 0 && c4->clicks == 0, "refused end editing: action %d clicks %d", c4->fieldActions, c4->clicks);

        // A field action that closes the window: the default button is not clicked as well.
        Counter *c5 = [[Counter alloc] init];
        NSTextField *f5 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *w5 = makeWindow(c5, f5);
        CHECK([w5 isVisible], "window is not visible after orderFront");
        [f5 setTarget: c5];
        [f5 setAction: @selector(closingAction:)];
        [w5 makeFirstResponder: f5];
        [w5 sendEvent: returnEvent(w5)];
        CHECK(c5->fieldActions == 1 && c5->clicks == 0, "closing action: action %d clicks %d", c5->fieldActions, c5->clicks);

        // -disableKeyEquivalentForDefaultButtonCell: Return does not click the default button.
        Counter *c6 = [[Counter alloc] init];
        NSTextField *f6 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *w6 = makeWindow(c6, f6);
        [f6 setTarget: c6];
        [f6 setAction: @selector(fieldAction:)];
        [w6 disableKeyEquivalentForDefaultButtonCell];
        [w6 makeFirstResponder: f6];
        [w6 sendEvent: returnEvent(w6)];
        CHECK(c6->fieldActions == 1 && c6->clicks == 0, "disabled key equivalent: action %d clicks %d", c6->fieldActions, c6->clicks);
        [w6 enableKeyEquivalentForDefaultButtonCell];
        [w6 insertNewline: nil];
        CHECK(c6->clicks == 1, "re-enabled key equivalent did not click: %d", c6->clicks);
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
