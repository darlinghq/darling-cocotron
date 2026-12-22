/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// What the font manager does to the size of its selected font for "Smaller" and
// "Bigger" (-modifyFont: with NSSizeDownFontAction and NSSizeUpFontAction), and what
// -convertFont:toSize: makes of a size of 0 or less. Smaller is one point less; a
// result of 0 or less is not kept at 1 but asks for the default size, 12 points, as
// +fontWithName:size: does. Observed on macOS 26.7.3 and 10.14.4. No display
// needed. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expectSize(CGFloat actual, CGFloat expected, const char *what, CGFloat from) {
    BOOL ok = actual == expected;
    printf("%s %s %g: %g, expected %g\n", ok ? "PASS" : "FAIL", what, from, actual, expected);
    failures += !ok;
}

static CGFloat selectedSizeAfter(NSFontManager *manager, CGFloat size, NSInteger action) {
    NSFont *font = [NSFont fontWithName: @"Helvetica" size: size];
    [manager setSelectedFont: font isMultiple: NO];
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"Size" action: NULL keyEquivalent: @""] autorelease];
    [item setTag: action];
    [manager modifyFont: item];
    return [[manager selectedFont] pointSize];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFontManager *manager = [NSFontManager sharedFontManager];

        CGFloat down[][2] = {{13, 12}, {12, 11}, {6, 5}, {3, 2}, {2.5, 1.5}, {2, 1}, {1.5, 0.5}, {1, 12}, {0.5, 12}, {0.1, 12}};
        for (int i = 0; i < 10; i++)
            expectSize(selectedSizeAfter(manager, down[i][0], NSSizeDownFontAction), down[i][1], "Smaller from", down[i][0]);

        CGFloat up[][2] = {{12, 13}, {1, 2}, {0.5, 1.5}, {0.1, 1.1}};
        for (int i = 0; i < 4; i++)
            expectSize(selectedSizeAfter(manager, up[i][0], NSSizeUpFontAction), up[i][1], "Bigger from", up[i][0]);

        NSFont *helvetica = [NSFont fontWithName: @"Helvetica" size: 20];
        expectSize([[manager convertFont: helvetica toSize: 0] pointSize], 12, "convertFont:toSize: of size", 0);
        expectSize([[manager convertFont: helvetica toSize: -4] pointSize], 12, "convertFont:toSize: of size", -4);
        expectSize([[manager convertFont: helvetica toSize: 7] pointSize], 7, "convertFont:toSize: of size", 7);
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
