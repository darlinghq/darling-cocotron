// CFLAGS: -framework Cocoa
/*
 Copyright (C) 2027 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The window of an application modal session stays in front of the program's other windows when the user clicks one of
// them: a document window (blue) and the window that -[NSApplication runModalForWindow:] runs for (red). Prints "READY"
// once the session runs and stays for DURATION seconds (default 20), while coregraphics-modal-click.sh clicks the
// document window and looks at the screen.
// Usage: appkit-modal-click [DURATION]
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <stdlib.h>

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

static NSWindow *window(NSSize size, NSString *title, NSColor *color) {
    NSRect rect = NSMakeRect(100, 100, size.width, size.height);
    NSWindow *result = [[NSWindow alloc] initWithContentRect: rect
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    Filled *view = [[Filled alloc] initWithFrame: NSMakeRect(0, 0, size.width, size.height)];
    view->color = [color retain];
    [result setContentView: view];
    [result setTitle: title];
    return result;
}

@interface Runner : NSObject {
    NSWindow *_modal;
}
@end
@implementation Runner
- (void) run {
    _modal = window(NSMakeSize(300, 150), @"modal", [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]);
    NSTimer *ready = [NSTimer timerWithTimeInterval: 1 target: self selector: @selector(ready) userInfo: nil repeats: NO];
    [[NSRunLoop currentRunLoop] addTimer: ready forMode: NSModalPanelRunLoopMode];
    [NSApp runModalForWindow: _modal];
}
- (void) ready {
    printf("READY\n");
    fflush(stdout);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *document = window(NSMakeSize(640, 480), @"document",
                                    [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1]);
        [document makeKeyAndOrderFront: nil];
        Runner *runner = [Runner new];
        [runner performSelector: @selector(run) withObject: nil afterDelay: 1];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t) ((argc > 1 ? atof(argv[1]) : 20) * NSEC_PER_SEC)),
                       dispatch_get_global_queue(0, 0), ^{ exit(0); });
        [NSApp activateIgnoringOtherApps: YES];
        [NSApp run];
    }
    return 0;
}
