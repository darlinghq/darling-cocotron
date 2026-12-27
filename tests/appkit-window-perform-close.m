// Copyright (C) 2026 Lubos Dolezel
//
// -performClose: closes a window as its close button does. A window without one stays open
// (https://developer.apple.com/documentation/appkit/nswindow/performclose(_:)). Prints PASS.
// Build: clang -framework AppKit appkit-window-perform-close.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Delegate : NSObject <NSWindowDelegate> {
@public
    BOOL refuses;
    int asked, closed;
}
@end
@implementation Delegate
- (BOOL) windowShouldClose: (NSWindow *) window { asked++; return !refuses; }
- (void) windowWillClose: (NSNotification *) note { closed++; }
@end

static NSWindow *makeWindow(Class kind, NSWindowStyleMask style, Delegate *delegate) {
    NSWindow *window = [[kind alloc] initWithContentRect: NSMakeRect(80, 80, 300, 200) styleMask: style
                                                 backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setDelegate: delegate];
    [window orderFront: nil];
    return window;
}

static void discard(NSWindow *window) {
    [window setDelegate: nil];
    [window close];
    [window release];
}

static void test(Class kind) {
    NSWindowStyleMask closable = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
    Delegate *delegate = [[[Delegate alloc] init] autorelease];
    NSWindow *window = makeWindow(kind, closable, delegate);
    delegate->refuses = YES;
    [window performClose: nil];
    CHECK(delegate->asked == 1 && delegate->closed == 0 && [window isVisible]);
    delegate->refuses = NO;
    [window performClose: nil];
    CHECK(delegate->asked == 2 && delegate->closed == 1 && ![window isVisible]);
    discard(window);

    NSWindowStyleMask without[] = {NSWindowStyleMaskTitled, NSWindowStyleMaskBorderless, NSWindowStyleMaskTitled | NSWindowStyleMaskResizable};
    for (int i = 0; i < 3; i++) {
        delegate = [[[Delegate alloc] init] autorelease];
        window = makeWindow(kind, without[i], delegate);
        [window performClose: nil];
        CHECK(delegate->closed == 0 && [window isVisible]);
        discard(window);
    }

    // The style counts at the time of the call.
    delegate = [[[Delegate alloc] init] autorelease];
    window = makeWindow(kind, closable, delegate);
    [window setStyleMask: NSWindowStyleMaskTitled];
    [window performClose: nil];
    CHECK(delegate->closed == 0 && [window isVisible]);
    [window setStyleMask: closable];
    [window performClose: nil];
    CHECK(delegate->closed == 1 && ![window isVisible]);
    discard(window);
}

// A modal session goes on when its panel has no close button.
static void testModal(void) {
    NSWindow *panel = makeWindow([NSPanel class], NSWindowStyleMaskTitled, nil);
    NSModalSession session = [NSApp beginModalSessionForWindow: panel];
    [panel performClose: nil];
    CHECK([NSApp runModalSession: session] == NSModalResponseContinue);
    CHECK([panel isVisible]);
    [NSApp endModalSession: session];
    discard(panel);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test([NSWindow class]);
        test([NSPanel class]);
        testModal();
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
