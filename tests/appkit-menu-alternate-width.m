// SPDX-License-Identifier: MIT
// Copyright (C) 2027 Lubos Dolezel
//
// A menu has room for the titles of its alternate items before a modifier key shows them: it is as wide as the same menu
// with the alternate in a row of its own (measured on macOS 27.3). A hidden alternate takes no room.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static CGFloat width(BOOL withLong, BOOL alternate, BOOL hidden) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Edit"] autorelease];
    [menu addItemWithTitle: @"Copy" action: @selector(copy:) keyEquivalent: @"c"];
    if (withLong) {
        NSMenuItem *item = [menu addItemWithTitle: @"Copy the chosen item with a long name as text"
                                           action: @selector(copy:)
                                    keyEquivalent: @"c"];
        [item setKeyEquivalentModifierMask: NSEventModifierFlagCommand | NSEventModifierFlagOption];
        [item setAlternate: alternate];
        [item setHidden: hidden];
    }
    [menu addItemWithTitle: @"Select All" action: @selector(selectAll:) keyEquivalent: @"a"];
    return [menu size].width;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    CGFloat plain = width(NO, NO, NO), row = width(YES, NO, NO), alternate = width(YES, YES, NO), hidden = width(YES, YES, YES);
    BOOL good = row > plain + 50 && fabs(alternate - row) < 0.5 && fabs(hidden - plain) < 0.5;

    if (good)
        printf("PASS appkit-menu-alternate-width\n");
    else
        fprintf(stderr, "FAIL: widths: without %g, in a row %g, as an alternate %g, hidden %g\n", plain, row, alternate, hidden);
    [pool drain];
    return !good;
}
