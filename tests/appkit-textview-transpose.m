// Copyright (C) 2026 Darling Team
//
// -[NSTextView transpose:], the command of Control-T: which characters it exchanges, and the insertion point after it.
// clang -framework AppKit tests/appkit-textview-transpose.m
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        struct { NSString *text; NSRange selection; BOOL readOnly; NSString *result; NSUInteger caret; } cases[] = {
            {@"abcd", {0, 0}, NO, @"abcd", 0},
            {@"abcd", {1, 0}, NO, @"bacd", 2},
            {@"abcd", {2, 0}, NO, @"acbd", 3},
            {@"abcd", {4, 0}, NO, @"abdc", 4},
            {@"abcd", {1, 2}, NO, @"abcd", 1},
            {@"abcd", {2, 0}, YES, @"abcd", 2},
            {@"a", {1, 0}, NO, @"a", 1},
            {@"", {0, 0}, NO, @"", 0},
            // a line end
            {@"ab\ncd", {2, 0}, NO, @"ba\ncd", 2},
            {@"a\nbc", {1, 0}, NO, @"a\nbc", 1},
            {@"a\nbc", {2, 0}, NO, @"ab\nc", 3},
            {@"ab\n", {3, 0}, NO, @"a\nb", 3},
            // characters of more than one unit
            {@"x\U0001F600y", {1, 0}, NO, @"\U0001F600xy", 3},
            {@"x\U0001F600y", {3, 0}, NO, @"xy\U0001F600", 4},
            {@"x\U0001F600y", {4, 0}, NO, @"xy\U0001F600", 4},
            {@"ae\u0301b", {1, 0}, NO, @"e\u0301ab", 3},
            {@"ae\u0301b", {3, 0}, NO, @"abe\u0301", 4},
        };
        for (int i = 0; i < (int) (sizeof(cases) / sizeof(cases[0])); i++) {
            NSTextView *view = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
            [view setString: cases[i].text];
            [view setEditable: !cases[i].readOnly];
            [view setSelectedRange: cases[i].selection];
            [view transpose: nil];
            if (![[view string] isEqual: cases[i].result] || [view selectedRange].location != cases[i].caret ||
                [view selectedRange].length != cases[i].selection.length) {
                printf("FAIL case %d\n", i);
                failures++;
            }
        }
    }
    printf(failures ? "FAIL %d\n" : "PASS\n", failures);
    return failures != 0;
}
