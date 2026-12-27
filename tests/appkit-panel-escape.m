// Copyright (C) 2026 Darling Team
//
// What the Escape key does in a panel and in a window without a cancel button: it closes a panel that has a close button.
// clang -framework AppKit tests/appkit-panel-escape.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int asked, closed, clicks;
static BOOL allow;

@interface Delegate : NSObject <NSWindowDelegate>
@end
@implementation Delegate
- (BOOL) windowShouldClose: (NSWindow *) window {
    asked++;
    return allow;
}
- (void) windowWillClose: (NSNotification *) note {
    closed++;
}
- (void) click: (id) sender {
    clicks++;
}
@end

int main(void) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        Delegate *delegate = [[Delegate alloc] init];
        enum { Plain, FieldFocused, Refused, CancelButton, CancelButtonOff, CloseButtonOff };
        struct { Class kind; BOOL closable; int how, asked, closed, clicks; } cases[] = {
            {[NSPanel class], YES, Plain, 1, 1, 0},
            {[NSPanel class], YES, FieldFocused, 1, 1, 0},
            {[NSPanel class], YES, Refused, 1, 0, 0},
            {[NSPanel class], YES, CancelButton, 0, 0, 1},
            {[NSPanel class], YES, CancelButtonOff, 1, 1, 0},
            {[NSPanel class], YES, CloseButtonOff, 0, 0, 0},
            {[NSPanel class], NO, Plain, 0, 0, 0},
            {[NSWindow class], YES, Plain, 0, 0, 0},
            {[NSWindow class], YES, FieldFocused, 0, 0, 0},
            {[NSWindow class], YES, CancelButton, 0, 0, 1},
        };
        for (int i = 0; i < 10; i++) {
            NSWindow *window = [[cases[i].kind alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                                styleMask: NSTitledWindowMask | (cases[i].closable ? NSClosableWindowMask : 0)
                                                                  backing: NSBackingStoreBuffered defer: NO];
            [window setReleasedWhenClosed: NO];
            [window setDelegate: delegate];
            NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 60, 200, 24)];
            [[window contentView] addSubview: field];
            if (cases[i].how == CancelButton || cases[i].how == CancelButtonOff) {
                NSButton *button = [NSButton buttonWithTitle: @"cancel" target: delegate action: @selector(click:)];
                [button setKeyEquivalent: @"\e"];
                [button setEnabled: cases[i].how == CancelButton];
                [[window contentView] addSubview: button];
            }
            if (cases[i].how == CloseButtonOff)
                [[window standardWindowButton: NSWindowCloseButton] setEnabled: NO];
            [window makeKeyAndOrderFront: nil];
            [window makeFirstResponder: cases[i].how == FieldFocused ? field : nil];
            allow = cases[i].how != Refused;
            asked = closed = clicks = 0;
            [NSApp sendEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                           windowNumber: [window windowNumber] context: nil characters: @"\e"
                            charactersIgnoringModifiers: @"\e" isARepeat: NO keyCode: 53]];
            if (asked != cases[i].asked || closed != cases[i].closed || clicks != cases[i].clicks || [window isVisible] == cases[i].closed) {
                printf("FAIL case %d: asked %d closed %d clicks %d visible %d\n", i, asked, closed, clicks, [window isVisible]);
                failures++;
            }
            [window orderOut: nil];
        }

        // A modal session goes on after its panel is closed.
        for (int refuse = 0; refuse < 2; refuse++) {
            NSPanel *panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                        styleMask: NSTitledWindowMask | NSClosableWindowMask
                                                          backing: NSBackingStoreBuffered defer: NO];
            [panel setDelegate: delegate];
            allow = !refuse;
            asked = closed = 0;
            NSModalSession session = [NSApp beginModalSessionForWindow: panel];
            NSInteger code = [NSApp runModalSession: session];
            [NSApp postEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                           windowNumber: [panel windowNumber] context: nil characters: @"\e"
                            charactersIgnoringModifiers: @"\e" isARepeat: NO keyCode: 53]
                     atStart: NO];
            for (int turn = 0; turn < 20 && code == NSRunContinuesResponse; turn++) {
                code = [NSApp runModalSession: session];
                [NSThread sleepForTimeInterval: .01];
            }
            [NSApp endModalSession: session];
            if (code != NSRunContinuesResponse || asked != 1 || closed != !refuse || [panel isVisible] != refuse) {
                printf("FAIL modal %d: code %ld asked %d closed %d visible %d\n", refuse, (long) code, asked, closed, [panel isVisible]);
                failures++;
            }
            [panel orderOut: nil];
        }
    }
    printf(failures ? "FAIL %d\n" : "PASS\n", failures);
    return failures != 0;
}
