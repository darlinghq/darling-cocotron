// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Notes sets -[NSScrollView setHasBottomShadow:] from awakeFromNib; AppKit raised an unrecognized selector (handover
// cl-notes-20261210.md nm-41). GUESS: the selector is private and not documented; the value is stored and returned, no shadow is
// drawn, the default is NO. The test checks the default and that YES and NO round-trip on a scroll view.
// Build: clang -framework AppKit appkit-scrollview-bottom-shadow.m (non-ARC; -fobjc-arc also works)
// Not covered: drawing, archiving.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        CHECK(![scrollView hasBottomShadow]);
        [scrollView setHasBottomShadow:YES];
        CHECK([scrollView hasBottomShadow]);
        [scrollView setHasBottomShadow:NO];
        CHECK(![scrollView hasBottomShadow]);
        [scrollView release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
