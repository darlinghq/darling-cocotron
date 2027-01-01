/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSTextFieldCell drawingRectForBounds:] of a square bezel and of a line border, measured on macOS 10.14.4:
 * a field of its natural height holds a whole line of its font.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void checkInterior(BOOL bezeled, NSControlSize size, CGFloat points, CGFloat height, NSRect expected) {
    NSTextFieldCell *cell = [[NSTextFieldCell alloc] initTextCell: @"Hg"];
    [cell setControlSize: size];
    [cell setFont: [NSFont systemFontOfSize: points]];
    [cell setScrollable: YES];
    if (bezeled) {
        [cell setBezeled: YES];
        [cell setBezelStyle: NSTextFieldSquareBezel];
    } else {
        [cell setBordered: YES];
    }
    NSRect rect = [cell drawingRectForBounds: NSMakeRect(0, 0, 100, height)];
    if (!NSEqualRects(rect, expected)) {
        fprintf(stderr, "FAIL %s, %g pt, height %g: {%g, %g, %g, %g}\n", bezeled ? "bezel" : "border",
                (double) points, (double) height, rect.origin.x, rect.origin.y, rect.size.width, rect.size.height);
        failures++;
    }
    [cell release];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    // the natural heights of the three control sizes, and a taller frame
    checkInterior(YES, NSRegularControlSize, 13, 22, NSMakeRect(2, 2, 96, 17));
    checkInterior(YES, NSRegularControlSize, 13, 30, NSMakeRect(2, 2, 96, 25));
    checkInterior(YES, NSSmallControlSize, 11, 19, NSMakeRect(2, 2, 96, 14));
    checkInterior(YES, NSMiniControlSize, 9, 15, NSMakeRect(2, 2, 96, 11));
    checkInterior(YES, NSRegularControlSize, 17, 25, NSMakeRect(2, 2, 96, 20));
    checkInterior(NO, NSRegularControlSize, 13, 20, NSMakeRect(1, 1, 98, 18));
    checkInterior(NO, NSSmallControlSize, 11, 18, NSMakeRect(1, 1, 98, 16));
    checkInterior(NO, NSMiniControlSize, 9, 15, NSMakeRect(1, 1, 98, 13));

    // a square bezel field of its natural height holds a line of its font
    const CGFloat points[] = { 13, 11, 9 };
    NSLayoutManager *manager = [[NSLayoutManager alloc] init];
    for (int i = 0; i < 3; i++) {
        NSTextFieldCell *cell = [[NSTextFieldCell alloc] initTextCell: @"Hg"];
        [cell setFont: [NSFont systemFontOfSize: points[i]]];
        [cell setBezeled: YES];
        [cell setBezelStyle: NSTextFieldSquareBezel];
        [cell setScrollable: YES];
        CGFloat height = [cell cellSize].height;
        CGFloat room = [cell drawingRectForBounds: NSMakeRect(0, 0, 100, height)].size.height;
        CGFloat line = [manager defaultLineHeightForFont: [cell font]];
        if (room < line) {
            fprintf(stderr, "FAIL %g pt: a field %g high has %g for a line of %g\n", (double) points[i],
                    (double) height, (double) room, (double) line);
            failures++;
        }
        [cell release];
    }
    [manager release];

    printf("%s\n", failures ? "FAIL" : "PASS");
    [pool release];
    return failures != 0;
}
