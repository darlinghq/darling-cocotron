/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window that draws on every run loop pass while the compositor resizes it must not show a frame with the old
// layout in a buffer of the new size (darlinghq/darling#4070). The window asks for 400x300 and
// wayland-suspended-server configures 1000x600. The view paints red when the context size, the window frame and
// the content view disagree and green when they agree. Such draws happen between the configure and its report to
// the NSWindow (they are counted); the compositor, which prints RED for a committed buffer with a red pixel, must
// never get one. Run by appkit-window-configured-size-first-present-wayland.sh. Prints PASS on success.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int mismatched, agreedAtForcedSize;

@interface CheckView : NSView
@end
@implementation CheckView
- (void) drawRect: (NSRect) rect {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    NSSize buffer = NSMakeSize(CGBitmapContextGetWidth(context), CGBitmapContextGetHeight(context));
    NSSize frame = [[self window] frame].size;
    BOOL agree = NSEqualSizes(buffer, frame) && NSEqualSizes([self bounds].size, frame);
    if (!agree) {
        if (mismatched++ == 0)
            printf("INFO: context %g x %g, window %g x %g, content view %g x %g\n", buffer.width, buffer.height,
                   frame.width, frame.height, [self bounds].size.width, [self bounds].size.height);
    } else if (frame.width == 1000 && frame.height == 600)
        agreedAtForcedSize++;
    CGContextSetRGBFillColor(context, agree ? 0 : 1, agree ? 1 : 0, 0, 1);
    CGContextFillRect(context, NSRectToCGRect([self bounds]));
}
@end

static void drawNow(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info) {
    NSView *view = info;
    [view setNeedsDisplay: YES];
    [view displayIfNeeded];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: NSWindowStyleMaskBorderless |
                                                                  NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        CheckView *view = [[CheckView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
        [window setContentView: view];
        [window orderFront: nil];
        CFRunLoopObserverContext info = {0, view, NULL, NULL, NULL};
        CFRunLoopObserverRef observer = CFRunLoopObserverCreate(NULL, kCFRunLoopAllActivities, YES, 0, drawNow, &info);
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);

        // Long enough for the configure and for the frames after it.
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 10];
        while ([until timeIntervalSinceNow] > 0 && agreedAtForcedSize < 30) {
            NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                                untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                   inMode: NSDefaultRunLoopMode
                                                  dequeue: YES];
            if (event)
                [NSApp sendEvent: event];
        }
        CFRunLoopObserverInvalidate(observer);
        printf("INFO: %d draws disagreed, %d agreed at 1000x600\n", mismatched, agreedAtForcedSize);
        if (agreedAtForcedSize == 0) {
            printf("FAIL: the window was never drawn at the configured size\n");
            return 1;
        }
        if (mismatched == 0) {
            printf("FAIL: no draw fell between the configure and its report, nothing was checked\n");
            return 1;
        }
        printf("PASS\n");
    }
    return 0;
}
