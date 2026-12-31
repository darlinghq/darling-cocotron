/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Lines set in fonts that are made anew each time with the same feature settings do not keep a copy of the font's
// layout tables each, and different settings still give different lines.
#include <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <malloc/malloc.h>
#include <stdio.h>

static CTFontRef createFont(int type, int selector) {
    NSDictionary *setting = @{
        (id) kCTFontFeatureTypeIdentifierKey : @(type),
        (id) kCTFontFeatureSelectorIdentifierKey : @(selector)
    };
    CTFontRef base = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 17, NULL);
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(
        (CFDictionaryRef) @{(id) kCTFontFeatureSettingsAttribute : @[ setting ]});
    CTFontRef font = CTFontCreateCopyWithAttributes(base, 17, NULL, descriptor);
    CFRelease(descriptor);
    CFRelease(base);
    return font;
}

static double width(CTFontRef font, NSString *text) {
    NSAttributedString *string = [[NSAttributedString alloc] initWithString: text
                                                                 attributes: @{(id) kCTFontAttributeName : (id) font}];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) string);
    double result = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CFRelease(line);
    [string release];
    return result;
}

static size_t inUse(void) {
    malloc_statistics_t statistics;
    malloc_zone_statistics(NULL, &statistics);
    return statistics.size_in_use;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    int failures = 0;
    CTFontRef fixed = createFont(kNumberSpacingType, kMonospacedNumbersSelector);
    CTFontRef proportional = createFont(kNumberSpacingType, kProportionalNumbersSelector);
    double ones = width(fixed, @"1111111111"), eights = width(fixed, @"8888888888");
    double narrow = width(proportional, @"1111111111");
    printf("fixed 1: %g, fixed 8: %g, proportional 1: %g\n", ones, eights, narrow);
    if (ones != eights || narrow >= ones) {
        printf("FAIL the settings of the fonts\n");
        failures++;
    }

    enum { count = 200 };
    CTFontRef fonts[count];
    size_t before = inUse();
    for (int i = 0; i < count; i++) {
        fonts[i] = createFont(kNumberSpacingType, i % 2 ? kMonospacedNumbersSelector : kProportionalNumbersSelector);
        if (width(fonts[i], @"1111111111") != (i % 2 ? ones : narrow)) {
            printf("FAIL the width in font %d\n", i);
            failures++;
        }
    }
    size_t after = inUse();
    double each = after > before ? (after - before) / 1024.0 / count : 0;
    printf("%.1f KB for each font\n", each);
    if (each > 40) {
        printf("FAIL each font keeps tables of its own\n");
        failures++;
    }
    for (int i = 0; i < count; i++)
        CFRelease(fonts[i]);
    CFRelease(fixed);
    CFRelease(proportional);
    [pool drain];
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
