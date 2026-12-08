// Copyright (C) 2026 Lubos Dolezel
//
// -[NSApplication orderedWindows] includes all non-panel, non-private application
// windows (including never-ordered-in and ordered-out windows, placed after shown
// and miniaturized windows), and excludes NSPanel and NSAppKitPrivateWindow.
// Needs a display connection (window server).
//
// Documented: https://developer.apple.com/documentation/appkit/nsapplication/orderedwindows
// Tier-2 black-box evidence: macOS 26.1.0 probe (P42: A0..F2).
// Front-to-back restacking of already-mapped windows (B2, B3, F2) is checked on X11 only;
// the Wayland backend does not re-stack already-mapped windows in orderFront:.
//
// Build: clang -framework AppKit appkit-ordered-windows-includes-unshown.m
#import <AppKit/AppKit.h>
#include <stdio.h>

#define PrivateWindowBit 0x8000000

static int failures;
#define CHECK(...) \
    do { \
        if (!(__VA_ARGS__)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); \
            failures++; \
        } \
    } while (0)

static void spin(NSTimeInterval seconds) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([deadline timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

static NSWindow *makeWindow(BOOL defer) {
    NSWindow *w = [[NSWindow alloc]
            initWithContentRect: NSMakeRect(40, 40, 200, 150)
                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                 NSWindowStyleMaskMiniaturizable
                        backing: NSBackingStoreBuffered
                          defer: defer];
    [w setReleasedWhenClosed: NO];
    return [w autorelease];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSApplication *app = [NSApplication sharedApplication];
    [app setActivationPolicy: NSApplicationActivationPolicyAccessory];
    [app finishLaunching];

    // A0: launched, no window.
    CHECK([[app orderedWindows] count] == 0);

    // A1: window A created, never ordered in (vis=0) -> included in orderedWindows.
    NSWindow *a = makeWindow(YES);
    CHECK([[app orderedWindows] isEqualToArray: @[a]]);

    // A2: A after orderFront:.
    [a orderFront: nil];
    spin(0.3);
    CHECK([[app orderedWindows] isEqualToArray: @[a]]);

    // B1: unshown window B (with defer: NO and materialized platform window) sits after shown A.
    NSWindow *b = makeWindow(NO);
    (void)[b windowNumber];
    CHECK([[app orderedWindows] isEqualToArray: @[a, b]]);

    Class displayCls = NSClassFromString(@"NSDisplay");
    id display = displayCls != Nil ? [displayCls performSelector: @selector(currentDisplay)] : nil;
    BOOL isWayland = [NSStringFromClass([display class]) isEqualToString: @"WaylandDisplay"];

    // B2: B after orderFront: -> B moves in front of A (X11 restacking).
    [b orderFront: nil];
    spin(0.3);
    if (!isWayland)
        CHECK([[app orderedWindows] isEqualToArray: @[b, a]]);

    // B3: A after orderFront: again -> A moves in front of B (X11 restacking).
    [a orderFront: nil];
    spin(0.3);
    if (!isWayland)
        CHECK([[app orderedWindows] isEqualToArray: @[a, b]]);

    // C1: A after orderOut: -> A moves behind ordered-in B, still in orderedWindows.
    [a orderOut: nil];
    spin(0.3);
    CHECK([[app orderedWindows] isEqualToArray: @[b, a]]);

    // D1/D2: miniaturize B -> B stays in orderedWindows ahead of unshown A; deminiaturize restores vis=1.
    [b miniaturize: nil];
    spin(0.3);
    CHECK([[app orderedWindows] isEqualToArray: @[b, a]]);
    [b deminiaturize: nil];
    spin(0.3);
    CHECK([[app orderedWindows] isEqualToArray: @[b, a]]);

    // E1/E2: NSPanel excluded whether unshown or ordered front.
    NSPanel *panel = [[[NSPanel alloc]
            initWithContentRect: NSMakeRect(80, 80, 160, 120)
                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskUtilityWindow
                        backing: NSBackingStoreBuffered
                          defer: YES] autorelease];
    [panel setReleasedWhenClosed: NO];
    CHECK([[app orderedWindows] isEqualToArray: @[b, a]]);
    [panel orderFront: nil];
    spin(0.3);
    CHECK([[app orderedWindows] isEqualToArray: @[b, a]]);

    // NSAppKitPrivateWindow (0x8000000) excluded whether unshown or ordered front.
    NSWindow *priv = [[[NSWindow alloc]
            initWithContentRect: NSMakeRect(0, 0, 100, 100)
                      styleMask: PrivateWindowBit
                        backing: NSBackingStoreBuffered
                          defer: YES] autorelease];
    [priv setReleasedWhenClosed: NO];
    CHECK([[app orderedWindows] isEqualToArray: @[b, a]]);
    [priv orderFront: nil];
    spin(0.3);
    CHECK([[app orderedWindows] isEqualToArray: @[b, a]]);

    // F1/F2: window W owned by NSWindowController, never shown -> included; showWindow: -> moves to front.
    NSWindow *w = makeWindow(YES);
    NSWindowController *wc = [[[NSWindowController alloc] initWithWindow: w] autorelease];
    CHECK([[app orderedWindows] isEqualToArray: @[b, a, w]]);
    [wc showWindow: nil];
    spin(0.3);
    if (!isWayland)
        CHECK([[app orderedWindows] isEqualToArray: @[w, b, a]]);

    [w close];
    [priv close];
    [panel close];
    [b close];
    [a close];
    [pool drain];
    if (failures == 0)
        printf("PASS appkit-ordered-windows-includes-unshown\n");
    return failures != 0;
}
