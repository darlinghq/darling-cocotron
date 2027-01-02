// Copyright (C) 2027 Lubos Dolezel
//
// A first responder that leaves its window is not asked to resign: the window
// becomes first responder. A move within the window keeps it, a hidden one is
// asked, and an edited text field ends its editing.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures, resigned, ended;

#define CHECK(c)                                                                 \
    do {                                                                         \
        if (!(c)) {                                                              \
            printf("FAIL line %d: %s\n", __LINE__, #c);                          \
            failures++;                                                          \
        }                                                                        \
    } while (0)

@interface Responder : NSView
@end
@implementation Responder
- (BOOL) acceptsFirstResponder { return YES; }
- (BOOL) resignFirstResponder { resigned++; return YES; }
@end

@interface ResponderControl : NSButton
@end
@implementation ResponderControl
- (BOOL) acceptsFirstResponder { return YES; }
- (BOOL) resignFirstResponder { resigned++; return [super resignFirstResponder]; }
@end

@interface Delegate : NSObject
@end
@implementation Delegate
- (void) controlTextDidEndEditing: (NSNotification *) note { ended++; }
@end

static Responder *responder(NSView *parent) {
    Responder *view = [[Responder alloc] initWithFrame: NSMakeRect(5, 5, 50, 50)];
    [parent addSubview: view];
    return view;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        [w orderFront: nil];

        Responder *a = responder([w contentView]);
        [w makeFirstResponder: a];
        [a removeFromSuperview];
        CHECK(resigned == 0);
        CHECK([w firstResponder] == w);

        Responder *parent = responder([w contentView]);
        Responder *child = responder(parent);
        [w makeFirstResponder: child];
        [parent removeFromSuperview];
        CHECK(resigned == 0);
        CHECK([w firstResponder] == w);

        NSButton *button = [[ResponderControl alloc] initWithFrame: NSMakeRect(5, 5, 50, 20)];
        [[w contentView] addSubview: button];
        [w makeFirstResponder: button];
        CHECK([w firstResponder] == button);
        [button removeFromSuperview];
        CHECK(resigned == 0);
        CHECK([w firstResponder] == w);

        Responder *moved = responder([w contentView]);
        Responder *box = responder([w contentView]);
        [w makeFirstResponder: moved];
        [box addSubview: moved];
        CHECK(resigned == 0);
        CHECK([w firstResponder] == moved);

        [moved setHidden: YES];
        CHECK(resigned == 1);
        CHECK([w firstResponder] == w);

        Delegate *delegate = [[Delegate alloc] init];
        NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 100, 22)];
        [field setDelegate: (id) delegate];
        [[w contentView] addSubview: field];
        [w makeFirstResponder: field];
        [(NSText *) [field currentEditor] insertText: @"new"];
        [field removeFromSuperview];
        CHECK(ended == 1);
        CHECK([w firstResponder] == w);
        CHECK([field currentEditor] == nil);
        CHECK([[field stringValue] isEqualToString: @"new"]);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
