// CFLAGS: -framework CoreText -framework Foundation
// CTFontDescriptorCopyName gives the names of the font of a descriptor, CTFontCopyStringForGlyph the character of a
// glyph (empty for glyph 0 and for a glyph the font does not have). macOS 15.8.3 and 26.7.3 gave these answers, 26.7.3
// also those for NULL.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

extern CFStringRef CTFontDescriptorCopyName(CTFontDescriptorRef descriptor, CFStringRef nameKey);
extern CGFloat CTFontGetDefaultAscent(CTFontRef font);
extern CFStringRef CTFontCopyStringForGlyph(CTFontRef font, CGGlyph glyph);

static int failures;
static void expect(const char *what, CFStringRef got, NSString *wanted)
{
    NSString *string = [(NSString *)got autorelease];
    if (string == wanted || [string isEqualToString:wanted])
        return;
    printf("FAIL: %s: got %s, expected %s\n", what, [[string description] UTF8String], [[wanted description] UTF8String]);
    failures++;
}

int main(void)
{
    @autoreleasepool {
        // another font may stand in for Helvetica-Bold: ask for that one by its own name
        CTFontRef asked = CTFontCreateWithName(CFSTR("Helvetica-Bold"), 12, NULL);
        CFStringRef postScriptName = CTFontCopyPostScriptName(asked);
        CTFontRef font = CTFontCreateWithName(postScriptName, 12, NULL);
        CFRelease(postScriptName);
        CFRelease(asked);
        CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(font);
        CFStringRef keys[] = {kCTFontFamilyNameKey, kCTFontFullNameKey, kCTFontPostScriptNameKey, kCTFontSubFamilyNameKey};
        for (int i = 0; i < 4; i++) {
            NSString *name = [(NSString *)CTFontCopyName(font, keys[i]) autorelease];
            if ([name length] == 0) {
                printf("FAIL: the font has no %s\n", [(NSString *)keys[i] UTF8String]);
                failures++;
            }
            expect([(NSString *)keys[i] UTF8String], CTFontDescriptorCopyName(descriptor, keys[i]), name);
        }
        expect("an attribute instead of a name key", CTFontDescriptorCopyName(descriptor, kCTFontNameAttribute), nil);

        expect("a NULL descriptor", CTFontDescriptorCopyName(NULL, kCTFontFamilyNameKey), nil);
        expect("a NULL key", CTFontDescriptorCopyName(descriptor, NULL), nil);
        expect("a glyph of a NULL font", CTFontCopyStringForGlyph(NULL, 1), @"");

        const UniChar characters[] = {'A', 'b', ' ', 0xe9};
        CGGlyph glyphs[4];
        if (!CTFontGetGlyphsForCharacters(font, characters, glyphs, 4)) {
            printf("FAIL: the font lacks a character of the test\n");
            failures++;
        }
        // the space must not come back as a tab, if the font has one glyph for both; few fonts do
        for (int i = 0; i < 4; i++)
            expect("a glyph", CTFontCopyStringForGlyph(font, glyphs[i]), [NSString stringWithCharacters:&characters[i] length:1]);
        expect("glyph 0", CTFontCopyStringForGlyph(font, 0), @"");
        expect("a glyph the font does not have", CTFontCopyStringForGlyph(font, 65000), @"");
        // Menlo is one of the fonts for which macOS adds nothing
        CTFontRef menlo = CTFontCreateWithName(CFSTR("Menlo-Regular"), 12, NULL);
        if (CTFontGetAscent(menlo) <= 0 || CTFontGetDefaultAscent(menlo) != CTFontGetAscent(menlo) || CTFontGetDefaultAscent(NULL) != 0) {
            printf("FAIL: the default ascent of Menlo or of a NULL font\n");
            failures++;
        }
        CFRelease(menlo);
        CFRelease(descriptor);
        CFRelease(font);
        if (failures == 0)
            printf("PASS: coretext-font-descriptor-names\n");
    }
    return failures != 0;
}
