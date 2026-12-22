/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window that displays between a size configure of the compositor and the report of that size to the NSWindow must
// not show that frame, with the old layout, in a buffer of the new size (darlinghq/darling#4070). The window is
// borderless and not resizable: Resizable alone gives a title bar to a program linked before SDK 10.7, and with it a
// client-side frame that makes the surface larger than the window. It asks for 400x300 and wayland-suspended-server
// configures 1000x600 maximized, a size that binds a window of any style. The window displays when its CG context is
// invalidated, which happens while the configure is applied. The view paints red when the context size, the window
// frame and the content view disagree and green when they agree; the compositor, which prints RED for a committed
// buffer with a red pixel, must never get a red one of 1000x600. Run by
// appkit-window-configured-size-first-present-wayland.sh. Prints PASS on success.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int gapDraws, staleDraws, agreedAtForcedSize;
static BOOL inGap;

static void printSizes(const char *when, NSWindow *window) {
    NSSize frame = [window frame].size, content = [[window contentView] bounds].size;
    CGContextRef context = [[window graphicsContext] graphicsPort];
    printf("INFO: %s: style mask %lu, context %zu x %zu, window %g x %g, content view %g x %g\n", when,
           (unsigned long) [window styleMask], CGBitmapContextGetWidth(context), CGBitmapContextGetHeight(context),
           frame.width, frame.height, content.width, content.height);
}

@interface NSWindow (PlatformWindowCallbacks)
- (void) platformWindowDidInvalidateCGContext: (id) platformWindow;
@end

@interface GapWindow : NSWindow
@end
@implementation GapWindow
- (void) platformWindowDidInvalidateCGContext: (id) platformWindow {
    [super platformWindowDidInvalidateCGContext: platformWindow];
    if (![self isVisible])
        return;
    gapDraws++;
    printSizes("context invalidated", self);
    inGap = YES;
    [[self contentView] display];
    [self flushWindow];
    inGap = NO;
}
// Posted by the report of a configure to the window.
- (void) printNotifiedSizes: (NSNotification *) note {
    printSizes([[note name] UTF8String], self);
}
@end

@interface CheckView : NSView
@end
@implementation CheckView
- (void) drawRect: (NSRect) rect {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    NSSize buffer = NSMakeSize(CGBitmapContextGetWidth(context), CGBitmapContextGetHeight(context));
    NSSize frame = [[self window] frame].size;
    BOOL agree = NSEqualSizes(buffer, frame) && NSEqualSizes([self bounds].size, frame);
    if (!agree) {
        if (inGap)
            staleDraws++;
        printf("INFO: stale draw: context %g x %g, window %g x %g, content view %g x %g\n", buffer.width,
               buffer.height, frame.width, frame.height, [self bounds].size.width, [self bounds].size.height);
    } else if (frame.width == 1000 && frame.height == 600)
        agreedAtForcedSize++;
    CGContextSetRGBFillColor(context, agree ? 0 : 1, agree ? 1 : 0, 0, 1);
    CGContextFillRect(context, NSRectToCGRect([self bounds]));
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        NSWindow *window = [[GapWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                        styleMask: NSWindowStyleMaskBorderless
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO];
        CheckView *view = [[CheckView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
        [window setContentView: view];
        [[NSNotificationCenter defaultCenter] addObserver: window
                                                 selector: @selector(printNotifiedSizes:)
                                                     name: NSWindowDidResizeNotification
                                                   object: window];
        [[NSNotificationCenter defaultCenter] addObserver: window
                                                 selector: @selector(printNotifiedSizes:)
                                                     name: NSWindowDidExposeNotification
                                                   object: window];
        printSizes("before the configure", window);
        [window orderFront: nil];

        // Until one second after the first draw at the configured size, for the frames after it.
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 10];
        NSDate *settled = nil;
        while ([until timeIntervalSinceNow] > 0 && (settled == nil || [settled timeIntervalSinceNow] > 0)) {
            NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                                untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                   inMode: NSDefaultRunLoopMode
                                                  dequeue: YES];
            if (event)
                [NSApp sendEvent: event];
            if (settled == nil && agreedAtForcedSize > 0)
                settled = [NSDate dateWithTimeIntervalSinceNow: 1];
        }
        printSizes("end", window);
        printf("INFO: %d gap draws, %d stale draws, %d draws agreed at 1000x600\n", gapDraws, staleDraws,
               agreedAtForcedSize);
        if (agreedAtForcedSize == 0) {
            printf("FAIL: the window was never drawn at the configured size\n");
            return 1;
        }
        if (gapDraws == 0 || staleDraws == 0) {
            printf("FAIL: no draw fell between the configure and its report, nothing was checked\n");
            return 1;
        }
        printf("PASS\n");
    }
    return 0;
}
