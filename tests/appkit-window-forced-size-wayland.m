/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window that cannot be resized is still given the size a compositor forces on it (xdg-shell: a maximized or
// fullscreen toplevel must obey the configured size). The window and its content view then have that size, instead
// of the content view staying at the window's maximum size in a corner of the larger surface; and it goes back to
// its own size when it is not maximized any more. The compositor is wayland-suspended-server, configuring 1000x600:
//   appkit-window-forced-size-wayland maximized    a 400x300 fixed-size window: 1000x600, then 400x300 again
//   appkit-window-forced-size-wayland maximized-setframe
//                                                  a borderless 400x300 fixed-size window stays 1000x600 when the app
//                                                  calls -setFrame:400x300 after the forced resize
//   appkit-window-forced-size-wayland sequence     maximized, fullscreen, maximized, none: 400x300 again
//   appkit-window-forced-size-wayland fullscreen   1000x600, fullscreen (a titled window is also promoted to the
//                                                  fullscreen style, which is exempt from the limits anyway)
//   appkit-window-forced-size-wayland borderless   the same for a borderless window, which is not promoted
//   appkit-window-forced-size-wayland plain        no state: the window keeps 400x300 (28f2bae26)
//   appkit-window-forced-size-wayland resizable    no state, a window with a 500x400 maximum: not above it
// plain and resizable are negative controls: they pass without the fix too, and show the fix is not applied to a
// window the compositor did not force. fullscreen is informational: a titled fullscreen window is exempt from the
// limits before the fix as well. sequence is informational too: its fullscreen step reaches 1000x600 before the
// fix, so it is not A/B evidence. maximized, maximized-setframe and borderless are the ones the fix changes.
// Run by appkit-window-forced-size-wayland.sh. Prints PASS on success.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

// Every content size the window had, from its resize notifications (and each loop turn, in case one is not posted).
// The checks read this record, not a poll, so a size that was there for less than a poll step is still seen.
static NSMutableArray *seen;
static void record(NSWindow *window) {
    NSSize size = [[window contentView] frame].size;
    NSValue *last = [seen lastObject];
    if (!last || !NSEqualSizes([last sizeValue], size))
        [seen addObject: [NSValue valueWithSize: size]];
}
@interface SizeRecorder : NSObject
- (void) windowDidResize: (NSNotification *) note;
@end
@implementation SizeRecorder
- (void) windowDidResize: (NSNotification *) note { record([note object]); }
@end

// Runs the loop until the recorded content sizes say it: 0 the forced 1000x600 was seen, 1 the last size is the fixed
// 400x300, 2 no size above 500x400 was seen and 3 only 400x300 was seen (2 and 3 hold until the time is up). Returns
// whether they do, and for 1 to 3 the window frame fills with the current size.
static BOOL waitFor(NSWindow *window, int want, NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    for (;;) {
        record(window);
        NSSize content = [[window contentView] frame].size;
        NSSize expected = [window contentRectForFrameRect: [window frame]].size;
        BOOL fills = content.width == expected.width && content.height == expected.height;
        BOOL ok = YES;
        for (NSValue *v in seen) {
            NSSize s = [v sizeValue];
            if (want == 0 && s.width > 900 && s.height > 500) { ok = YES; break; }
            if (want == 0) ok = NO;
            if (want == 2 && (s.width > 500 || s.height > 400)) ok = NO;
            if (want == 3 && (s.width != 400 || s.height != 300)) ok = NO;
        }
        if (want == 1)
            ok = content.width == 400 && content.height == 300;
        BOOL done = want == 0 ? ok : want == 1 ? ok && fills : ok && fills && [until timeIntervalSinceNow] <= 0;
        if (done)
            return YES;
        if ([until timeIntervalSinceNow] <= 0) {
            printf("window %g x %g content view %g x %g, sizes seen:", [window frame].size.width,
                   [window frame].size.height, content.width, content.height);
            for (NSValue *v in seen)
                printf(" %gx%g", [v sizeValue].width, [v sizeValue].height);
            printf("\n");
            return NO;
        }
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

int main(int argc, char **argv) {
    static const char *modes[] = {"maximized", "sequence", "fullscreen", "borderless", "plain", "resizable", "maximized-setframe"};
    int mode = -1;
    for (int i = 0; argc == 2 && i < 7; i++)
        if (!strcmp(argv[1], modes[i]))
            mode = i;
    if (mode < 0) {
        fprintf(stderr, "usage: %s maximized|sequence|fullscreen|borderless|plain|resizable|maximized-setframe\n", argv[0]);
        return 2;
    }
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUInteger style = (mode == 3 || mode == 6) ? NSWindowStyleMaskBorderless
                         : NSWindowStyleMaskTitled | (mode == 5 ? NSWindowStyleMaskResizable : 0);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: style
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        if (mode == 5)
            [window setMaxSize: NSMakeSize(500, 400)];
        if (mode <= 3 || mode == 6) { // what a fixed-size app does: the window's own limits are what the forced size must get past
            [window setContentMinSize: NSMakeSize(400, 300)];
            [window setContentMaxSize: NSMakeSize(400, 300)];
        }
        seen = [NSMutableArray array];
        SizeRecorder *recorder = [SizeRecorder new];
        [[NSNotificationCenter defaultCenter] addObserver: recorder selector: @selector(windowDidResize:)
                                                     name: NSWindowDidResizeNotification object: window];
        record(window);
        [window makeKeyAndOrderFront: nil];
        if ((mode <= 3 || mode == 6) && !waitFor(window, 0, 15)) {
            printf("FAIL: the content view did not get the forced size\n");
            failures++;
        }
        if (mode == 6) {
            [window setFrame: NSMakeRect(100, 100, 400, 300) display: YES];
            NSDate *settle = [NSDate dateWithTimeIntervalSinceNow: 1.5];
            while ([settle timeIntervalSinceNow] > 0) {
                [window displayIfNeeded];
                NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                   inMode: NSDefaultRunLoopMode dequeue: YES];
                if (e)
                    [NSApp sendEvent: e];
            }
            NSSize winSize = [window frame].size;
            NSSize contentSize = [[window contentView] frame].size;
            if (winSize.width != 1000 || winSize.height != 600 ||
                contentSize.width != 1000 || contentSize.height != 600) {
                printf("FAIL: after setFrame back to fixed size, window %g x %g content view %g x %g, expected 1000 x 600\n",
                       winSize.width, winSize.height, contentSize.width, contentSize.height);
                failures++;
            }
        }
        if (mode <= 1 && !waitFor(window, 1, 20)) {
            printf("FAIL: the content view did not go back to 400x300\n");
            failures++;
        }
        if (mode <= 1) { // keep running so the restored surface is committed before the process exits
            NSDate *dwell = [NSDate dateWithTimeIntervalSinceNow: 1];
            while ([dwell timeIntervalSinceNow] > 0) {
                [window displayIfNeeded];
                NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                   inMode: NSDefaultRunLoopMode dequeue: YES];
                if (e)
                    [NSApp sendEvent: e];
            }
        }
        if ((mode == 4 || mode == 5) && !waitFor(window, mode == 4 ? 3 : 2, 4)) {
            printf("FAIL: the content view is not as it should be for a window the compositor did not force\n");
            failures++;
        }
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
