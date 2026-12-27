// Copyright (C) 2026 Lubos Dolezel
//
// NSWorkspace reports the eight Finder labels, first the one for no label, each with its color (the order and the
// colors are a macOS 26.7.3 black-box observation). The names are Darling's own wording, so the test only checks
// which color they name.
// Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSArray *labels = [[NSWorkspace sharedWorkspace] fileLabels];
        NSArray *colors = [[NSWorkspace sharedWorkspace] fileLabelColors];

        CHECK([labels count] == 8, "eight labels");
        CHECK([colors count] == 8, "eight colors");
        CHECK([[NSSet setWithArray: labels] count] == 8, "eight different names");
        for (NSString *name in labels)
            CHECK([name length] != 0, "a name for every label");
        NSArray *words = [@"gray green purple blue yellow red orange" componentsSeparatedByString: @" "];
        for (NSUInteger i = 0; i < [words count] && i + 1 < [labels count]; i++)
            CHECK([[labels objectAtIndex: i + 1] rangeOfString: [words objectAtIndex: i]
                                                       options: NSCaseInsensitiveSearch].location != NSNotFound,
                  "names 1 to 7 are gray, green, purple, blue, yellow, red and orange");
        for (NSColor *color in colors)
            CHECK([color isKindOfClass: [NSColor class]] && [color alphaComponent] == 1.0, "an opaque color");
        NSColor *red = [colors objectAtIndex: 6];
        CHECK([red redComponent] > 0.9 && [red greenComponent] < 0.5 && [red blueComponent] < 0.5, "red is label 6");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
