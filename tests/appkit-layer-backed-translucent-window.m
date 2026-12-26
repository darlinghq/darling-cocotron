// Copyright (C) 2026 Lubos Dolezel
//
// A window that is not opaque (a pop-up menu, for one) whose content is layer-backed shows that content, and what
// is below the window where it draws nothing. A green window lies below a transparent one that has a red
// layer-backed view in its middle. Run by appkit-layer-backed-translucent-window-x11.sh, or by hand:
//   appkit-layer-backed-translucent-window <seconds>
// It prints "READY <x> <y>", the screen position (from the top left) of the transparent 200x200 window.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

@interface RedView : NSView
@end
@implementation RedView
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1] setFill];
    NSRectFill(self.bounds);
}
@end

static NSWindow *borderlessWindow(NSRect frame) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    window.releasedWhenClosed = NO;
    return window;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        int seconds = argc > 1 ? atoi(argv[1]) : 10;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

        NSWindow *below = borderlessWindow(NSMakeRect(100, 100, 400, 400));
        below.backgroundColor = [NSColor colorWithDeviceRed: 0 green: 1 blue: 0 alpha: 1];
        [below makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            NSWindow *window = borderlessWindow(NSMakeRect(200, 200, 200, 200));
            window.level = NSPopUpMenuWindowLevel;
            window.opaque = NO;
            window.backgroundColor = [NSColor clearColor];
            RedView *red = [[RedView alloc] initWithFrame: NSMakeRect(50, 50, 100, 100)];
            red.wantsLayer = YES;
            [window.contentView addSubview: red];
            [window orderFront: nil];
            printf("READY %d %d\n", (int) NSMinX(window.frame),
                   (int) (NSMaxY(NSScreen.screens[0].frame) - NSMaxY(window.frame)));
            fflush(stdout);
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            exit(0);
        });
        [NSApp run];
    }
    return 0;
}
