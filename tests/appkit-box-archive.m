// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A box keeps its type, border, title position, margins and custom look through a keyed archive round trip.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSBox *box = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease];
    [box setBoxType: NSBoxCustom];
    [box setBorderType: NSLineBorder];
    [box setTitlePosition: NSBelowTop];
    [box setContentViewMargins: NSMakeSize(7, 9)];
    [box setTransparent: YES];
    [box setBorderWidth: 3];
    [box setCornerRadius: 4];
    [box setFillColor: [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1]];

    NSBox *copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: box]];
    expect([copy boxType] == NSBoxCustom && [copy borderType] == NSLineBorder, "the box and border types are kept");
    expect([copy titlePosition] == NSBelowTop, "the title position is kept");
    expect(NSEqualSizes([copy contentViewMargins], NSMakeSize(7, 9)) && [copy isTransparent],
           "the margins and transparency are kept");
    expect([copy borderWidth] == 3 && [copy cornerRadius] == 4 && [[copy fillColor] isEqual: [box fillColor]],
           "the custom look is kept");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
