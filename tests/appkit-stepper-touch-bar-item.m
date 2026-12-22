// Copyright (C) 2026 Lubos Dolezel
//
// https://developer.apple.com/documentation/appkit/nssteppertouchbaritem
// NSStepperTouchBarItem stores minValue/maxValue/increment/value, target/action and a
// null_resettable customizationLabel. Touch Bar rendering is not implemented. Built without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface Target : NSObject
@end
@implementation Target
- (void) go: (id) sender {}
@end

int main(void) {
    @autoreleasepool {
        Class cls = NSClassFromString(@"NSStepperTouchBarItem");
        CHECK(cls != Nil);
        if (cls == Nil) { printf("FAIL\n"); return 1; }
        NSStepperTouchBarItem *item = [cls stepperTouchBarItemWithIdentifier: @"com.example.stepper"
                                                                  formatter: [[[NSNumberFormatter alloc] init] autorelease]];
        CHECK([item isKindOfClass: [NSTouchBarItem class]]);
        CHECK([[item identifier] isEqualToString: @"com.example.stepper"]);
        CHECK([item minValue] == 0.0 && [item maxValue] == 59.0 && [item increment] == 1.0);
        [item setMinValue: -5]; [item setMaxValue: 20]; [item setIncrement: 2.5]; [item setValue: 7];
        CHECK([item minValue] == -5 && [item maxValue] == 20 && [item increment] == 2.5 && [item value] == 7);

        // test_quirk_value_is_clamped (macOS 26.7.3): the value stays inside [min, max]; the minimum wins an inverted range
        [item setValue: -9]; CHECK([item value] == -5);
        [item setValue: 99]; CHECK([item value] == 20);
        [item setMaxValue: 10]; CHECK([item value] == 10);
        [item setMinValue: 15]; CHECK([item value] == 15 && [item maxValue] == 10);
        [item setMinValue: -5]; [item setMaxValue: 20]; [item setValue: 7];

        Target *target = [[[Target alloc] init] autorelease];
        [item setTarget: target];
        [item setAction: @selector(go:)];
        CHECK([item target] == target);
        CHECK([item action] == @selector(go:));

        CHECK([[item customizationLabel] isEqualToString: @""]);
        [item setCustomizationLabel: @"Zoom"];
        CHECK([[item customizationLabel] isEqualToString: @"Zoom"]);
        [item setCustomizationLabel: nil];
        CHECK([[item customizationLabel] isEqualToString: @""]);

        NSStepperTouchBarItem *drawn = [cls stepperTouchBarItemWithIdentifier: @"com.example.drawn"
                                                              drawingHandler: ^(NSRect rect, double value) {}];
        CHECK([[drawn identifier] isEqualToString: @"com.example.drawn"]);
        CHECK([drawn maxValue] == 59.0);
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
