// Copyright (C) 2026 Lubos Dolezel
//
// https://developer.apple.com/documentation/appkit/nsscrubberlayoutattributes
// Defaults observed on macOS 26.1: -init gives alpha 1, zero frame, itemIndex -1;
// +layoutAttributesForItemAtIndex:0 gives alpha 1, zero frame, itemIndex 0. Built without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void) {
    @autoreleasepool {
        Class cls = NSClassFromString(@"NSScrubberLayoutAttributes");
        CHECK(cls != Nil);
        if (cls == Nil) { printf("FAIL\n"); return 1; }

        NSScrubberLayoutAttributes *item = [cls layoutAttributesForItemAtIndex: 0];
        CHECK([item alpha] == 1);
        CHECK(NSEqualRects([item frame], NSZeroRect));
        CHECK([item itemIndex] == 0);

        NSScrubberLayoutAttributes *plain = [[[cls alloc] init] autorelease];
        CHECK([plain alpha] == 1);
        CHECK(NSEqualRects([plain frame], NSZeroRect));
        CHECK([plain itemIndex] == -1);

        [item setItemIndex: 3];
        [item setFrame: NSMakeRect(1, 2, 30, 40)];
        [item setAlpha: 0.5];
        NSScrubberLayoutAttributes *copy = [[item copy] autorelease];
        CHECK(copy != item);
        CHECK([copy isMemberOfClass: cls]);
        CHECK([copy itemIndex] == 3);
        CHECK(NSEqualRects([copy frame], NSMakeRect(1, 2, 30, 40)));
        CHECK([copy alpha] == 0.5);
        CHECK([copy isEqual: item]);
        CHECK([copy hash] == [item hash]);
        [copy setAlpha: 1];
        CHECK(![copy isEqual: item]);
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
