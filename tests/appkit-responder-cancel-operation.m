// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Escape (key binding cancelOperation:) in a window whose subclass handles -cancelOperation: and calls super.
// NSResponder declares -cancelOperation: in its public header, so a subclass may call it on super.
// QUIRK (black-box observation on macOS 26.7.3 and 10.14.4): NSWindow implements the action, and its implementation
// hands it to neither the delegate nor the next responder. Checked:
// - Escape interpreted by a window subclass that calls super does not raise, with no next responder;
// - with a next responder that implements the action, directly or through a responder in between that does not, the
//   window ends the action: the next responder is not reached;
// - a window delegate that implements the action still gets Escape interpreted by a view in the window, but not the
//   call of the window's own implementation (the subclass's super call);
// - tryToPerform: of the action on a window answers YES.
// Run in a Darling guest. Prints PASS, or FAIL lines on stderr and exit status 1. No ARC.
// Build: clang -framework AppKit appkit-responder-cancel-operation.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int tailCount;
static int windowCount;

@interface CancelTail : NSResponder
@end
@implementation CancelTail
- (void) cancelOperation: (id) sender {
    tailCount++;
}
@end

// Does not implement -cancelOperation: itself.
@interface PlainResponder : NSResponder
@end
@implementation PlainResponder
@end

@interface CancelWindow : NSWindow
@end
@implementation CancelWindow
- (void) cancelOperation: (id) sender {
    windowCount++;
    [super cancelOperation: sender];
}
@end

static NSEvent *escapeEvent(void) {
    NSString *escape = [NSString stringWithCharacters: (unichar[]){0x1B} length: 1];
    return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                        windowNumber: 0 context: nil characters: escape charactersIgnoringModifiers: escape
                           isARepeat: NO keyCode: 53];
}

static BOOL raisesOnEscape(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *e) {
        fprintf(stderr, "raised %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        return YES;
    }
    return NO;
}

static int delegateCount;

@interface CancelDelegate : NSObject <NSWindowDelegate>
@end
@implementation CancelDelegate
- (void) cancelOperation: (id) sender {
    delegateCount++;
}
@end

static void checks(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // a window with no next responder: Escape ends at the window
        CancelWindow *window = [[[CancelWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                                styleMask: NSWindowStyleMaskTitled
                                                                  backing: NSBackingStoreBuffered
                                                                    defer: YES] autorelease];
        [window setNextResponder: nil];
        windowCount = 0;
        CHECK(!raisesOnEscape(^{ [window interpretKeyEvents: @[escapeEvent()]]; }));
        CHECK(windowCount == 1);

        // the next responder implements the action: the window ends it, the next responder is not reached
        CancelTail *tail = [[CancelTail new] autorelease];
        [window setNextResponder: tail];
        windowCount = tailCount = 0;
        CHECK(!raisesOnEscape(^{ [window interpretKeyEvents: @[escapeEvent()]]; }));
        CHECK(windowCount == 1);
        CHECK(tailCount == 0);

        // the same through an intermediate responder that does not implement it
        PlainResponder *plain = [[PlainResponder new] autorelease];
        [plain setNextResponder: tail];
        [window setNextResponder: plain];
        windowCount = tailCount = 0;
        CHECK(!raisesOnEscape(^{ [window interpretKeyEvents: @[escapeEvent()]]; }));
        CHECK(windowCount == 1);
        CHECK(tailCount == 0);

        // a window delegate that implements the action gets Escape interpreted by a view in the window, but not the
        // call of the window's own implementation; the next responder is reached by neither
        [window setNextResponder: tail];
        CancelDelegate *delegate = [[CancelDelegate new] autorelease];
        [window setDelegate: delegate];
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [[window contentView] addSubview: view];
        windowCount = delegateCount = tailCount = 0;
        CHECK(!raisesOnEscape(^{ [view interpretKeyEvents: @[escapeEvent()]]; }));
        CHECK(delegateCount == 1);
        CHECK(!raisesOnEscape(^{ [window cancelOperation: nil]; }));
        CHECK(delegateCount == 1);
        CHECK(windowCount == 1);
        CHECK(tailCount == 0);
        [window setDelegate: nil];
        [window setNextResponder: nil];

        // a plain window answers the action itself
        NSWindow *plainWindow = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                             styleMask: NSWindowStyleMaskTitled
                                                               backing: NSBackingStoreBuffered
                                                                 defer: YES] autorelease];
        [plainWindow setNextResponder: tail];
        tailCount = 0;
        __block BOOL performed = NO;
        CHECK(!raisesOnEscape(^{ performed = [plainWindow tryToPerform: @selector(cancelOperation:) with: nil]; }));
        CHECK(performed);
        CHECK(tailCount == 0);
    }
}

int main(void) {
    checks();
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
