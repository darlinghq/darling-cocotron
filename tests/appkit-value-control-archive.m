// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// Sliders, steppers and color wells keep their settings through a keyed archive round trip.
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

    NSSlider *slider = [[[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
    [slider setMinValue: 2];
    [slider setMaxValue: 12];
    [slider setDoubleValue: 5];
    [slider setNumberOfTickMarks: 6];
    [slider setAllowsTickMarkValuesOnly: YES];
    NSSlider *sliderCopy = roundTrip(slider);
    expect([sliderCopy minValue] == 2 && [sliderCopy maxValue] == 12 && [sliderCopy doubleValue] == 5,
           "a slider keeps its range and value");
    expect([sliderCopy numberOfTickMarks] == 6 && [sliderCopy allowsTickMarkValuesOnly], "a slider keeps its tick marks");

    NSStepper *stepper = [[[NSStepper alloc] initWithFrame: NSMakeRect(0, 0, 20, 30)] autorelease];
    [stepper setMinValue: 1];
    [stepper setMaxValue: 9];
    [stepper setIncrement: 2];
    [stepper setValueWraps: NO];
    [stepper setAutorepeat: NO];
    [stepper setDoubleValue: 3];
    NSStepper *stepperCopy = roundTrip(stepper);
    expect([stepperCopy minValue] == 1 && [stepperCopy maxValue] == 9 && [stepperCopy doubleValue] == 3 &&
           [stepperCopy increment] == 2 && ![stepperCopy valueWraps] && ![stepperCopy autorepeat],
           "a stepper keeps its settings");

    NSColorWell *well = [[[NSColorWell alloc] initWithFrame: NSMakeRect(0, 0, 40, 30)] autorelease];
    [well setColor: [NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1]];
    [well setBordered: NO];
    [well setEnabled: NO];
    NSColorWell *wellCopy = roundTrip(well);
    expect([[wellCopy color] isEqual: [well color]] && ![wellCopy isBordered] && ![wellCopy isEnabled],
           "a color well keeps its color and state");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
