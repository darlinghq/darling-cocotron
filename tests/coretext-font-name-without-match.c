// Every font name gives a font, bold and italic as the name says, also where no
// font but the system font is installed. Passes on macOS, which has these fonts.
// cc -o t coretext-font-name-without-match.c -framework CoreText -framework CoreFoundation
#include <CoreText/CoreText.h>
#include <stdio.h>

int main(void) {
    static const struct {
        const char *name;
        CTFontSymbolicTraits traits;
    } fonts[] = {
            {"Helvetica", 0},
            {"Helvetica-Bold", kCTFontBoldTrait},
            {"Times-Italic", kCTFontItalicTrait},
            {"Arial Bold Italic", kCTFontBoldTrait | kCTFontItalicTrait},
            {"Helvetica", 0},
    };
    int failures = 0;

    for (size_t i = 0; i < sizeof(fonts) / sizeof(fonts[0]); i++) {
        CFStringRef name = CFStringCreateWithCString(NULL, fonts[i].name, kCFStringEncodingUTF8);
        CTFontRef font = CTFontCreateWithName(name, 12, NULL);
        UniChar character = 'A';
        CGGlyph glyph = 0;
        CTFontSymbolicTraits traits = font ? CTFontGetSymbolicTraits(font) & (kCTFontBoldTrait | kCTFontItalicTrait) : 0;

        if (!font || traits != fonts[i].traits || !CTFontGetGlyphsForCharacters(font, &character, &glyph, 1) || glyph == 0) {
            printf("FAIL %s: %s, traits %#x, glyph %d\n", fonts[i].name, font ? "font" : "no font", (unsigned) traits, glyph);
            failures++;
        }
        if (font)
            CFRelease(font);
        CFRelease(name);
    }
    if (failures == 0)
        puts("PASS: font names without a match");
    return failures != 0;
}
