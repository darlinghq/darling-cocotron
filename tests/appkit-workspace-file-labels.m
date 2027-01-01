// Copyright (C) 2026 Lubos Dolezel
//
// NSWorkspace reports the eight Finder labels, "None" first, each with its color (macOS 26.7.3 black-box observation).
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
        CHECK([[labels firstObject] isEqualToString: @"None"], "no label first");
        CHECK([[labels lastObject] isEqualToString: @"Orange"], "orange last");
        for (NSColor *color in colors)
            CHECK([color isKindOfClass: [NSColor class]] && [color alphaComponent] == 1.0, "an opaque color");
        NSColor *red = [colors objectAtIndex: 6];
        CHECK([red redComponent] > 0.9 && [red greenComponent] < 0.5 && [red blueComponent] < 0.5, "red is label 6");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
