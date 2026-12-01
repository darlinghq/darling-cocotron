// A stepper and a level indicator are the same size whatever their value, so setting the value must not
// invalidate the intrinsic size, and with it the layout of the window. A text field's size does depend on its text,
// and still invalidates. (An application that sets such a control many times a second, a level meter for one, would
// otherwise have the constraints of the whole window solved again for every change.)
//
// The premise is checked on every build: the intrinsic size does not change with the value. What Darling does about
// invalidation is its own choice and is checked under DARLING.
//
// Build: clang -DDARLING=1 -fobjc-arc -framework AppKit appkit-control-value-keeps-layout.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int invalidations;

@interface CountingStepper : NSStepper
@end
@implementation CountingStepper
- (void)invalidateIntrinsicContentSize { invalidations++; [super invalidateIntrinsicContentSize]; }
@end

@interface CountingLevelIndicator : NSLevelIndicator
@end
@implementation CountingLevelIndicator
- (void)invalidateIntrinsicContentSize { invalidations++; [super invalidateIntrinsicContentSize]; }
@end

@interface CountingField : NSTextField
@end
@implementation CountingField
- (void)invalidateIntrinsicContentSize { invalidations++; [super invalidateIntrinsicContentSize]; }
@end

// Subclasses that work out their own size, which may use the value.
@interface ValueSizedStepper : CountingStepper
@end
@implementation ValueSizedStepper
- (NSSize)intrinsicContentSize { return NSMakeSize(19 + [self doubleValue], 27); }
@end

static void setValues(NSControl *control)
{
    for (int i = 1; i <= 20; i++) {
        [control setDoubleValue:i % 5];
        [control setFloatValue:i % 4 + 0.5f];
        [control setIntValue:i % 3];
        [control setIntegerValue:i % 2];
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        // Steppers of the three control sizes.
        for (int size = 0; size < 3; size++) {
            CountingStepper *stepper = [[CountingStepper alloc] initWithFrame:NSMakeRect(0, 0, 19, 27)];
            [[stepper cell] setControlSize:(NSControlSize[]){NSControlSizeRegular, NSControlSizeSmall, NSControlSizeMini}[size]];
            [stepper setMinValue:0];
            [stepper setMaxValue:100];
            NSSize before = [stepper intrinsicContentSize];
            [stepper setDoubleValue:0];
            invalidations = 0;
            setValues(stepper);
            CHECK(NSEqualSizes(before, [stepper intrinsicContentSize]));
#ifdef DARLING
            CHECK(invalidations == 0);
#endif
        }

        // Level indicators of every style, whose size follows the style and the range, not the value.
        NSLevelIndicatorStyle styles[] = {NSLevelIndicatorStyleRelevancy, NSLevelIndicatorStyleContinuousCapacity,
                                          NSLevelIndicatorStyleDiscreteCapacity, NSLevelIndicatorStyleRating};
        for (int i = 0; i < 4; i++) {
            CountingLevelIndicator *level = [[CountingLevelIndicator alloc] initWithFrame:NSMakeRect(0, 0, 100, 18)];
            [level setLevelIndicatorStyle:styles[i]];
            [level setMinValue:0];
            [level setMaxValue:5];
            [level setDoubleValue:0];
            NSSize before = [level intrinsicContentSize];
            invalidations = 0;
            setValues(level);
            CHECK(NSEqualSizes(before, [level intrinsicContentSize]));
#ifdef DARLING
            CHECK(invalidations == 0);
#endif
        }

#ifdef DARLING
        // Darling's own choice: a control whose class or cell works out its own size may use the value, so it still invalidates.
        ValueSizedStepper *sized = [[ValueSizedStepper alloc] initWithFrame:NSMakeRect(0, 0, 19, 27)];
        invalidations = 0;
        [sized setDoubleValue:10];
        CHECK(invalidations == 1);
#endif

        // A text field's size follows its text.
        CountingField *field = [[CountingField alloc] initWithFrame:NSMakeRect(0, 0, 200, 20)];
        [field setStringValue:@"0:01"];
        invalidations = 0;
        [field setStringValue:@"a much longer text"];
        CHECK(invalidations >= 1);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
