// Copyright (C) 2026 Lubos Dolezel
//
// -[NSBox titleRect] and -borderRect in every title position. The expected values were observed on macOS 10.14.4, where
// this test runs too; newer versions give other values to programs linked against their SDKs.
//
// CFLAGS: -framework AppKit
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(const char *what, int position, NSRect got, NSRect want) {
    if (fabs(got.origin.x - want.origin.x) > 0.5 || fabs(got.origin.y - want.origin.y) > 0.5 ||
        fabs(got.size.width - want.size.width) > 0.5 || fabs(got.size.height - want.size.height) > 0.5) {
        printf("FAIL: %s at position %d is %s, expected %s\n", what, position,
               NSStringFromRect(got).UTF8String, NSStringFromRect(want).UTF8String);
        failures++;
    }
}

static NSBox *boxWith(NSBoxType type, int position, NSString *title, CGFloat size, NSSize boxSize) {
    NSBox *box = [[[NSBox alloc] initWithFrame: NSMakeRect(20, 30, boxSize.width, boxSize.height)] autorelease];
    box.boxType = type;
    box.title = title;
    box.titlePosition = (NSTitlePosition) position;
    if (size > 0)
        box.titleFont = [NSFont systemFontOfSize: size];
    return box;
}

static CGFloat textWidth(NSBox *box) {
    return [box.title sizeWithAttributes: @{NSFontAttributeName: box.titleFont}].width;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        const NSSize size = {210, 90};
        // for each position: the y of the title rect, and the y and height of the border rect
        const CGFloat titleY11[] = {0, 76, 76, 72, 4, 0, 0}, borderY11[] = {0, 0, 0, 0, 0, 7, 15},
                      height11[] = {90, 75, 83, 90, 90, 83, 75};
        const CGFloat titleY9[] = {0, 79, 79, 75, 4, 0, 0}, borderY9[] = {0, 0, 0, 0, 0, 5, 12},
                      height9[] = {90, 78, 85, 90, 90, 85, 78};

        for (int position = NSNoTitle; position <= NSBelowBottom; position++) {
            NSBox *box = boxWith(NSBoxPrimary, position, @"Title", 0, size);
            NSRect title = position == NSNoTitle ? NSZeroRect : NSMakeRect(10, titleY11[position], textWidth(box) + 8, 14);
            expect("titleRect", position, box.titleRect, title);
            expect("borderRect", position, box.borderRect, NSMakeRect(0, borderY11[position], 210, height11[position]));

            box = boxWith(NSBoxPrimary, position, @"Title", 9, size);
            title = position == NSNoTitle ? NSZeroRect : NSMakeRect(10, titleY9[position], textWidth(box) + 8, 11);
            expect("titleRect, 9 points", position, box.titleRect, title);
            expect("borderRect, 9 points", position, box.borderRect, NSMakeRect(0, borderY9[position], 210, height9[position]));

            box = boxWith(NSBoxCustom, position, @"Title", 0, size);
            expect("titleRect of a custom box", position, box.titleRect, NSZeroRect);
            expect("borderRect of a custom box", position, box.borderRect, NSMakeRect(0, 0, 210, 90));
        }

        expect("borderRect, 24 points", NSAboveTop, boxWith(NSBoxPrimary, NSAboveTop, @"Title", 24, size).borderRect,
               NSMakeRect(0, 0, 210, 58));
        expect("borderRect, 24 points", NSBelowBottom, boxWith(NSBoxPrimary, NSBelowBottom, @"Title", 24, size).borderRect,
               NSMakeRect(0, 32, 210, 58));

        NSBox *box = boxWith(NSBoxPrimary, NSAtTop, @"A very long title that is much wider than the box it belongs to", 0, size);
        expect("titleRect of a long title", NSAtTop, box.titleRect, NSMakeRect(10, 76, 210, 14));
        box = boxWith(NSBoxPrimary, NSAtTop, @"", 0, size);
        expect("titleRect of an empty title", NSAtTop, box.titleRect, NSMakeRect(10, 76, 8, 14));
        box = boxWith(NSBoxPrimary, NSAtTop, @"Title", 0, NSMakeSize(20, 10));
        expect("titleRect of a tiny box", NSAtTop, box.titleRect, NSMakeRect(10, 0, 20, 10));
        expect("borderRect of a tiny box", NSAtTop, box.borderRect, NSMakeRect(0, 0, 20, 3));
    }
    printf("%s\n", failures == 0 ? "PASS" : "FAILED");
    return failures != 0;
}
