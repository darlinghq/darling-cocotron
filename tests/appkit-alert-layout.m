// Copyright (C) 2026 Lubos Dolezel
//
// An alert is laid out like the one macOS 10.14 shows (probe measurements through the public API on Mojave,
// x86_64): a 64 point icon at x 24, a 290 point wide text column at x 104 that every text wraps at, and buttons
// right aligned under it; the panel is 420 points wide whatever the text and the screen size, and grows only when
// the buttons or an accessory view need more (https://developer.apple.com/design/human-interface-guidelines/alerts
// describes the elements). Heights follow the fonts and are only compared with each other. The panel is laid out
// with the public -layout and measured from its window; nothing is shown, so no window manager is needed, but the
// window server connection of whichever backend is in use is (run it with DARLING_APPKIT_BACKEND=x11 and with
// =wayland).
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

static NSView *subviewOfClass(NSAlert *alert, Class cls, NSUInteger index) {
    for (NSView *view in [[[alert window] contentView] subviews])
        if ([view isKindOfClass: cls] && index-- == 0)
            return view;
    return nil;
}

static NSAlert *makeAlert(NSString *message, NSString *informative, int buttons) {
    NSAlert *alert = [[NSAlert alloc] init];
    NSString *titles[] = {@"OK", @"Cancel", @"Other"};
    [alert setMessageText: message];
    if (informative != nil)
        [alert setInformativeText: informative];
    for (int i = 0; i < buttons; i++)
        [alert addButtonWithTitle: titles[i]];
    return alert;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        printf("screen width %g\n", NSWidth([[NSScreen mainScreen] visibleFrame]));
        NSString *longInfo =
                @"This informative text is long enough that it cannot fit on one line of a compact "
                 "alert panel, so it has to wrap onto several lines. It goes on for quite a while, "
                 "to make sure that the wrapping is not accidental: the text keeps going, and going.";
        NSMutableString *word = [NSMutableString string];
        for (int i = 0; i < 120; i++)
            [word appendString: @"W"];

        NSAlert *shortAlert = makeAlert(@"Short message", nil, 1);
        NSSize shortSize = panelSize(shortAlert);
        expect(shortSize.width == 420, "a short message gives a 420 point wide panel");
        NSView *icon = subviewOfClass(shortAlert, [NSImageView class], 0);
        expect(icon != nil && NSEqualRects([icon frame], NSMakeRect(24, NSHeight([icon frame]) == 64 ? shortSize.height - 16 - 64 : 0, 64, 64)),
               "the icon is 64 points, 24 from the left and 16 from the top");
        NSView *text = subviewOfClass(shortAlert, [NSTextField class], 0);
        expect(text != nil && NSMinX([text frame]) == 104 && NSWidth([text frame]) == 290,
               "the text column starts at x 104 and is 290 points wide");
        NSView *button = subviewOfClass(shortAlert, [NSButton class], 0);
        expect(button != nil && NSMaxX([button frame]) == shortSize.width - 20,
               "the buttons are right aligned");

        NSError *error = [NSError errorWithDomain: NSCocoaErrorDomain code: 256 userInfo: nil];
        NSAlert *errorAlert = [NSAlert alertWithError: error];
        NSSize errorSize = panelSize(errorAlert);
        expect(errorSize.width == 420, "an alert for an error is as wide as any other");

        NSAlert *longAlert = makeAlert(@"A message", longInfo, 1);
        NSSize longSize = panelSize(longAlert);
        expect(longSize.width == 420, "a long informative text wraps instead of widening the panel");
        expect(longSize.height > shortSize.height, "a long informative text makes the panel taller");
        expect(tallestText(longAlert) > 40, "a long text takes more than two lines");

        NSAlert *longMessage = makeAlert(longInfo, nil, 1);
        NSSize longMessageSize = panelSize(longMessage);
        expect(longMessageSize.width == 420 && longMessageSize.height > shortSize.height,
               "a long message wraps too");

        NSAlert *wordAlert = makeAlert(@"A message", word, 1);
        NSSize wordSize = panelSize(wordAlert);
        expect(wordSize.width == 420 && wordSize.height > shortSize.height,
               "a single long word wraps by characters and does not widen the panel");

        NSAlert *twoButtons = makeAlert(@"Short message", nil, 2);
        expect(panelSize(twoButtons).width == 420, "two buttons fit the usual width");

        NSAlert *threeButtons = makeAlert(@"Short message", nil, 3);
        NSSize threeSize = panelSize(threeButtons);
        expect(threeSize.width >= 420 && threeSize.width <= 440, "three buttons make the panel at most slightly wider");
        CGFloat leftmost = 1e9;
        for (NSView *view in [[[threeButtons window] contentView] subviews])
            if ([view isKindOfClass: [NSButton class]])
                leftmost = MIN(leftmost, NSMinX([view frame]));
        expect(leftmost >= 104 - 6, "the buttons do not reach the icon");

        NSAlert *withAccessory = makeAlert(@"Short message", @"Informative text", 2);
        NSView *accessory = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 40)];
        [withAccessory setAccessoryView: accessory];
        NSSize accessorySize = panelSize(withAccessory);
        expect(accessorySize.width >= 104 + 500, "an accessory view wider than the text column widens the panel");
        expect(NSMinX([accessory frame]) == 104, "the accessory view is in the text column");
        NSAlert *narrowAccessory = makeAlert(@"Short message", @"Informative text", 1);
        NSView *narrow = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 40)];
        [narrowAccessory setAccessoryView: narrow];
        NSSize narrowSize = panelSize(narrowAccessory);
        expect(narrowSize.width == 420 && narrowSize.height > panelSize(makeAlert(@"Short message", @"Informative text", 1)).height,
               "a narrow accessory view keeps the width and adds its height");

        [shortAlert release];
        [longAlert release];
        [accessory release];
        [narrow release];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
