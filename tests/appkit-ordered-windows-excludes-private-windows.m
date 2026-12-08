// -[NSApplication orderedWindows] is the application's windows, front to back, and leaves out panels
// (documented). The application's own helper windows (the menu bar window, the image cache windows) are
// windows of the private style, which -windows never lists; -orderedWindows must not list them either.
// Needs a window server (DARLING_APPKIT_BACKEND=wayland in a compositor, or x11).
// QUIRK test: the documentation does not say that helper windows are left out of -orderedWindows. On macOS 10.14.4 and
// 26.7.3 (black-box probe) every window in -orderedWindows is also in -windows, and panels and the application's own
// helper windows are not listed; this pins that for the private-style helper windows here.
#import <AppKit/AppKit.h>
#include <stdio.h>

// The private window style bit AppKit gives its helper windows (AppKit/NSWindow-Private.h).
#define PrivateWindowBit 0x8000000

static int failures;
static void expect(BOOL condition, const char *message) {
    if (!condition) {
        printf("FAIL %s\n", message);
        failures++;
    } else {
        printf("PASS %s\n", message);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

        NSWindow *ordinary = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
                                                         styleMask:NSWindowStyleMaskTitled
                                                           backing:NSBackingStoreBuffered
                                                             defer:NO];
        [ordinary setReleasedWhenClosed:NO];
        NSWindow *helper = [[NSWindow alloc] initWithContentRect:NSMakeRect(400, 100, 200, 100)
                                                       styleMask:NSWindowStyleMaskBorderless | PrivateWindowBit
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        [helper setReleasedWhenClosed:NO];
        NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(700, 100, 200, 100)
                                                    styleMask:NSWindowStyleMaskTitled
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        [panel setReleasedWhenClosed:NO];

        [helper orderFront:nil];
        [panel orderFront:nil];
        [ordinary orderFront:nil];

        expect([ordinary isVisible] && [helper isVisible], "the ordinary window and the helper window are ordered in");
        expect([NSApp windowWithWindowNumber:[helper windowNumber]] == helper,
               "the helper window is known to the window registry, so only the filter can keep it out of the list");
        NSArray *ordered = [NSApp orderedWindows];
        expect([ordered containsObject:ordinary], "-orderedWindows lists the ordinary window");
        expect(![ordered containsObject:panel], "-orderedWindows leaves out the panel");
        expect(![ordered containsObject:helper], "-orderedWindows leaves out the helper window");
        BOOL subset = YES;
        for (NSWindow *window in ordered)
            if (![[NSApp windows] containsObject:window])
                subset = NO;
        expect(subset, "every window in -orderedWindows is also in -windows");
        NSArray *all = [NSApp windows];
        expect([all containsObject:ordinary] && [all containsObject:panel] && ![all containsObject:helper],
               "-windows lists the ordinary window and the panel, and never the helper window");

        [ordinary orderOut:nil];
        [helper orderOut:nil];
        [panel orderOut:nil];
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures ? 1 : 0;
}
