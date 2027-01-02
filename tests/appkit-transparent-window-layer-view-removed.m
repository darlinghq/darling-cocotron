// Copyright (C) 2027 Lubos Dolezel
//
// A layer-backed view is taken out of a borderless window that is transparent, which takes the mouse only where something
// is drawn, and the autorelease pool of the removal is drained at once: what the window kept of the view's drawing surface
// must not be in that pool. This is how a menu or popup of a toolkit closes. Passes on macOS 27.3.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        for (int i = 0; i < 20; i++) {
            NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 120, 80)
                                                           styleMask: NSWindowStyleMaskBorderless
                                                             backing: NSBackingStoreBuffered
                                                               defer: NO];
            window.releasedWhenClosed = NO;
            window.opaque = NO;
            window.backgroundColor = [NSColor clearColor];
            @autoreleasepool {
                NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 120, 80)] autorelease];
                view.wantsLayer = YES;
                CGColorRef color = CGColorCreateGenericRGB(0, 0.5, 1, 1);
                view.layer.backgroundColor = color;
                CGColorRelease(color);
                window.contentView = view;
                [window orderFrontRegardless];
                [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
            }
            @autoreleasepool {
                window.contentView = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 120, 80)] autorelease];
            }
            [window close];
            [window release];
            @autoreleasepool {
                [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
            }
        }
        printf("PASS\n");
    }
    return 0;
}
