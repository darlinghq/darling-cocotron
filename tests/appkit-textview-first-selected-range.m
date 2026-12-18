// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// NSTextView -firstSelectedRange (macOS 10.7, NSTextFinderClient): the first of the selected ranges, which is what -selectedRange
// answers too. Clients that forward the finder's calls to their text view (an application does) fail with an unrecognized selector without it.
// The test checks that a text view answers it, for one range, for two ranges (the lower one is answered) and for an empty text.
// Build: clang -fobjc-arc -framework AppKit appkit-textview-first-selected-range.m
// Not covered: selection granularity, a text view in a window.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        CHECK([view respondsToSelector:@selector(firstSelectedRange)]);
        CHECK(NSEqualRanges([view firstSelectedRange], NSMakeRange(0, 0)));

        [view setString:@"one two three four"];
        [view setSelectedRange:NSMakeRange(4, 3)];
        CHECK(NSEqualRanges([view firstSelectedRange], NSMakeRange(4, 3)));

        [view setSelectedRanges:@[[NSValue valueWithRange:NSMakeRange(0, 3)], [NSValue valueWithRange:NSMakeRange(8, 5)]]];
        CHECK(NSEqualRanges([view firstSelectedRange], NSMakeRange(0, 3)));
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
