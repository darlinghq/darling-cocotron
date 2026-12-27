// Copyright (C) 2026 Darling contributors
//
// -[NSProgressIndicator intrinsicContentSize] (QUIRK, black-box observation on macOS 26.7.3, where this test passes):
// a layout that asks the view for its size gives a bar a height and a spinning indicator both dimensions.
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    static const struct { NSControlSize size; CGFloat bar, spinner, pie; } sizes[] = {
        {NSControlSizeRegular, 20, 32, 32},
        {NSControlSizeSmall, 12, 16, 16},
        {NSControlSizeMini, 12, 10, 16},
        {NSControlSizeLarge, 20, 32, 32},
    };
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        // One indicator for all: a change of a property changes the size.
        NSProgressIndicator *indicator = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 40)] autorelease];
        for (int i = 0; i < 4; i++) {
            for (int indeterminate = 0; indeterminate < 2; indeterminate++) {
                [indicator setControlSize: sizes[i].size];
                [indicator setIndeterminate: indeterminate];
                [indicator setStyle: NSProgressIndicatorStyleBar];
                NSSize bar = [indicator intrinsicContentSize];
                [indicator setStyle: NSProgressIndicatorStyleSpinning];
                NSSize circle = [indicator intrinsicContentSize];
                CGFloat side = indeterminate ? sizes[i].spinner : sizes[i].pie;
                if (bar.width != NSViewNoIntrinsicMetric || bar.height != sizes[i].bar || circle.width != side || circle.height != side) {
                    fprintf(stderr, "FAIL: control size %d indeterminate %d: bar %g x %g, circle %g x %g\n", (int) sizes[i].size,
                            indeterminate, bar.width, bar.height, circle.width, circle.height);
                    failures++;
                }
            }
        }
    }
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}
