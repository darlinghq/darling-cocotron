/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// CFLAGS: -framework Foundation -framework AppKit
// The frame view of a titled window answers the private -_updateMouseTracking, which applications send to it after they
// change the window; sending it does not raise. Evidence: black-box probe on Mac OS X 10.14.4 (runtime queries only):
// class_respondsToSelector(NSThemeFrame, @selector(_updateMouseTracking)) is YES, the frame view of a titled window
// (the superview of its content view) is an NSThemeFrame, and sending it the message returns normally.
// Prints PASS or FAIL per row; the exit code is 1 on any FAIL.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 150)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *frame = [[window contentView] superview];
        SEL update = NSSelectorFromString(@"_updateMouseTracking");
        expect(frame != nil, "the content view has a frame view as its superview");
        expect([frame respondsToSelector: update], "the frame view responds to -_updateMouseTracking");
        [window makeKeyAndOrderFront: nil];
        [window setContentSize: NSMakeSize(260, 180)];
        BOOL raised = NO;
        @try {
            [frame performSelector: update];
        } @catch (NSException *e) {
            raised = YES;
        }
        expect(!raised, "sending -_updateMouseTracking after a resize does not raise");
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
        expect([[window contentView] superview] == frame, "the window keeps its frame view");
        [window close];
    }
    return failures == 0 ? 0 : 1;
}
