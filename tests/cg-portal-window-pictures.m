// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// CGWindowListCreateImage() through a ScreenCast portal gives the windows' own part of the display that they are on, and no
// picture when that display was not shared. The arguments are the colours (RRGGBB) of the displays' pictures or "none", the
// main display first, the other one is on its left. tests/coregraphics-portal-displays/run.py runs it, cases both, main, other
// and scaled. Exits 0 when all is as expected.
//
// Build with darling-skills guest-cc.sh:
//   guest-cc.sh -o cg-portal-window-pictures cg-portal-window-pictures.m -framework Cocoa -framework CoreGraphics

#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

// The windows are 200 points wide and high. The picture has one colour in its left half and one in its right half.
static void picture(const char *what, CGRect rect, BOOL shared, uint32_t left, uint32_t right) {
    CGImageRef image = CGWindowListCreateImage(rect, kCGWindowListOptionOnScreenOnly, kCGNullWindowID, kCGWindowImageDefault);
    size_t width = 0, height = 0, wrong = 0;
    if (image != NULL) {
        CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
        const uint8_t *pixels = CFDataGetBytePtr(data);
        width = CGImageGetWidth(image);
        height = CGImageGetHeight(image);
        for (size_t y = 0; y < height; y++)
            for (size_t x = 0; x < width; x++)
                wrong += (((const uint32_t *) (pixels + y * CGImageGetBytesPerRow(image)))[x] & 0xffffff) !=
                    (x < width / 2 ? left : right);
        CFRelease(data);
        CGImageRelease(image);
    }
    BOOL good = shared ? width == 200 && height == 200 && wrong == 0 : image == NULL;
    printf("%s: %s: %s, %zu x %zu, %zu wrong pixels\n", good ? "PASS" : "FAIL", what, image ? "a picture" : "none", width, height,
        wrong);
    failures += !good;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        if (argc != 3) {
            printf("usage: %s MAIN OTHER\n", argv[0]);
            return 2;
        }
        BOOL mainShared = strcmp(argv[1], "none") != 0, otherShared = strcmp(argv[2], "none") != 0;
        uint32_t mainColour = strtoul(argv[1], NULL, 16), otherColour = strtoul(argv[2], NULL, 16);
        // The upper left quarter of each display's picture is black.
        CGRect coloured = CGRectMake(100, 500, 200, 200), black = CGRectMake(100, 100, 200, 200),
            across = CGRectMake(-100, 500, 200, 200), windows[] = {coloured, black, across};
        [NSApplication sharedApplication];
        CGFloat height = CGDisplayBounds(CGMainDisplayID()).size.height;
        for (int i = 0; i < 3; i++) {
            NSRect frame = NSMakeRect(windows[i].origin.x, height - CGRectGetMaxY(windows[i]), 200, 200);
            [[[NSWindow alloc] initWithContentRect: frame styleMask: NSWindowStyleMaskBorderless
                                           backing: NSBackingStoreBuffered defer: NO] orderFrontRegardless];
        }
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 1];
        while ([end timeIntervalSinceNow] > 0)
            @autoreleasepool {
                NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode
                                                      dequeue: YES];
                if (event)
                    [NSApp sendEvent: event];
            }
        picture("a window in the coloured part", coloured, mainShared, mainColour, mainColour);
        picture("a window in the black part", black, mainShared, 0, 0);
        picture("a window on both displays", across, mainShared && otherShared, otherColour, mainColour);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
