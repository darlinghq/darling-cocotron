/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// +[NSSlider sliderWithValue:minValue:maxValue:target:action:] (macOS 10.12) makes a continuous horizontal
// slider with the given range, value, target and action. GoPro Player's export options view builds its quality
// slider with it while its nib is being decoded; the missing class method raised there, the nib decoder
// swallowed the exception, and the view never loaded.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

@interface SliderTarget : NSObject
- (void) moved: (id) sender;
@end
@implementation SliderTarget
- (void) moved: (id) sender {}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        SliderTarget *target = [[SliderTarget alloc] init];
        NSSlider *slider = nil;
        @try {
            slider = [NSSlider sliderWithValue: 25 minValue: 10 maxValue: 100 target: target action: @selector(moved:)];
        } @catch (NSException *exception) {
            fprintf(stderr, "FAIL: sliderWithValue:minValue:maxValue:target:action: raised %s: %s\n",
                    [[exception name] UTF8String], [[exception reason] UTF8String]);
            failures++;
        }
        if (slider != nil) {
            expect([slider isKindOfClass: [NSSlider class]], "the result is an NSSlider");
            expect([slider minValue] == 10 && [slider maxValue] == 100, "the range is the one passed");
            expect([slider doubleValue] == 25, "the value is the one passed");
            expect([slider target] == target && [slider action] == @selector(moved:), "target and action are set");
            expect([slider isContinuous], "the slider is continuous");
            expect(![slider isVertical], "the slider is horizontal");
            expect(NSWidth([slider frame]) > 0 && NSHeight([slider frame]) > 0, "the slider has a usable frame");
        }
        [target release];
    }
    printf("slider convenience constructor: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
