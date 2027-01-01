// Copyright (C) 2026 Lubos Dolezel
//
// NSImageView keeps the preferred dynamic range: the constrained high range until set (the class default), and the set
// value afterwards (values of macOS 26.7.3, black-box observation). Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CHECK(NSImageDynamicRangeUnspecified == -1 && NSImageDynamicRangeStandard == 0 &&
                  NSImageDynamicRangeConstrainedHigh == 1 && NSImageDynamicRangeHigh == 2,
              "the values of the ranges");
        CHECK([NSImageView defaultPreferredImageDynamicRange] == NSImageDynamicRangeConstrainedHigh, "class default");

        NSImageView *view = [[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        CHECK([view preferredImageDynamicRange] == NSImageDynamicRangeConstrainedHigh, "a new view");
        CHECK([view imageDynamicRange] == NSImageDynamicRangeStandard, "what a view without an image shows");
        [view setPreferredImageDynamicRange: NSImageDynamicRangeHigh];
        CHECK([view preferredImageDynamicRange] == NSImageDynamicRangeHigh, "the set range");
        [view setPreferredImageDynamicRange: NSImageDynamicRangeUnspecified];
        CHECK([view preferredImageDynamicRange] == NSImageDynamicRangeUnspecified, "unspecified");
        [view release];

        [NSImageView setDefaultPreferredImageDynamicRange: NSImageDynamicRangeHigh];
        view = [[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        CHECK([view preferredImageDynamicRange] == NSImageDynamicRangeHigh, "a new view takes the class default");
        [view release];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
