/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSScreen depth: every screen reports one of the window depths AppKit makes available, and its device
// description agrees with that depth (color space and bits per sample). Programs derive the screen's bits
// per pixel from it with NSBitsPerPixelFromDepth. Prints PASS on success. Needs a screen, no windows.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static BOOL isAvailableDepth(NSWindowDepth depth) {
    for (const NSWindowDepth *d = NSAvailableWindowDepths(); *d != 0; d++)
        if (*d == depth)
            return YES;
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSArray<NSScreen *> *screens = [NSScreen screens];
        expect([screens count] > 0, "there is a screen");

        for (NSScreen *screen in screens) {
            NSWindowDepth depth = [screen depth];
            expect(depth != 0, "the depth is set");
            expect(isAvailableDepth(depth), "the depth is one of NSAvailableWindowDepths()");
            expect(NSBitsPerPixelFromDepth(depth) >= 24, "the depth has at least 24 bits per pixel");
            expect(NSNumberOfColorComponents(NSColorSpaceFromDepth(depth)) == 3, "the depth is RGB");

            NSDictionary *description = [screen deviceDescription];
            expect([[description objectForKey: NSDeviceBitsPerSample] integerValue] == NSBitsPerSampleFromDepth(depth),
                   "NSDeviceBitsPerSample matches the depth");
            expect([[description objectForKey: NSDeviceColorSpaceName] isEqual: NSColorSpaceFromDepth(depth)],
                   "NSDeviceColorSpaceName matches the depth");
        }
    }
    if (failures == 0)
        printf("PASS\n");
    return failures == 0 ? 0 : 1;
}
