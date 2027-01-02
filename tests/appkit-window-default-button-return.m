// CFLAGS: -framework AppKit -framework Foundation
// Copyright (C) 2026 Lubos Dolezel
//
// Return in a text field being edited ends the editing and then reaches the default button, unless the field's
// action took it: a field with no action, or whose untargeted action nobody answers, presses the button; so
// does a field whose action is also sent whenever editing ends. A search field does the same. A multi-line
// text view keeps Return. Measured with real key presses on macOS 26.7.3. For Darling only: it sends its Return
// with -sendEvent:, which on macOS does not reach the button while a field is edited, so it fails there.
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
- (void) closingEnded: (NSNotification *) note;
@end
@implementation Counter
- (void) fire: (id) sender { clicks++; [order addObject: @"button"]; }
- (void) fieldAction: (id) sender { fieldActions++; [order addObject: @"action"]; }
- (void) closingAction: (id) sender { fieldActions++; [[sender window] close]; }
- (BOOL) control: (NSControl *) control textShouldEndEditing: (NSText *) text { return NO; }
- (void) ended: (NSNotification *) note { endEditings++; [order addObject: @"ended"]; }
- (void) closingEnded: (NSNotification *) note { [[(NSView *) [note object] window] close]; }
@end

static NSEvent *keyEvent(NSWindow *window, NSString *characters, unsigned short code) {
    return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                        windowNumber: [window windowNumber] context: nil characters: characters
         charactersIgnoringModifiers: characters isARepeat: NO keyCode: code];
}

static NSEvent *returnEvent(NSWindow *window) {
    return keyEvent(window, @"\r", 36);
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
        // The kind of field, whether it has an action and a target, and whether the action is sent on end editing.
        struct { Class field; SEL action; BOOL targeted, sendsOnEnd; NSString *want; const char *name; } cases[] = {
            { [NSTextField class], NULL, NO, NO, @"ended,button", "no action" },
            { [NSTextField class], NULL, YES, YES, @"ended,button", "a target and no action" },
            { [NSTextField class], @selector(fieldAction:), YES, NO, @"ended,action", "an action" },
            { [NSTextField class], @selector(fieldAction:), YES, YES, @"ended,action,button",
              "an action sent on end editing" },
            { [NSTextField class], @selector(nobodyAnswers:), NO, NO, @"ended,button", "an unanswered action" },
            { [NSSearchField class], NULL, NO, NO, @"ended,button", "search field with no action" },
            { [NSSearchField class], @selector(fieldAction:), YES, NO, @"ended,action", "search field with an action" },
            { [NSSecureTextField class], NULL, NO, NO, @"ended,button", "secure field with no action" },
            { [NSComboBox class], NULL, NO, NO, @"ended,button", "combo box with no action" },
            { [NSComboBox class], @selector(fieldAction:), YES, NO, @"ended,action", "combo box with an action" },
        };
        NSWindow *window = nil;
        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            Counter *counter = [[Counter alloc] init];
            NSTextField *field = [[cases[i].field alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
            window = makeWindow(counter, field);
            [field setTarget: cases[i].targeted ? counter : nil];
            [field setAction: cases[i].action];
            [[field cell] setSendsActionOnEndEditing: cases[i].sendsOnEnd];
            [[NSNotificationCenter defaultCenter] addObserver: counter selector: @selector(ended:)
                                                         name: NSControlTextDidEndEditingNotification
                                                       object: field];
            BOOL ok = [window makeFirstResponder: field];
            CHECK(ok, "%s: the field did not become first responder", cases[i].name);
            id editor = [window firstResponder];
            CHECK([editor isKindOfClass: [NSText class]] && [editor isFieldEditor], "%s: not being edited",
                  cases[i].name);
            [order removeAllObjects];
            [window sendEvent: returnEvent(window)];
            NSString *got = [order componentsJoinedByString: @","];
            CHECK([got isEqualToString: cases[i].want], "%s: got %s", cases[i].name, [got UTF8String]);
            [[NSNotificationCenter defaultCenter] removeObserver: counter];
        }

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
        [w3 makeFirstResponder: f3];
        [w3 sendEvent: returnEvent(w3)];
        CHECK(c3->clicks == 0, "disabled default button: clicks %d", c3->clicks);

        // A delegate that refuses to end editing: no action, no click, still editing. It is asked only once
        // something was typed.
        Counter *c4 = [[Counter alloc] init];
        NSTextField *f4 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *w4 = makeWindow(c4, f4);
        [f4 setTarget: c4];
        [f4 setAction: @selector(fieldAction:)];
        [f4 setDelegate: (id) c4];
        [w4 makeFirstResponder: f4];
        [w4 sendEvent: keyEvent(w4, @"a", 0)];
        [w4 sendEvent: returnEvent(w4)];
        CHECK(c4->fieldActions == 0 && c4->clicks == 0, "refused end editing: action %d clicks %d", c4->fieldActions, c4->clicks);
        CHECK([f4 currentEditor] != nil, "refused end editing: the field is no longer edited");

        // A field action that closes the window: the default button is not clicked as well.
        Counter *c5 = [[Counter alloc] init];
        NSTextField *f5 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *w5 = makeWindow(c5, f5);
        CHECK([w5 isVisible], "window is not visible after orderFront");
        [f5 setTarget: c5];
        [f5 setAction: @selector(closingAction:)];
        // Sent on end editing too, so that only the closed window keeps the button from being clicked.
        [[f5 cell] setSendsActionOnEndEditing: YES];
        [w5 makeFirstResponder: f5];
        [w5 sendEvent: returnEvent(w5)];
        CHECK(c5->fieldActions == 1 && c5->clicks == 0, "closing action: action %d clicks %d", c5->fieldActions, c5->clicks);

        // A delegate that closes the window when editing ends: the button of the closed window is not clicked.
        Counter *c7 = [[Counter alloc] init];
        NSTextField *f7 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *w7 = makeWindow(c7, f7);
        [[NSNotificationCenter defaultCenter] addObserver: c7 selector: @selector(closingEnded:)
                                                     name: NSControlTextDidEndEditingNotification object: f7];
        [w7 makeFirstResponder: f7];
        [w7 sendEvent: returnEvent(w7)];
        CHECK(![w7 isVisible] && c7->clicks == 0, "closing on end editing: clicks %d", c7->clicks);
        [[NSNotificationCenter defaultCenter] removeObserver: c7];

        // -disableKeyEquivalentForDefaultButtonCell: Return does not click the default button.
        Counter *c6 = [[Counter alloc] init];
        NSTextField *f6 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 200, 22)];
        NSWindow *w6 = makeWindow(c6, f6);
        [w6 disableKeyEquivalentForDefaultButtonCell];
        [w6 makeFirstResponder: f6];
        [w6 sendEvent: returnEvent(w6)];
        CHECK(c6->clicks == 0, "disabled key equivalent: clicks %d", c6->clicks);
        [w6 enableKeyEquivalentForDefaultButtonCell];
        [w6 insertNewline: nil];
        CHECK(c6->clicks == 1, "re-enabled key equivalent did not click: %d", c6->clicks);
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
