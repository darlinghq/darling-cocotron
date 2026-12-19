/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// CTLineGetStringIndexForPosition on a line that stands for no characters returns
// kCFNotFound (-1) for any position, also for a line cut from a typesetter and for a
// truncated empty line; a line with characters keeps answering with an index, 0 left of
// the first glyph and the length of the string range past the last one. NULL gives
// kCFNotFound. Observed on macOS 26.7.3 and 10.14.4. No display needed. No ARC.
#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;

static void expectIndex(CTLineRef line, CGFloat x, CFIndex expected, const char *what) {
    CFIndex got = CTLineGetStringIndexForPosition(line, CGPointMake(x, 3));
    BOOL ok = got == expected;
    printf("%s %s at x=%g: %ld, expected %ld\n", ok ? "PASS" : "FAIL", what, x, (long) got, (long) expected);
    failures += !ok;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSDictionary *attributes = @{(id) kCTFontAttributeName: (id) font};
        CGFloat positions[] = {-50, 0, 0.5, 100};

        CFAttributedStringRef empty = CFAttributedStringCreate(NULL, CFSTR(""), (CFDictionaryRef) attributes);
        CTLineRef emptyLine = CTLineCreateWithAttributedString(empty);
        CTTypesetterRef emptyTypesetter = CTTypesetterCreateWithAttributedString(empty);
        CTLineRef typesetterLine = CTTypesetterCreateLine(emptyTypesetter, CFRangeMake(0, 0));
        CTLineRef truncated = CTLineCreateTruncatedLine(emptyLine, 100, kCTLineTruncationEnd, NULL);
        for (int i = 0; i < 4; i++) {
            expectIndex(emptyLine, positions[i], kCFNotFound, "empty line");
            expectIndex(typesetterLine, positions[i], kCFNotFound, "empty typesetter line");
            if (truncated != NULL)
                expectIndex(truncated, positions[i], kCFNotFound, "truncated empty line");
        }

        CFAttributedStringRef text = CFAttributedStringCreate(NULL, CFSTR("a"), (CFDictionaryRef) attributes);
        CTLineRef line = CTLineCreateWithAttributedString(text);
        expectIndex(line, -50, 0, "one character line");
        expectIndex(line, 100, 1, "one character line");

        CFIndex nullIndex = CTLineGetStringIndexForPosition(NULL, CGPointMake(0, 0));
        printf("%s NULL line: %ld, expected -1\n", nullIndex == kCFNotFound ? "PASS" : "FAIL", (long) nullIndex);
        failures += nullIndex != kCFNotFound;
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
