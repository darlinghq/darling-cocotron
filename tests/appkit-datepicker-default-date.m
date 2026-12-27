// Copyright (C) 2026 Lubos Dolezel
//
// A new NSDatePicker or NSDatePickerCell has a date: -dateValue is declared nonnull. Observed on macOS 26.7.3
// (x86_64): it is the reference date for -initWithFrame:, -init and -initTextCell:.
// Build: clang -fobjc-arc -framework AppKit appkit-datepicker-default-date.m
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        int failures = 0;
        NSDate *reference = [NSDate dateWithTimeIntervalSinceReferenceDate: 0];
        NSDatePicker *picker = [[NSDatePicker alloc] initWithFrame: NSZeroRect];
        NSDatePickerCell *cell = [[NSDatePickerCell alloc] init];
        NSDatePickerCell *textCell = [[NSDatePickerCell alloc] initTextCell: @""];
        NSDate *values[] = { picker.dateValue, cell.dateValue, textCell.dateValue };
        for (int i = 0; i < 3; i++) {
            if (![values[i] isEqual: reference]) {
                fprintf(stderr, "FAIL: case %d: %s\n", i, values[i].description.UTF8String ?: "(nil)");
                failures++;
            }
        }
        if (failures == 0)
            puts("PASS: appkit-datepicker-default-date");
        return failures != 0;
    }
}
