/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSApplication _cursorRectCursor], the private method WebKit sends before
 * it sets the cursor for the content under the pointer. Same results on macOS
 * 26.7.3: nil until the pointer has entered a cursor rectangle
 * (-addCursorRect:cursor:), then that rectangle's cursor, which stays when the
 * pointer moves on to the rest of the window or out of it.
 * Needs a window server that lets CGWarpMouseCursorPosition move the pointer
 * (X11).
 */
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface RectView : NSView
@end

@implementation RectView
- (void) resetCursorRects
{
    [self addCursorRect: NSMakeRect(0, 0, 100, 100) cursor: [NSCursor IBeamCursor]];
}
@end

static id cursorRectCursor(void)
{
    return ((id (*)(id, SEL)) objc_msgSend)(NSApp, sel_registerName("_cursorRectCursor"));
}

static void spin(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        expect(cursorRectCursor() == nil, "no cursor rect cursor without a window");

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 300)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setContentView: [[[RectView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease]];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        spin(1);

        // The rectangle is the bottom left 100 x 100 points of the content. The pointer is moved in global
        // coordinates (origin at the top left of the main screen).
        CGFloat screenHeight = [[[NSScreen screens] objectAtIndex: 0] frame].size.height;
        NSRect content = [window contentRectForFrameRect: [window frame]];
        CGPoint outside = CGPointMake(NSMaxX(content) + 100, screenHeight - NSMidY(content));
        CGWarpMouseCursorPosition(outside);
        spin(2);
        expect([window isKeyWindow], "the window is key");
        expect(cursorRectCursor() == nil, "no cursor rect cursor before the pointer entered a cursor rectangle");

        CGWarpMouseCursorPosition(CGPointMake(NSMinX(content) + 50, screenHeight - (NSMinY(content) + 50)));
        spin(2);
        expect(cursorRectCursor() == [NSCursor IBeamCursor], "the rectangle's cursor while the pointer is in it");

        CGWarpMouseCursorPosition(CGPointMake(NSMinX(content) + 200, screenHeight - (NSMinY(content) + 200)));
        spin(2);
        expect(cursorRectCursor() == [NSCursor IBeamCursor], "the rectangle's cursor stays in the rest of the window");

        CGWarpMouseCursorPosition(outside);
        spin(2);
        expect(cursorRectCursor() == [NSCursor IBeamCursor], "the rectangle's cursor stays outside the window");
        [window close];
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
