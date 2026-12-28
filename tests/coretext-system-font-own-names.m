// Copyright (C) 2026 Lubos Dolezel
//
// The names of the system font that a program can read (from its descriptor, or from its file) create the font of the
// same file, so that glyph numbers taken from that file draw the right glyphs. Prints PASS, or the failures with a
// non-zero status. Build without ARC.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;

static NSString *fileOf(CTFontRef font) {
    NSURL *url = [(NSURL *) CTFontCopyAttribute(font, kCTFontURLAttribute) autorelease];
    return [url path];
}

static void same(CTFontRef system, NSString *name) {
    CTFontRef font = CTFontCreateWithName((CFStringRef) name, 16, NULL);
    UniChar characters[4] = {'F', 'i', 'l', 'e'};
    CGGlyph expected[4] = {0}, glyphs[4] = {0};
    CTFontGetGlyphsForCharacters(system, characters, expected, 4);
    CTFontGetGlyphsForCharacters(font, characters, glyphs, 4);
    BOOL ok = [fileOf(font) isEqualToString: fileOf(system)] && memcmp(glyphs, expected, sizeof(glyphs)) == 0;
    printf("%s %s -> %s\n", ok ? "PASS" : "FAIL", [name UTF8String], [fileOf(font) UTF8String]);
    failures += !ok;
    CFRelease(font);
}

int main(void) {
    @autoreleasepool {
        CTFontRef system = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 16, NULL);
        same(system, [(NSString *) CTFontCopyFullName(system) autorelease]);
        same(system, [(NSString *) CTFontCopyPostScriptName(system) autorelease]);
        same(system, @"System Font Regular");
        // the PostScript name in the file of Darling's system font
        if ([fileOf(system) hasSuffix: @"InterVariable.ttf"])
            same(system, @"InterVariable");
        printf("%s\n", failures ? "FAILED" : "PASS: coretext-system-font-own-names");
    }
    return failures != 0;
}
