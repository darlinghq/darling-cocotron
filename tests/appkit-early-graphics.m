/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(condition, description) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL: %s\n", description); \
        failures++; \
    } \
} while (0)

int main(void)
{
    @autoreleasepool {
        CHECK(NSReadPixel(NSZeroPoint) == nil,
              "NSReadPixel returns nil without a graphics context");

        NSInteger virtualMemory = 1;
        NSInteger backingMemory = 1;
        NSString *dump = @"unchanged";
        CHECK(NSGetWindowServerMemory(0, &virtualMemory, &backingMemory, &dump) == -1,
              "window-server memory reports a missing display context");
        CHECK(virtualMemory == 0 && backingMemory == 0,
              "window-server memory outputs are empty");
        CHECK([dump isEqualToString:@"unchanged"],
              "the dump output is untouched on failure");

        NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc]
                initWithBitmapDataPlanes:NULL pixelsWide:2 pixelsHigh:2
                bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0
                bitsPerPixel:0] autorelease];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:
                [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap]];
        [[NSColor redColor] setFill];
        NSRectFill(NSMakeRect(0, 0, 2, 2));
        NSColor *pixel = [NSReadPixel(NSMakePoint(0.2, 0.2))
                colorUsingColorSpaceName:NSDeviceRGBColorSpace];
        [NSGraphicsContext restoreGraphicsState];
        CHECK(pixel != nil && [pixel redComponent] > 0.9 &&
              [pixel greenComponent] < 0.1 && [pixel blueComponent] < 0.1,
              "NSReadPixel samples the nearest pixel");

        NSInteger count = -1;
        NSInteger list = -1;
        NSCountWindowsForContext(NSIntegerMax, &count);
        NSWindowListForContext(NSIntegerMax, 1, &list);
        CHECK(count == 0 && list == -1,
              "an unknown context has no windows");
    }

    if (failures == 0)
        puts("PASS: early graphics functions");
    return failures != 0;
}
