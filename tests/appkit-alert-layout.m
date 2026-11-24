// Copyright (C) 2026 Lubos Dolezel
//
// An alert is sized to its text, not to the screen: a short message gives a narrow panel, a long text wraps at a
// fixed width, and neither depends on the size of the screen the alert is shown on. The Human Interface Guidelines
// describe alerts as compact panels with an icon, a bold message, informative text and buttons
// (https://developer.apple.com/design/human-interface-guidelines/alerts). The panel is laid out with the public
// -layout and measured from its window; nothing is shown, so no window manager is needed, but the window server
// connection of whichever backend is in use is (run it with DARLING_APPKIT_BACKEND=x11 and with =wayland).
// Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static NSSize panelSize(NSAlert *alert) {
    [alert layout];
    return [[alert window] contentRectForFrameRect: [[alert window] frame]].size;
}

static CGFloat tallestText(NSAlert *alert) {
    CGFloat tallest = 0;
    for (NSView *view in [[[alert window] contentView] subviews])
        if ([view isKindOfClass: [NSTextField class]])
            tallest = MAX(tallest, NSHeight([view frame]));
    return tallest;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        printf("screen width %g\n", NSWidth([[NSScreen mainScreen] visibleFrame]));

        NSAlert *shortAlert = [[NSAlert alloc] init];
        [shortAlert setMessageText: @"Short message"];
        NSSize shortSize = panelSize(shortAlert);
        expect(shortSize.width < 320, "a short message gives a narrow panel");
        expect(shortSize.width >= 160, "the panel is not narrower than its icon and buttons need");

        NSError *error = [NSError errorWithDomain: NSCocoaErrorDomain code: 256 userInfo: nil];
        NSAlert *errorAlert = [NSAlert alertWithError: error];
        NSSize errorSize = panelSize(errorAlert);
        expect(errorSize.width < 500, "an alert for an error with a one line description is not wide");
        expect(errorSize.height < 130, "the one line description does not wrap");

        NSAlert *longAlert = [[NSAlert alloc] init];
        [longAlert setMessageText: @"A message"];
        [longAlert setInformativeText:
                @"This informative text is long enough that it cannot fit on one line of a compact "
                 "alert panel, so it has to wrap onto several lines. It goes on for quite a while, "
                 "to make sure that the wrapping is not accidental: the text keeps going, and going."];
        NSSize longSize = panelSize(longAlert);
        expect(longSize.width < 500, "a long text wraps at a fixed width, whatever the screen size");
        expect(tallestText(longAlert) > 40, "a long text takes more than two lines");
        expect(longSize.width > shortSize.width, "the long text gives a wider panel than the short message");

        [shortAlert release];
        [longAlert release];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
