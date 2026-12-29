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
        // The PostScript name that the file gives its bold instance creates a bold face, from the file or from an
        // installed font of the same name
        if ([fileOf(system) hasSuffix: @"InterVariable.ttf"]) {
            CTFontRef named = CTFontCreateWithName(CFSTR("InterVariable-Bold"), 16, NULL);
            BOOL ok = (CTFontGetSymbolicTraits(named) & kCTFontTraitBold) != 0;
            printf("%s InterVariable-Bold -> %s\n", ok ? "PASS" : "FAIL", [fileOf(named) UTF8String]);
            failures += !ok;
            CFRelease(named);
        }
        // The weight of the bold system font is a setting of its variable font, as on macOS
        CTFontRef bold = CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, 16, NULL);
        for (int isBold = 0; isBold < 2; isBold++) {
            NSDictionary *variation = [(NSDictionary *) CTFontCopyVariation(isBold ? bold : system) autorelease];
            NSNumber *weight = [variation objectForKey: [NSNumber numberWithUnsignedInt: 'wght']];
            BOOL ok = isBold ? [weight intValue] == 700 : weight == nil;
            printf("%s %s system font's weight setting: %s\n", ok ? "PASS" : "FAIL", isBold ? "bold" : "regular",
                   weight != nil ? [[weight stringValue] UTF8String] : "none");
            failures += !ok;
        }
        // A regular copy of the bold system font does not keep that weight, made from the font or from its descriptor
        CTFontDescriptorRef boldDescriptor = CTFontCopyFontDescriptor(bold);
        CTFontDescriptorRef plain = CTFontDescriptorCreateCopyWithSymbolicTraits(boldDescriptor, 0, kCTFontTraitBold);
        CTFontRef copies[2] = {CTFontCreateCopyWithSymbolicTraits(bold, 0, NULL, 0, kCTFontTraitBold),
                               plain != NULL ? CTFontCreateWithFontDescriptor(plain, 16, NULL) : NULL};
        for (int i = 0; i < 2; i++) {
            BOOL ok = copies[i] != NULL && (CTFontGetSymbolicTraits(copies[i]) & kCTFontTraitBold) == 0 &&
                      [(NSDictionary *) [(NSDictionary *) CTFontCopyVariation(copies[i]) autorelease]
                              objectForKey: [NSNumber numberWithUnsignedInt: 'wght']] == nil;
            printf("%s regular copy of the bold system font %s\n", ok ? "PASS" : "FAIL", i == 0 ? "from the font" : "from its descriptor");
            failures += !ok;
            if (copies[i] != NULL)
                CFRelease(copies[i]);
        }
        if (plain != NULL)
            CFRelease(plain);
        CFRelease(boldDescriptor);
        CFRelease(bold);
        printf("%s\n", failures ? "FAILED" : "PASS: coretext-system-font-own-names");
    }
    return failures != 0;
}
