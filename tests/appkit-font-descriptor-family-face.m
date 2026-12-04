// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// -[NSFontDescriptor fontDescriptorWithFamily:] drops the font name and the face, as observed on macOS 10.14.4 and
// 26.7.3; all other attributes are kept, and -fontDescriptorWithFace: and -fontDescriptorWithSize: keep the rest.
// (macOS also drops the name in -fontDescriptorWithFace:, which is not checked here.)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFontDescriptor *d = [NSFontDescriptor fontDescriptorWithFontAttributes: [NSDictionary dictionaryWithObjectsAndKeys:
                @"Helvetica", NSFontFamilyAttribute,
                @"Helvetica-Bold", NSFontNameAttribute,
                @"Bold", NSFontFaceAttribute,
                [NSNumber numberWithDouble: 13], NSFontSizeAttribute,
                @"x", @"CustomAttribute",
                nil]];

        NSDictionary *family = [[d fontDescriptorWithFamily: @"Courier"] fontAttributes];
        CHECK([[family objectForKey: NSFontFamilyAttribute] isEqual: @"Courier"]);
        CHECK([family objectForKey: NSFontNameAttribute] == nil);
        CHECK([family objectForKey: NSFontFaceAttribute] == nil);
        CHECK([[family objectForKey: NSFontSizeAttribute] doubleValue] == 13);
        CHECK([[family objectForKey: @"CustomAttribute"] isEqual: @"x"]);

        NSDictionary *face = [[d fontDescriptorWithFace: @"Italic"] fontAttributes];
        CHECK([[face objectForKey: NSFontFaceAttribute] isEqual: @"Italic"]);
        CHECK([[face objectForKey: NSFontFamilyAttribute] isEqual: @"Helvetica"]);
        CHECK([[face objectForKey: NSFontSizeAttribute] doubleValue] == 13);
        CHECK([[face objectForKey: @"CustomAttribute"] isEqual: @"x"]);

        NSDictionary *size = [[d fontDescriptorWithSize: 20] fontAttributes];
        CHECK([[size objectForKey: NSFontSizeAttribute] doubleValue] == 20);
        CHECK([[size objectForKey: NSFontNameAttribute] isEqual: @"Helvetica-Bold"]);
        CHECK([[size objectForKey: NSFontFaceAttribute] isEqual: @"Bold"]);
        CHECK([[size objectForKey: NSFontFamilyAttribute] isEqual: @"Helvetica"]);
    }
    if (failures) {
        fprintf(stderr, "FAILED %d\n", failures);
        return 1;
    }
    printf("PASS: font descriptor with family and face\n");
    return 0;
}
