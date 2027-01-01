// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// An application's nib sets symbolScale and symbolFont on its image views; NSImageView had neither, so the nib load raised unrecognized selector
// exceptions. Neither name is in the public headers, but macOS 26.7.3 answers both: the scale reads -1 until set, the font reads
// a 13 point font until one is set, and setting a nil font restores that default. The values are kept and returned, not applied
// when drawing. The test checks these defaults and that both round-trip.
// Build: clang -fobjc-arc -framework AppKit appkit-imageview-symbol-scale-font.m
// Not covered: any effect on drawing.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSImageView (SymbolPropertiesUnderTest)
- (NSInteger) symbolScale;
- (void) setSymbolScale: (NSInteger) scale;
- (NSFont *) symbolFont;
- (void) setSymbolFont: (NSFont *) font;
@end

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSImageView *imageView = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        CHECK([imageView symbolScale] == -1);
        CHECK([imageView symbolFont] != nil && [[imageView symbolFont] pointSize] == 13);
        [imageView setSymbolScale:3];
        CHECK([imageView symbolScale] == 3);
        NSFont *font = [NSFont systemFontOfSize:17];
        [imageView setSymbolFont:font];
        CHECK([[imageView symbolFont] isEqual:font]);
        [imageView setSymbolFont:nil];
        CHECK([imageView symbolFont] != nil && [[imageView symbolFont] pointSize] == 13);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
