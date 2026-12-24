/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * +[NSMenu menuTypeForEvent:], the private class method WebKit sends with
 * every mouse event to learn whether it opens a context menu. Same results on
 * macOS 26.7.3: 1 for a right mouse down and for a left mouse down with
 * Control held (whatever other modifiers are held too), 0 for any other event
 * and for nil. Without it every mouse event in a WebView raised before
 * reaching the page.
 * No window server needed.
 */
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static long menuType(NSEvent *event)
{
    return ((long (*)(id, SEL, id)) objc_msgSend)([NSMenu class], sel_registerName("menuTypeForEvent:"), event);
}

static NSEvent *mouse(NSEventType type, NSEventModifierFlags flags)
{
    return [NSEvent mouseEventWithType: type location: NSMakePoint(10, 10) modifierFlags: flags timestamp: 0
                          windowNumber: 0 context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        expect([NSMenu respondsToSelector: sel_registerName("menuTypeForEvent:")], "NSMenu answers menuTypeForEvent:");
        expect(menuType(mouse(NSEventTypeLeftMouseDown, 0)) == 0, "left mouse down: none");
        expect(menuType(mouse(NSEventTypeLeftMouseDown, NSEventModifierFlagControl)) == 1,
               "left mouse down with Control: context menu");
        expect(menuType(mouse(NSEventTypeLeftMouseDown, NSEventModifierFlagControl | NSEventModifierFlagShift)) == 1,
               "left mouse down with Control and Shift: context menu");
        expect(menuType(mouse(NSEventTypeLeftMouseDown, NSEventModifierFlagCommand)) == 0,
               "left mouse down with Command: none");
        expect(menuType(mouse(NSEventTypeLeftMouseUp, NSEventModifierFlagControl)) == 0,
               "left mouse up with Control: none");
        expect(menuType(mouse(NSEventTypeLeftMouseDragged, NSEventModifierFlagControl)) == 0,
               "left mouse dragged with Control: none");
        expect(menuType(mouse(NSEventTypeRightMouseDown, 0)) == 1, "right mouse down: context menu");
        expect(menuType(mouse(NSEventTypeRightMouseUp, 0)) == 0, "right mouse up: none");
        expect(menuType(mouse(NSEventTypeRightMouseDragged, 0)) == 0, "right mouse dragged: none");
        expect(menuType(mouse(NSEventTypeOtherMouseDown, 0)) == 0, "other mouse down: none");
        expect(menuType(mouse(NSEventTypeMouseMoved, NSEventModifierFlagControl)) == 0, "mouse moved: none");
        NSEvent *key = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                    windowNumber: 0 context: nil characters: @"a" charactersIgnoringModifiers: @"a"
                                       isARepeat: NO keyCode: 0];
        expect(menuType(key) == 0, "key down: none");
        expect(menuType(nil) == 0, "nil: none");
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
