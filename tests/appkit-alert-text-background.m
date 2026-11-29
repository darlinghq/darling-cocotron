// Copyright (C) 2026 Lubos Dolezel
//
// The message and informative text of an alert are labels: they sit directly on the alert window's background and
// do not paint a background of their own (on macOS the text fields found through the alert window's content view
// have drawsBackground off and no bezel; checked by black-box probe on macOS 10.14 and 26). A text field that
// draws its background shows up as a white box behind the text on the light gray alert window. Each text field of
// the alert is checked through its public properties, and by rendering it: a pixel at the right edge of
// the field, away from any glyph, has to stay transparent. Covers a plain alert, one with an accessory view and one with the
// suppression checkbox. The panel is laid out with the public -layout; nothing is shown. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static void checkAlert(NSAlert *alert, const char *name) {
    [alert layout];
    NSUInteger fields = 0;
    for (NSView *view in [[[alert window] contentView] subviews]) {
        if (![view isKindOfClass: [NSTextField class]] || view == [alert accessoryView])
            continue;
        NSTextField *field = (NSTextField *) view;
        fields++;
        char what[256];
        snprintf(what, sizeof what, "%s: text field %lu does not draw a background", name, (unsigned long) fields);
        expect(![field drawsBackground], what);
        snprintf(what, sizeof what, "%s: text field %lu has no bezel", name, (unsigned long) fields);
        expect(![field isBezeled], what);

        NSBitmapImageRep *rep = [field bitmapImageRepForCachingDisplayInRect: [field bounds]];
        [field cacheDisplayInRect: [field bounds] toBitmapImageRep: rep];
        // The texts are short, so the right edge of the field, halfway down, is clear of glyphs.
        NSColor *corner = [rep colorAtX: (NSInteger) [rep pixelsWide] - 4 y: (NSInteger) [rep pixelsHigh] / 2];
        snprintf(what, sizeof what, "%s: text field %lu renders transparent where there is no glyph", name, (unsigned long) fields);
        expect(corner != nil && [corner alphaComponent] < 0.01, what);
    }
    char what[256];
    snprintf(what, sizeof what, "%s: message and informative text fields found", name);
    expect(fields == 2, what);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSAlert *plain = [[NSAlert alloc] init];
        [plain setMessageText: @"No application is set"];
        [plain setInformativeText: @"Choose one in Get Info."];
        [plain addButtonWithTitle: @"OK"];
        [plain addButtonWithTitle: @"Cancel"];
        [plain addButtonWithTitle: @"Other"];
        checkAlert(plain, "plain");

        NSAlert *accessory = [[NSAlert alloc] init];
        [accessory setMessageText: @"Message"];
        [accessory setInformativeText: @"Informative text"];
        [accessory addButtonWithTitle: @"OK"];
        [accessory setAccessoryView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 40)] autorelease]];
        checkAlert(accessory, "accessory view");

        NSAlert *suppression = [[NSAlert alloc] init];
        [suppression setMessageText: @"Message"];
        [suppression setInformativeText: @"Informative text"];
        [suppression addButtonWithTitle: @"OK"];
        [suppression setShowsSuppressionButton: YES];
        checkAlert(suppression, "suppression button");
    }
    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    return failures != 0;
}
