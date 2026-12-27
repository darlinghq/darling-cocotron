// Copyright (C) 2026 Darling contributors
//
// A window that is made without a size gets one from a content view that sets it when its constraints are updated, in
// the first display cycle after the window is ordered in. What the window system makes of the window before that (no
// window of X11 is smaller than 1 x 1, and a window manager can make it larger) is not a size to start from.
// Not run on macOS.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what, NSSize size) {
    printf("%s: %s: %g x %g\n", ok ? "ok" : "FAIL", what, size.width, size.height);
    failures += !ok;
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop mainRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSSize contentSize(NSWindow *window) {
    return [window contentRectForFrameRect: [window frame]].size;
}

@interface SizingView : NSView {
@public
    NSSize found;
    int updates;
}
@end

@implementation SizingView

- (void) updateConstraints {
    if (updates++ == 0) {
        found = contentSize([self window]);
        if (found.width == 0)
            [[self window] setContentSize: NSMakeSize(250, 150)];
    }
    [super updateConstraints];
}

@end

int main(void) {
    @autoreleasepool {
        [[NSApplication sharedApplication] setActivationPolicy: NSApplicationActivationPolicyRegular];
        for (int moved = 0; moved < 2; moved++) {
            NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 0, 0)
                                                           styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                             backing: NSBackingStoreBuffered
                                                               defer: YES];
            SizingView *view = [[SizingView alloc] initWithFrame: NSZeroRect];
            [window setContentView: view];
            [view setNeedsUpdateConstraints: YES];
            [window makeKeyAndOrderFront: nil];
            if (moved)
                [window setFrameOrigin: NSMakePoint(300, 300)];
            spin(0.5);
            expect(view->updates > 0 && NSEqualSizes(view->found, NSZeroSize),
                   moved ? "size at the first update, moved" : "size at the first update", view->found);
            expect(NSEqualSizes(contentSize(window), NSMakeSize(250, 150)), "size set in it", contentSize(window));
            [window setContentSize: NSMakeSize(120, 80)];
            spin(0.3);
            expect(NSEqualSizes(contentSize(window), NSMakeSize(120, 80)), "size set later", contentSize(window));
            [window orderOut: nil];
        }

        // Nothing gives this one a size: it has none, or the one of the window system.
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 0, 0)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: YES];
        [window makeKeyAndOrderFront: nil];
        spin(0.5);
        NSSize size = contentSize(window);
        expect(size.width < 50 && size.height < 50, "window that stays without a size", size);
        [window setContentSize: NSMakeSize(120, 80)];
        spin(0.3);
        expect(NSEqualSizes(contentSize(window), NSMakeSize(120, 80)), "size set later", contentSize(window));
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
