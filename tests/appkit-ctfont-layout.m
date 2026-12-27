// CFLAGS: -framework AppKit -framework CoreText -Wl,-sdk_version,11.0
// Copyright (C) 2026 Lubos Dolezel
//
// A CTFont is toll-free bridged with NSFont: as the NSFontAttributeName of a string it is measured like the NSFont of
// the system font, with and without a height limit. Passes on macOS 26.7.3. Build for macOS 10.8 or later: with screen
// fonts the NSFont is taken either way.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

static int failures;

static NSRect bounds(NSString *string, id font, CGFloat width, CGFloat height) {
    return [string boundingRectWithSize: NSMakeSize(width, height) options: NSStringDrawingUsesLineFragmentOrigin
            attributes: @{ NSFontAttributeName: font }];
}

int main(void) {
    @autoreleasepool {
        NSString *string = @"A fairly long line of text that does not fit in three hundred points and so has to be "
                @"wrapped onto more lines than one, and then goes on for a good while longer";
        for (NSNumber *size in @[ @11, @13 ]) {
            NSFont *font = [NSFont systemFontOfSize: [size doubleValue]];
            CTFontRef ctFont = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, [size doubleValue], NULL);
            CGFloat heights[] = { 1000, 40 }, widths[] = { 300, 150 };
            for (int i = 0; i < 4; i++) {
                NSRect expected = bounds(string, font, widths[i / 2], heights[i % 2]);
                NSRect got = bounds(string, (id) ctFont, widths[i / 2], heights[i % 2]);
                if (fabs(expected.size.width - got.size.width) > 0.01 || fabs(expected.size.height - got.size.height) > 0.01) {
                    printf("FAIL size %g in %g x %g: NSFont %g x %g, CTFont %g x %g\n", [size doubleValue], widths[i / 2],
                           heights[i % 2], expected.size.width, expected.size.height, got.size.width, got.size.height);
                    failures++;
                }
            }
            CFRelease(ctFont);
        }
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures ? 1 : 0;
}
