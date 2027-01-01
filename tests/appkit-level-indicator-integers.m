// Copyright (C) 2026 Darling contributors
//
// The numbers of tick marks of NSLevelIndicatorCell are NSIntegers: a negative one stays negative. Expected values are what
// macOS 26.7.3 returns for the same calls (black-box observation).
#import <Cocoa/Cocoa.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;

// The calls have the types of the macOS SDK, whatever the header declares.
static NSInteger get(id object, SEL selector)
{
    return ((NSInteger (*)(id, SEL))objc_msgSend)(object, selector);
}

static void set(id object, SEL selector, NSInteger value)
{
    ((void (*)(id, SEL, NSInteger))objc_msgSend)(object, selector, value);
}

static void expect(const char *what, NSInteger got, NSInteger want)
{
    if (got == want)
        return;
    printf("FAIL: %s: got %ld, want %ld\n", what, (long)got, (long)want);
    failures++;
}

int main(void)
{
    @autoreleasepool {
        NSLevelIndicatorCell *cell = [[NSLevelIndicatorCell alloc] init];

        set(cell, @selector(setNumberOfTickMarks:), 7);
        expect("tick marks", get(cell, @selector(numberOfTickMarks)), 7);
        set(cell, @selector(setNumberOfTickMarks:), -1);
        expect("negative tick marks", get(cell, @selector(numberOfTickMarks)), -1);
        set(cell, @selector(setNumberOfMajorTickMarks:), -1);
        expect("negative major tick marks", get(cell, @selector(numberOfMajorTickMarks)), -1);
        [cell release];
    }
    if (!failures)
        printf("PASS appkit-level-indicator-integers\n");
    return failures != 0;
}
