// Copyright (C) 2026 Lubos Dolezel
//
// NSFontManager on a font with no NSFontTypeface (such as "San Francisco" or a CoreText font
// whose family/style is not listed by an installed NSFontFamily):
//  - -convertFont:toNotHaveTrait:, -convertFont:toFamily:, and -[NSFont fontDescriptor]
//    do not invent a bogus family named after the font;
//  - -traitsOfFont: and the descriptor's NSFontSymbolicTrait report the mapped CoreText symbolic
//    traits rather than 0, including for bold fonts.
#import <AppKit/AppKit.h>
#import <CoreText/CTFont.h>
#include <stdio.h>

static int failures;

static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

static void checkFontTraitsAndNoInventedFamily(NSFontManager *fm,
                                               NSFont *font,
                                               const char *label) {
    NSUInteger families = [[fm availableFontFamilies] count];
    (void) [fm convertFont: font toNotHaveTrait: NSBoldFontMask];
    expect([[fm availableFontFamilies] count] == families, label);
    (void) [fm convertFont: font toFamily: @"Helvetica"];
    expect([[fm availableFontFamilies] count] == families, label);
    expect([font fontDescriptor] != nil, "fontDescriptor succeeds");
    expect([[fm availableFontFamilies] count] == families, label);

    CTFontSymbolicTraits symbolic = CTFontGetSymbolicTraits((CTFontRef) font);
    NSFontTraitMask traits = [fm traitsOfFont: font];
    expect(((traits & NSBoldFontMask) != 0) == ((symbolic & kCTFontTraitBold) != 0),
           "traitsOfFont: bold bit matches CoreText");
    expect(((traits & NSItalicFontMask) != 0) == ((symbolic & kCTFontTraitItalic) != 0),
           "traitsOfFont: italic bit matches CoreText");

    // The descriptor's symbolic traits have the bold and italic bits of the font's traits (the two masks agree on those
    // bits; macOS 26.7.3 and 10.14.4 answer the same for the system fonts and Helvetica-BoldOblique).
    NSFontDescriptorSymbolicTraits dtraits = [[font fontDescriptor] symbolicTraits];
    expect(((dtraits & NSFontDescriptorTraitBold) != 0) == ((traits & NSBoldFontMask) != 0),
           "fontDescriptor symbolicTraits bold bit matches traitsOfFont:");
    expect(((dtraits & NSFontDescriptorTraitItalic) != 0) == ((traits & NSItalicFontMask) != 0),
           "fontDescriptor symbolicTraits italic bit matches traitsOfFont:");
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSFontManager *fm = [NSFontManager sharedFontManager];

    NSFont *plain = [NSFont systemFontOfSize: 13];
    NSFont *bold = [NSFont boldSystemFontOfSize: 13];
    checkFontTraitsAndNoInventedFamily(fm, plain, "system plain adds no font family");
    checkFontTraitsAndNoInventedFamily(fm, bold, "system bold adds no font family");

    expect([fm convertFont: bold toHaveTrait: NSBoldFontMask] == bold,
           "convertFont:toHaveTrait: returns bold font unchanged when trait already present");

    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
