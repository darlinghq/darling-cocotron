// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// The size that Auto Layout constraints ask of a window goes past its minimum and maximum content size (the limits
// bind the user's resizing only). The X11 backend hints those limits to the window manager (WM_NORMAL_HINTS), and a
// window manager that has read the hints refuses or cuts down a resize outside them, so the hints have to give way to
// the window's own new size before the resize is requested; without it the window stays at its old size or ends at the
// limit, depending on how far the window manager is with the window.
// Driver: appkit-x11-size-limits-programmatic-resize-x11.sh (it supplies a window manager that checks resizes against
// the hints and looks at the windows). Prints READY when both windows are up and managed, then, for each window,
// "FRAME <name> <frame w> <frame h> <content w> <content h>", and RESIZED when done.
//   limits-max: content size limits 200x150 to 400x300, constraints first ask for 350x250 and then for 640x480
//   limits-min: content size limits 500x400 to 900x700, constraints first ask for 600x450 and then for 200x150
// Both limits are set, as a window manager that refuses a resize (see the driver) needs both hints.
#import <AppKit/AppKit.h>
#include <stdio.h>

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSWindow *makeWindow(NSString *title, CGFloat x, NSSize minimum, NSSize maximum, NSSize first, NSArray **constraints) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(x, 100, first.width, first.height)
                                              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
    [w setReleasedWhenClosed: NO];
    [w setTitle: title];
    [w setContentMinSize: minimum];
    [w setContentMaxSize: maximum];
    NSView *child = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    NSView *cv = [w contentView];
    [child setTranslatesAutoresizingMaskIntoConstraints: NO];
    [cv addSubview: child];
    [cv addConstraints: [NSLayoutConstraint constraintsWithVisualFormat: @"H:|[c]|" options: 0 metrics: nil views: @{@"c": child}]];
    [cv addConstraints: [NSLayoutConstraint constraintsWithVisualFormat: @"V:|[c]|" options: 0 metrics: nil views: @{@"c": child}]];
    NSLayoutConstraint *width = [NSLayoutConstraint constraintWithItem: child attribute: NSLayoutAttributeWidth relatedBy: NSLayoutRelationEqual
                                                                toItem: nil attribute: NSLayoutAttributeNotAnAttribute multiplier: 1 constant: first.width];
    NSLayoutConstraint *height = [NSLayoutConstraint constraintWithItem: child attribute: NSLayoutAttributeHeight relatedBy: NSLayoutRelationEqual
                                                                 toItem: nil attribute: NSLayoutAttributeNotAnAttribute multiplier: 1 constant: first.height];
    [child addConstraints: @[width, height]];
    *constraints = @[width, height];
    return w;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSArray *maxConstraints, *minConstraints;
        NSWindow *max = makeWindow(@"limits-max", 50, NSMakeSize(200, 150), NSMakeSize(400, 300), NSMakeSize(350, 250), &maxConstraints);
        NSWindow *min = makeWindow(@"limits-min", 700, NSMakeSize(500, 400), NSMakeSize(900, 700), NSMakeSize(600, 450), &minConstraints);
        [max orderFront: nil];
        [min orderFront: nil];
        spin(2.0);
        printf("READY\n");
        fflush(stdout);
        spin(0.5);

        [maxConstraints[0] setConstant: 640];
        [maxConstraints[1] setConstant: 480];
        [minConstraints[0] setConstant: 200];
        [minConstraints[1] setConstant: 150];
        spin(2.0);
        NSWindow *windows[] = {max, min};
        NSString *names[] = {@"limits-max", @"limits-min"};
        for (int i = 0; i < 2; i++) {
            NSRect frame = [windows[i] frame], content = [windows[i] contentRectForFrameRect: frame];
            printf("FRAME %s %.0f %.0f %.0f %.0f\n", [names[i] UTF8String], frame.size.width, frame.size.height,
                   content.size.width, content.size.height);
        }
        printf("RESIZED\n");
        fflush(stdout);
        spin(3.0);
    }
    return 0;
}
