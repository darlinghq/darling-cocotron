/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSScreen depth: every screen reports one of the window depths AppKit makes available, and its device
// description agrees with that depth (color space and bits per sample). Programs derive the screen's bits
// per pixel from it with NSBitsPerPixelFromDepth. -supportedWindowDepths lists the depths a window on the screen
// can have, and a window's depth limit is one of them. The expected results were observed on macOS 10.14.4
// (x86_64, i386). Prints PASS on success. Needs a screen; no window is shown for long.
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

static BOOL contains(const NSWindowDepth *depths, NSWindowDepth depth) {
    for (; depths != NULL && *depths != 0; depths++)
        if (*depths == depth)
            return YES;
    return NO;
}

static NSWindow *makeWindow(BOOL defer) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: defer];
    [window setReleasedWhenClosed: NO];
    return [window autorelease];
}

static void checkDepthLimits(void) {
    NSWindowDepth screen = [[NSScreen mainScreen] depth];
    expect([NSWindow defaultDepthLimit] == NSWindowDepthTwentyfourBitRGB, "the default depth limit is 24 bit RGB");

    NSWindow *window = makeWindow(NO);
    expect([window hasDynamicDepthLimit], "the depth limit is dynamic at first");
    expect([window canStoreColor], "a window can store color");
    expect([window depthLimit] == screen, "a window with a device has its screen's depth");
    [window setDepthLimit: NSWindowDepthSixtyfourBitRGB];
    expect([window depthLimit] == NSWindowDepthSixtyfourBitRGB && [window hasDynamicDepthLimit], "a limit that was set");
    [window setDynamicDepthLimit: NO];
    expect([window depthLimit] == 0 && ![window hasDynamicDepthLimit], "no limit once it is not dynamic");
    [window setDepthLimit: NSWindowDepthSixtyfourBitRGB];
    expect([window depthLimit] == NSWindowDepthSixtyfourBitRGB, "a limit on a window that is not dynamic");
    [window setDynamicDepthLimit: YES];
    expect([window depthLimit] == screen, "dynamic again, the screen's depth");
    [window setDepthLimit: (NSWindowDepth) 0x123];
    expect([window depthLimit] == 0, "an unknown depth leaves no limit");

    window = makeWindow(YES);
    expect([window depthLimit] == 0, "a deferred window has no limit");
    [window setDepthLimit: NSWindowDepthSixtyfourBitRGB];
    [window orderFront: nil];
    expect([window depthLimit] == screen, "its device gives a dynamic window the screen's depth");
    [window orderOut: nil];

    window = makeWindow(YES);
    [window setDynamicDepthLimit: NO];
    [window orderFront: nil];
    expect([window depthLimit] == 0, "but none to a window that is not dynamic");
    [window orderOut: nil];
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

            const NSWindowDepth *supported = [screen supportedWindowDepths];
            expect(supported != NULL && contains(supported, depth), "the depth is supported");
            expect(contains(supported, NSWindowDepthSixtyfourBitRGB) &&
                           contains(supported, NSWindowDepthOnehundredtwentyeightBitRGB) &&
                           contains(supported, (NSWindowDepth) 0x108) && contains(supported, (NSWindowDepth) 0x204),
                   "the gray and the RGB depths are supported");
            for (const NSWindowDepth *d = supported; supported != NULL && *d != 0; d++)
                expect(isAvailableDepth(*d), "a supported depth is an available one");

            BOOL exact = NO;
            expect(NSBestDepth(NSColorSpaceFromDepth(depth), NSBitsPerSampleFromDepth(depth),
                               NSBitsPerPixelFromDepth(depth), NO, &exact) == depth && exact,
                   "NSBestDepth gives the screen's depth for its properties");
        }
        checkDepthLimits();
    }
    if (failures == 0)
        printf("PASS\n");
    return failures == 0 ? 0 : 1;
}
