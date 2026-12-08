// +[NSFontFamily fontFamilyWithTypefaceName:] must not invent a family into
// availableFontFamilies when CoreText resolves a font name to a family that is
// not in the installed family table (for example, a graphics-registered font or
// an unlisted system family).
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@protocol FontFamilyLookup
+ (id) fontFamilyWithTypefaceName: (NSString *) name;
+ (id) fontFamilyForFontName: (NSString *) name;
@end

static int failures;

static void expect(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message);
        failures++;
    }
}

static NSUInteger renameInData(NSMutableData *data, NSString *from, NSString *to) {
    NSUInteger count = 0;
    if ([from length] == 0 || [from length] != [to length])
        return 0;

    NSData *fromBytes[2];
    NSData *toBytes[2];
    fromBytes[0] = [from dataUsingEncoding: NSASCIIStringEncoding];
    fromBytes[1] = [from dataUsingEncoding: NSUTF16BigEndianStringEncoding];
    toBytes[0] = [to dataUsingEncoding: NSASCIIStringEncoding];
    toBytes[1] = [to dataUsingEncoding: NSUTF16BigEndianStringEncoding];

    for (int kind = 0; kind < 2; kind++) {
        uint8_t *bytes = [data mutableBytes];
        size_t length = [data length];
        size_t size = [fromBytes[kind] length];
        for (size_t i = 0; size > 0 && i + size <= length; i++) {
            if (memcmp(bytes + i, [fromBytes[kind] bytes], size) == 0) {
                memcpy(bytes + i, [toBytes[kind] bytes], size);
                i += size - 1;
                count++;
            }
        }
    }
    return count;
}

static NSString *fakeName(NSString *original, NSString *prefix) {
    NSMutableString *result = [NSMutableString stringWithString: prefix];
    NSUInteger i;
    for (i = 2; i < [original length]; i++) {
        unichar c = [original characterAtIndex: i];
        BOOL plain = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                (c >= '0' && c <= '9');
        [result appendString: plain ? [NSString stringWithCharacters: &c length: 1] : @"x"];
    }
    return result;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSFontManager *fm = [NSFontManager sharedFontManager];
    Class familyClass = NSClassFromString(@"NSFontFamily");
    expect(familyClass != Nil, "NSFontFamily class exists");

    NSArray *before = [[[fm availableFontFamilies] copy] autorelease];

    CTFontRef installed = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    NSURL *source = installed != NULL
            ? [(NSURL *) CTFontCopyAttribute(installed, kCTFontURLAttribute) autorelease]
            : nil;
    if (installed != NULL)
        CFRelease(installed);

    NSData *file = source != nil ? [NSData dataWithContentsOfURL: source] : nil;
    CGDataProviderRef fileProvider = file != nil
            ? CGDataProviderCreateWithCFData((CFDataRef) file)
            : NULL;
    CGFontRef fileFont = fileProvider != NULL
            ? CGFontCreateWithDataProvider(fileProvider)
            : NULL;
    if (fileProvider != NULL)
        CGDataProviderRelease(fileProvider);

    NSString *originalPS = fileFont != NULL
            ? [(NSString *) CGFontCopyPostScriptName(fileFont) autorelease]
            : nil;
    CTFontRef fileCTFont = fileFont != NULL
            ? CTFontCreateWithGraphicsFont(fileFont, 12, NULL, NULL)
            : NULL;
    NSString *originalFamily = fileCTFont != NULL
            ? [(NSString *) CTFontCopyFamilyName(fileCTFont) autorelease]
            : nil;
    if (fileCTFont != NULL)
        CFRelease(fileCTFont);
    if (fileFont != NULL)
        CGFontRelease(fileFont);

    expect([file length] > 0 && [originalPS length] > 3 && [originalFamily length] > 3,
           "loaded an installed font file");

    if (!failures) {
        NSString *fakePS = fakeName(originalPS, @"ZQ");
        NSString *fakeFamily = fakeName(originalFamily, @"ZF");
        NSMutableData *data = [[file mutableCopy] autorelease];
        expect(renameInData(data, originalPS, fakePS) > 0, "renamed PostScript name in font data");
        if (![originalFamily isEqualToString: originalPS])
            renameInData(data, originalFamily, fakeFamily);

        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) data);
        CGFontRef font = provider != NULL ? CGFontCreateWithDataProvider(provider) : NULL;
        if (provider != NULL)
            CGDataProviderRelease(provider);
        expect(font != NULL, "created CGFont from renamed data");

        CFErrorRef error = NULL;
        BOOL registered = font != NULL && CTFontManagerRegisterGraphicsFont(font, &error);
        expect(registered, "registered graphics font");
        if (error != NULL)
            CFRelease(error);

        CTFontRef resolved = CTFontCreateWithName((CFStringRef) fakePS, 12, NULL);
        NSString *resolvedFamily = resolved != NULL
                ? [(NSString *) CTFontCopyFamilyName(resolved) autorelease]
                : nil;
        NSString *resolvedStyle = resolved != NULL
                ? [(NSString *) CTFontCopyName(resolved, kCTFontStyleNameKey) autorelease]
                : nil;
        if (resolved != NULL)
            CFRelease(resolved);

        expect(resolvedFamily != nil && resolvedStyle != nil,
               "CoreText resolved graphics-registered font family and style");
        expect(![before containsObject: resolvedFamily],
               "graphics-registered font family is not in initial availableFontFamilies");

        id foundByTypeface = [(id<FontFamilyLookup>) familyClass fontFamilyWithTypefaceName: fakePS];
        id foundByFontName = [(id<FontFamilyLookup>) familyClass fontFamilyForFontName: fakePS];
        expect(foundByTypeface == nil,
               "fontFamilyWithTypefaceName: returns nil for unlisted resolved family");
        expect(foundByFontName == nil,
               "fontFamilyForFontName: returns nil for unlisted resolved family");

        NSArray *after = [fm availableFontFamilies];
        expect([after count] == [before count],
               "availableFontFamilies count does not grow after fontFamilyWithTypefaceName:");
        expect(![after containsObject: resolvedFamily],
               "availableFontFamilies does not contain the unlisted resolved family");

        if (registered) {
            CFErrorRef unregError = NULL;
            CTFontManagerUnregisterGraphicsFont(font, &unregError);
            if (unregError != NULL)
                CFRelease(unregError);
        }
        if (font != NULL)
            CGFontRelease(font);
    }

    [pool release];

    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
