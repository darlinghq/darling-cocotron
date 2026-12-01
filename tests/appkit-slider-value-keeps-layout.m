// A slider's intrinsic size does not depend on its value, so setting the value must not invalidate the
// intrinsic size, and with it the layout of the window: an application that moves a scrubber with its
// playback position (GoPro Player does, many times a second) would otherwise have the constraints of the
// whole window solved again for every tick. A text field's size does depend on its text, and still
// invalidates.
//
// Build: clang -fobjc-arc -framework AppKit appkit-slider-value-keeps-layout.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int sliderInvalidations, fieldInvalidations;

@interface CountingSlider : NSSlider
@end
@implementation CountingSlider
- (void)invalidateIntrinsicContentSize {
    sliderInvalidations++;
    [super invalidateIntrinsicContentSize];
}
@end

// A subclass that works out its own size, which may use the value.
static int valueSizedInvalidations;
@interface ValueSizedSlider : NSSlider
@end
@implementation ValueSizedSlider
- (NSSize)intrinsicContentSize {
    return NSMakeSize(100 + [self doubleValue], NSViewNoIntrinsicMetric);
}
- (void)invalidateIntrinsicContentSize {
    valueSizedInvalidations++;
    [super invalidateIntrinsicContentSize];
}
@end

@interface CountingField : NSTextField
@end
@implementation CountingField
- (void)invalidateIntrinsicContentSize {
    fieldInvalidations++;
    [super invalidateIntrinsicContentSize];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        CountingSlider *slider = [[CountingSlider alloc] initWithFrame:NSMakeRect(0, 0, 200, 20)];
        [slider setMinValue:0];
        [slider setMaxValue:100];
        NSSize before = [slider intrinsicContentSize];
        sliderInvalidations = 0;
        for (int i = 1; i <= 50; i++) {
            [slider setDoubleValue:i];
            [slider setFloatValue:i + 0.5f];
            [slider setIntegerValue:i];
        }
        CHECK([slider doubleValue] == 50);
        CHECK(sliderInvalidations == 0);
        NSSize after = [slider intrinsicContentSize];
        CHECK(NSEqualSizes(before, after));

        ValueSizedSlider *sized = [[ValueSizedSlider alloc] initWithFrame:NSMakeRect(0, 0, 200, 20)];
        [sized setMinValue:0];
        [sized setMaxValue:100];
        valueSizedInvalidations = 0;
        [sized setDoubleValue:10];
        CHECK(valueSizedInvalidations >= 1);

        CountingField *field = [[CountingField alloc] initWithFrame:NSMakeRect(0, 0, 200, 20)];
        [field setStringValue:@"0:01"];
        fieldInvalidations = 0;
        [field setStringValue:@"0:01"];
        CHECK(fieldInvalidations == 0);
        [field setStringValue:@"a much longer text"];
        CHECK(fieldInvalidations >= 1);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
