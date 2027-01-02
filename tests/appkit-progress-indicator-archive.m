// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A progress indicator keeps its style, size, range and mode through a keyed archive round trip.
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

static id roundTrip(id object)
{
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: object]];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSProgressIndicator *bar = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(5, 6, 100, 20)] autorelease];
    [bar setMinValue: 2];
    [bar setMaxValue: 12];
    [bar setIndeterminate: NO];
    [bar setDoubleValue: 7];
    NSProgressIndicator *barCopy = roundTrip(bar);
    expect(barCopy != nil && NSEqualRects([barCopy frame], [bar frame]), "the frame is kept");
    expect([barCopy minValue] == 2 && [barCopy maxValue] == 12, "the range is kept");
    expect([barCopy doubleValue] == 7, "the value is kept");
    expect([barCopy style] == NSProgressIndicatorBarStyle && ![barCopy isIndeterminate] &&
           [barCopy controlSize] == NSRegularControlSize && [barCopy isDisplayedWhenStopped],
           "a determinate bar stays one");

    NSProgressIndicator *spinner = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 16, 16)] autorelease];
    [spinner setStyle: NSProgressIndicatorSpinningStyle];
    [spinner setControlSize: NSSmallControlSize];
    [spinner setDisplayedWhenStopped: NO];
    NSProgressIndicator *spinnerCopy = roundTrip(spinner);
    expect([spinnerCopy style] == NSProgressIndicatorSpinningStyle && [spinnerCopy isIndeterminate] &&
           [spinnerCopy controlSize] == NSSmallControlSize && ![spinnerCopy isDisplayedWhenStopped],
           "a small spinner stays one");

    [spinner setControlSize: NSMiniControlSize];
    spinnerCopy = roundTrip(spinner);
    expect([spinnerCopy controlSize] == NSMiniControlSize, "the mini size is kept");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
