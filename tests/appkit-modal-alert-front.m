// CFLAGS: -framework Cocoa
/*
 Copyright (C) 2027 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// An application-modal alert that is run while another window already runs a modal session is shown in front of that
// window: a document window (blue), a modal dialog panel (green) and an alert with a red accessory view. Prints "READY" once
// the alert is up and stays for DURATION seconds (default 20), while appkit-modal-alert-front.sh looks at the screen.
//   appkit-modal-alert-front nested [DURATION]    the dialog is run by runModalForWindow:
//   appkit-modal-alert-front session [DURATION]   the dialog is a child window run by runModalSession:
//   appkit-modal-alert-front shown [DURATION]     the dialog is on the screen before its modal session begins
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface Filled : NSView {
  @public
    NSColor *color;
}
@end
@implementation Filled
- (void) drawRect: (NSRect) rect {
    [color setFill];
    NSRectFill([self bounds]);
}
@end

static Filled *filled(NSSize size, CGFloat r, CGFloat g, CGFloat b) {
    Filled *view = [[Filled alloc] initWithFrame: NSMakeRect(0, 0, size.width, size.height)];
    view->color = [[NSColor colorWithDeviceRed: r green: g blue: b alpha: 1] retain];
    return view;
}

static NSWindow *window(Class class, NSSize size, NSString *title, NSView *content) {
    NSWindow *result = [[class alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [result setContentView: content];
    [result setTitle: title];
    [result center];
    return result;
}

@interface Runner : NSObject {
  @public
    NSWindow *document;
    BOOL session;
    BOOL shown;
}
@end
@implementation Runner
- (void) alert {
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText: @"An alert over a modal dialog"];
    [alert setAccessoryView: filled(NSMakeSize(300, 80), 1, 0, 0)];
    NSTimer *ready = [NSTimer timerWithTimeInterval: 1 target: self selector: @selector(ready) userInfo: nil repeats: NO];
    [[NSRunLoop currentRunLoop] addTimer: ready forMode: NSModalPanelRunLoopMode];
    [alert runModal];
}
- (void) ready {
    printf("READY\n");
    fflush(stdout);
}
- (void) run {
    // A panel, as dialogs are: it becomes key, and the document window stays the main window
    NSWindow *dialog = window([NSPanel class], NSMakeSize(560, 220), @"dialog", filled(NSMakeSize(560, 220), 0, 1, 0));
    // Low on the screen, so that an alert in the usual place sticks out above it
    [dialog setFrameOrigin: NSMakePoint([dialog frame].origin.x, [document frame].origin.y)];
    NSTimer *timer = [NSTimer timerWithTimeInterval: 1.5 target: self selector: @selector(alert) userInfo: nil repeats: NO];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSModalPanelRunLoopMode];
    if (shown) {
        [dialog makeKeyAndOrderFront: nil];
        // The window is mapped before its session begins
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
    }
    if (!session) {
        [NSApp runModalForWindow: dialog];
        return;
    }
    [document addChildWindow: dialog ordered: NSWindowAbove];
    NSModalSession modal = [NSApp beginModalSessionForWindow: dialog];
    while ([NSApp runModalSession: modal] == NSRunContinuesResponse)
        [[NSRunLoop currentRunLoop] runMode: NSModalPanelRunLoopMode
                                 beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    [NSApp endModalSession: modal];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2 || (strcmp(argv[1], "nested") != 0 && strcmp(argv[1], "session") != 0 &&
                         strcmp(argv[1], "shown") != 0)) {
            fprintf(stderr, "usage: %s nested|session|shown [DURATION]\n", argv[0]);
            return 2;
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        Runner *runner = [Runner new];
        runner->session = strcmp(argv[1], "session") == 0;
        runner->shown = strcmp(argv[1], "shown") == 0;
        runner->document = window([NSWindow class], NSMakeSize(800, 600), @"document", filled(NSMakeSize(800, 600), 0, 0, 1));
        [runner->document makeKeyAndOrderFront: nil];
        [runner performSelector: @selector(run) withObject: nil afterDelay: 1];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t) ((argc > 2 ? atof(argv[2]) : 20) * NSEC_PER_SEC)),
                       dispatch_get_global_queue(0, 0), ^{ exit(0); });
        [NSApp activateIgnoringOtherApps: YES];
        [NSApp run];
    }
    return 0;
}
