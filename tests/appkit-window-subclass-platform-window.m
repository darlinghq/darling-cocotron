// Copyright (C) 2026 Lubos Dolezel
//
// An NSWindow subclass that defines a method named -platformWindow for a purpose of its own (it is not part of
// Apple's API, so an application may) and returns something that is not an object, as a toolkit that keeps its own
// window object might. AppKit must not call that method: the window gets a layer-backed content view and a
// layer-backed subview, is shown, drawn and closed, and the subclass's method is never entered by AppKit.
// Passes on macOS as on Darling. Build: clang -framework AppKit appkit-window-subclass-platform-window.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

// what the subclass hands out: a C structure, not an Objective-C object
struct ToolkitWindow { const void *table; int serial; };
static const void *toolkitTable[4];
static struct ToolkitWindow toolkitWindow = { toolkitTable, 7 };
static int calls;
static BOOL ownCall;

@interface ToolkitNSWindow : NSWindow
- (void *) platformWindow;
@end

@implementation ToolkitNSWindow
- (void *) platformWindow {
    if (!ownCall)
        calls++;
    return &toolkitWindow;
}
@end

static void spin(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        ToolkitNSWindow *window = [[ToolkitNSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 240, 160)
                                                                     styleMask: NSWindowStyleMaskTitled
                                                                       backing: NSBackingStoreBuffered
                                                                         defer: NO];
        [window setReleasedWhenClosed: NO];
        NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 240, 160)];
        [content setWantsLayer: YES];
        NSView *child = [[NSView alloc] initWithFrame: NSMakeRect(20, 20, 80, 60)];
        [child setWantsLayer: YES];
        [content addSubview: child];
        [window setContentView: content];
        [window makeKeyAndOrderFront: nil];
        spin(1.0);
        CHECK([window isVisible], "the window is shown");
        CHECK([window windowNumber] > 0, "the window has a window number");
        CHECK([content window] == window && [child window] == window, "the views are in the window");
        [child setFrame: NSMakeRect(40, 30, 100, 70)];
        [content setNeedsDisplay: YES];
        [window display];
        spin(0.3);
        [window orderOut: nil];
        [window close];
        CHECK(calls == 0, "AppKit did not call the subclass's -platformWindow");
        ownCall = YES;
        CHECK([window platformWindow] == &toolkitWindow, "the subclass's -platformWindow answers its own value");
        [child release];
        [content release];
        [window release];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
