/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSView _observerForChangesInGeometryInWindow:], a private method that SwiftUI's hosting view calls the first time it
 * works out its transform: the block runs when the geometry of the view in its window changes (the frame or bounds of
 * the view or of an ancestor, the view or an ancestor joining or leaving a superview, its window resizing) and stops when the returned token is released. Without
 * the method the call is an unrecognized selector inside SwiftUI's layout and the hosting view never lays out.
 * The calls counted below are what the same program prints on macOS 26.7.3.
 *
 * Needs a display. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSView (GeometryObserverTestDeclaration)
- (id) _observerForChangesInGeometryInWindow: (void (^)(NSView *)) block;
@end

static unsigned failures;
static void expectResult(BOOL pass, const char *name) {
    printf("%s %s\n", pass ? "PASS" : "FAIL", name); fflush(stdout);
    if (!pass) ++failures;
}

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(50, 50, 200, 200)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    NSView *parent = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 50, 50)];
    NSView *other = [[NSView alloc] initWithFrame:NSMakeRect(100, 100, 20, 20)];
    [parent addSubview:view]; [parent addSubview:other];
    [window setContentView:parent];
    [window orderFront:nil];

    __block int calls = 0;
    __block NSView *seen = nil;
    id token = nil;
    @try {
        @autoreleasepool {
            token = [[view _observerForChangesInGeometryInWindow:^(NSView *v) { calls++; seen = v; }] retain];
        }
    } @catch (NSException *exception) {
        printf("FAIL the method exists: %s\n", [[exception reason] UTF8String]); return 1;
    }
    expectResult(token != nil, "the method returns a token");
    // QUIRK test (see _NSViewGeometryObserver in AppKit/NSView.m): macOS 26.7.3 runs the block once, inside the call.
    expectResult(calls == 1 && seen == view, "the block runs once, at once, with the view");
    calls = 0; seen = nil;

    [view setFrame:NSMakeRect(20, 20, 50, 50)];
    expectResult(calls == 1 && seen == view, "the view's own frame change calls the block with the view");
    [view setBoundsOrigin:NSMakePoint(5, 5)];
    expectResult(calls == 2, "the view's bounds change calls the block");
    calls = 0;
    [parent setFrameSize:NSMakeSize(210, 210)];
    expectResult(calls >= 1, "an ancestor's frame change calls the block");
    calls = 0;
    [other setFrame:NSMakeRect(90, 90, 20, 20)];
    expectResult(calls == 0, "a view that is not an ancestor does not call the block");
    calls = 0;
    [window setFrame:NSMakeRect(80, 80, 300, 300) display:NO];
    expectResult(calls >= 1, "the window resizing calls the block");
    calls = 0;
    [window setFrameOrigin:NSMakePoint(120, 120)];
    expectResult(calls == 0, "moving the window without resizing it does not call the block");

    // A view that leaves its superview, or goes to another one, is told once.
    NSView *second = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
    [parent addSubview:second];
    calls = 0;
    [second addSubview:view];
    expectResult(calls == 1, "moving the view to another superview calls the block once");
    calls = 0;
    [second setFrameOrigin:NSMakePoint(10, 10)];
    expectResult(calls == 1, "the move of an ancestor calls the block");
    calls = 0;
    [view removeFromSuperview];
    expectResult(calls == 1, "removing the view from its superview calls the block once");
    calls = 0;
    [parent addSubview:view];
    expectResult(calls == 1, "adding the view to a superview calls the block once");
    [second release];

    [token release];
    calls = 0;
    [view setFrame:NSMakeRect(30, 30, 50, 50)];
    expectResult(calls == 0, "no call after the token is released");
    [window close];
    printf("RESULT failures=%u\n", failures);
    return failures ? 1 : 0;
} }
