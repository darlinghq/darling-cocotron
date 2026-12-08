// Copyright (C) 2026 Lubos Dolezel
//
// The named constant colors are shared instances that live as long as the process. Observed on macOS 10.14.4 and
// 26.7.3: every call answers the same object, and the object is still valid after the autorelease pools it was
// obtained in have drained, with no retain by the application. See the QUIRK comment in
// AppKit/NSColor.subproj/NSColor.m.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    SEL names[] = { @selector(blackColor), @selector(whiteColor), @selector(grayColor), @selector(darkGrayColor),
                    @selector(lightGrayColor), @selector(redColor), @selector(greenColor), @selector(blueColor),
                    @selector(cyanColor), @selector(yellowColor), @selector(magentaColor), @selector(orangeColor),
                    @selector(purpleColor), @selector(brownColor), @selector(clearColor) };
    const int count = sizeof(names) / sizeof(names[0]);
    NSColor *kept[sizeof(names) / sizeof(names[0])];
    NSString *described[sizeof(names) / sizeof(names[0])];
    @autoreleasepool {
        for (int i = 0; i < count; i++) {
            kept[i] = [NSColor performSelector: names[i]];
            described[i] = [[kept[i] description] copy];
            CHECK(kept[i] == [NSColor performSelector: names[i]], NSStringFromSelector(names[i]).UTF8String);
        }
    }
    // churn the autorelease pools and the allocator, then use the objects that were not retained
    for (int i = 0; i < 200; i++) {
        @autoreleasepool {
            (void) [NSColor colorWithCalibratedWhite: i / 200.0 alpha: 1.0];
            (void) [NSColor colorWithCalibratedRed: i / 200.0 green: 0.5 blue: 0.25 alpha: 1.0];
            (void) [[NSString stringWithFormat: @"%d padding to churn the allocator", i] copy];
        }
    }
    for (int i = 0; i < count; i++)
        CHECK([[kept[i] description] isEqualToString: described[i]], "usable after the pool drained");
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
