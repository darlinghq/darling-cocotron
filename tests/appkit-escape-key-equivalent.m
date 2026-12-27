// Copyright (C) 2026 Darling contributors
//
// The documentation of -[NSResponder cancelOperation:]: for Escape the key window first looks for a view with that key
// equivalent, and only when there is none does the first responder get the action. Not run on macOS.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface Counter : NSView {
@public
    int cancels, clicks;
}
@end
@implementation Counter
- (BOOL) acceptsFirstResponder { return YES; }
- (void) keyDown: (NSEvent *) event { [self interpretKeyEvents: [NSArray arrayWithObject: event]]; }
- (void) cancelOperation: (id) sender { cancels++; }
- (void) clicked: (id) sender { clicks++; }
@end

static int failures;
static void expect(BOOL ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static void press(NSWindow *window, NSString *key) {
    [NSApp sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 1
                                   windowNumber: [window windowNumber] context: nil characters: key
                    charactersIgnoringModifiers: key isARepeat: NO keyCode: 53]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 200, 100);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        Counter *view = [[Counter alloc] initWithFrame: frame];
        [window setContentView: view];
        [window makeFirstResponder: view];

        press(window, @"\x1b");
        expect(view->cancels == 1, "without a view for the key the first responder cancels");

        NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(10, 10, 80, 30)];
        [button setKeyEquivalent: @"\x1b"];
        [button setTarget: view];
        [button setAction: @selector(clicked:)];
        [view addSubview: button];
        press(window, @"\x1b");
        expect(view->clicks == 1 && view->cancels == 1, "a button with the key gets it, not the first responder");

        [button setEnabled: NO];
        press(window, @"\x1b");
        expect(view->clicks == 1 && view->cancels == 2, "a disabled button does not get it");
    }
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}
