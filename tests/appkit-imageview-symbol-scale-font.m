// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// A Notes nib sets symbolScale and symbolFont on its image views; NSImageView had neither, so the nib load raised unrecognized selector
// exceptions (handover cl-notes-20261210.md nm-44). GUESS: both names and the NSInteger type are not documented for NSImageView; the
// values are kept and returned, not applied when drawing. The test checks the defaults (0, nil) and that both round-trip, the font as a copy.
// Build: clang -fobjc-arc -framework AppKit appkit-imageview-symbol-scale-font.m
// Not covered: any effect on drawing.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSImageView *imageView = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        CHECK([imageView symbolScale] == 0);
        CHECK([imageView symbolFont] == nil);
        [imageView setSymbolScale:3];
        CHECK([imageView symbolScale] == 3);
        NSFont *font = [NSFont systemFontOfSize:17];
        [imageView setSymbolFont:font];
        CHECK([[imageView symbolFont] isEqual:font]);
        [imageView setSymbolFont:nil];
        CHECK([imageView symbolFont] == nil);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
