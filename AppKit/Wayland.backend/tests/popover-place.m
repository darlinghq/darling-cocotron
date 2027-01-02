// SPDX-License-Identifier: MIT
// Copyright (C) 2027 Lubos Dolezel
//
// The window of the popover placement test, driven by popover-place-run.sh: a red window with a blue view, and
// a green popover shown from it three seconds after the window, when the script has put the window somewhere else. Then a popover that is shown at once with its window and wants the keyboard.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface ColorView : NSView {
@public
    NSColor *color;
}
@end
@implementation ColorView
- (void) drawRect: (NSRect) rect {
    [color set];
    NSRectFill([self bounds]);
}
@end

static ColorView *colored(NSRect frame, CGFloat red, CGFloat green, CGFloat blue) {
    ColorView *view = [[ColorView alloc] initWithFrame: frame];
    view->color = [[NSColor colorWithDeviceRed: red green: green blue: blue alpha: 1] retain];
    return view;
}

static void pump(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    do {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        [pool release];
    } while ([end timeIntervalSinceNow] > 0);
}

static void say(const char *what) {
    puts(what);
    fflush(stdout);
}

static NSPopover *makePopover(NSView *content) {
    NSPopover *popover = [[NSPopover alloc] init];
    NSViewController *controller = [[NSViewController alloc] init];
    [controller setView: content];
    [popover setAnimates: NO];
    [popover setContentViewController: controller];
    return popover;
}

int main(void) {
    [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    [NSApp finishLaunching];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(60, 60, 400, 300)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setTitle: @"Popover place fixture"];
    ColorView *background = colored(NSMakeRect(0, 0, 400, 300), 1, 0, 0);
    ColorView *anchor = colored(NSMakeRect(180, 200, 40, 20), 0, 0, 1);
    [background addSubview: anchor];
    [window setContentView: background];
    [window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    pump(1);
    say("READY");
    pump(3);

    NSPopover *popover = makePopover(colored(NSMakeRect(0, 0, 120, 60), 0, 1, 0));
    [popover showRelativeToRect: NSZeroRect ofView: anchor preferredEdge: NSMinYEdge];
    pump(0.5);
    say("SHOWN below");
    pump(5); // the script moves the window once more
    [popover showRelativeToRect: NSZeroRect ofView: anchor preferredEdge: NSMaxXEdge];
    pump(0.5);
    say("SHOWN right");
    pump(3);
    [popover close];
    [window orderOut: nil];
    pump(1);

    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 20, 100, 22)];
    ColorView *content = colored(NSMakeRect(0, 0, 120, 60), 0, 1, 0);
    [content addSubview: field];
    NSPopover *editing = makePopover(content);
    [window makeKeyAndOrderFront: nil];
    [editing showRelativeToRect: NSZeroRect ofView: anchor preferredEdge: NSMinYEdge];
    pump(2);
    say([field currentEditor] != nil && [[content window] isKeyWindow] ? "PASS shown with its window: has the keyboard"
                                                                      : "FAIL shown with its window: has the keyboard");
    say("SHOWN at once");
    pump(3);
    say("DONE");
    return 0;
}
