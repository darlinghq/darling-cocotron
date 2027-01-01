/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// CGContextShowGlyphsAtPositions draws each glyph with its origin at its position in text space, as showing the glyphs
// one at a time at those points does, and leaves the text position and the text matrix as they were. Checked with
// uneven positions, off the baseline, under a sheared and translated text matrix.
//
// CFLAGS: -framework Foundation -framework CoreGraphics -framework CoreText

#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

enum { kWidth = 600, kHeight = 120, kCount = 300 };

static int failures;
static void expect(int ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static CGContextRef newContext(uint8_t *bytes) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(bytes, kWidth, kHeight, 8, kWidth * 4, space,
                                                 kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    return context;
}

int main(void) {
    @autoreleasepool {
        static uint8_t run[kWidth * kHeight * 4], single[kWidth * kHeight * 4];
        CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 14, NULL);
        CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
        CGGlyph glyphs[kCount];
        CGPoint positions[kCount];
        UniChar characters[kCount];
        for (int i = 0; i < kCount; i++) {
            characters[i] = 'A' + i % 26;
            positions[i] = CGPointMake((i % 100) * 5.3 + (i % 3), (i / 100) * 30 + (i % 7));
        }
        CTFontGetGlyphsForCharacters(font, characters, glyphs, kCount);
        const CGAffineTransform matrix = CGAffineTransformMake(1, 0, 0.2, 1, 7, 11);

        for (int pass = 0; pass < 2; pass++) {
            CGContextRef context = newContext(pass ? single : run);
            CGContextSetFont(context, graphicsFont);
            CGContextSetFontSize(context, 14);
            CGContextSetTextMatrix(context, matrix);
            if (pass == 0) {
                CGContextShowGlyphsAtPositions(context, glyphs, positions, kCount);
                expect(CGAffineTransformEqualToTransform(CGContextGetTextMatrix(context), matrix),
                       "the text matrix and text position are left as they were");
            } else {
                for (int i = 0; i < kCount; i++) {
                    CGPoint origin = CGPointApplyAffineTransform(positions[i], matrix);
                    CGContextShowGlyphsAtPoint(context, origin.x, origin.y, &glyphs[i], 1);
                }
            }
            CGContextRelease(context);
        }
        int inked = 0;
        for (size_t i = 3; i < sizeof(run); i += 4)
            inked += run[i] != 0;
        expect(inked > 1000, "the glyphs are drawn");
        expect(memcmp(run, single, sizeof(run)) == 0, "each glyph is where showing it alone at its position puts it");
        CGFontRelease(graphicsFont);
        CFRelease(font);
    }
    puts(failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
