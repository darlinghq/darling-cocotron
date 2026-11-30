// CTFontGetMaximumAdvance answers the widest glyph advance of the face, with no vertical advance, and
// CTFontIsVertical answers NO for the fonts of this CoreText (horizontal layout only). Both signatures are
// a GUESS from the names, as the comments in CTFont.m say.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

extern CGSize CTFontGetMaximumAdvance(CTFontRef font);
extern bool CTFontIsVertical(CTFontRef font);

int main(void)
{
    @autoreleasepool
    {
        CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 12.0, NULL);
        expect(font != NULL, @"a font is created");

        UniChar character = 'A';
        CGGlyph letter = 0;
        expect(CTFontGetGlyphsForCharacters(font, &character, &letter, 1), @"the letter has a glyph");
        CGSize advanceOfA;
        CTFontGetAdvancesForGlyphs(font, kCTFontOrientationDefault, &letter, &advanceOfA, 1);

        CGSize widest = CTFontGetMaximumAdvance(font);
        expect(widest.width >= advanceOfA.width && widest.width < 100 && widest.height == 0,
               @"the maximum advance is at least a letter's");
        expect(!CTFontIsVertical(font), @"fonts are horizontal");

        CFRelease(font);
        NSLog(@"PASS: CTFontGetMaximumAdvance and CTFontIsVertical");
    }
    return 0;
}
