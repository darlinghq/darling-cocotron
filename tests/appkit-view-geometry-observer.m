/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSView _observerForChangesInGeometryInWindow:], a private method that SwiftUI's hosting view calls the first time it
 * works out its transform: the block runs when the geometry of the view in its window changes (the frame or bounds of
 * the view or of an ancestor, its window moving or resizing) and stops when the returned token is released. Without
 * the method the call is an unrecognized selector inside SwiftUI's layout and the hosting view never lays out.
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
    expectResult(calls == 0, "no call before a change");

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
    expectResult(calls >= 1, "the window moving and resizing calls the block");

    [token release];
    calls = 0;
    [view setFrame:NSMakeRect(30, 30, 50, 50)];
    expectResult(calls == 0, "no call after the token is released");
    [window close];
    printf("RESULT failures=%u\n", failures);
    return failures ? 1 : 0;
} }
