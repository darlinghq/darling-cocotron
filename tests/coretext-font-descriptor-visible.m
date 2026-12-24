// CFLAGS: -framework CoreText -framework Foundation
// CTFontDescriptorIsVisible is false when the font that the descriptor gives belongs to a family whose name starts with
// a period, for a system UI font and for NULL. The font decides, not the family name that the descriptor asks for.
// Every answer is one that macOS 15.8.3 or 26.7.3 gave, in some cases for a hidden font of the system instead of the
// renamed, registered one that is used here.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>

extern bool CTFontDescriptorIsVisible(CTFontDescriptorRef descriptor);

static int failures;
static void expect(const char *what, CTFontDescriptorRef descriptor, bool visible)
{
    if (CTFontDescriptorIsVisible(descriptor) == visible)
        return;
    printf("FAIL: %s: expected %s\n", what, visible ? "visible" : "hidden");
    failures++;
}

static void expectAttributes(const char *what, NSDictionary *attributes, bool visible)
{
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes((CFDictionaryRef)attributes);
    expect(what, descriptor, visible);
    CFRelease(descriptor);
}

// Replaces the letter at an index of a name, in every 8-bit and UTF-16BE copy of the name in a font.
static void changeLetter(NSMutableData *data, NSString *name, NSUInteger index, char letter)
{
    NSStringEncoding encodings[] = {NSASCIIStringEncoding, NSUTF16BigEndianStringEncoding};
    for (NSUInteger i = 0; i < 2; i++) {
        NSData *bytes = [name dataUsingEncoding:encodings[i]];
        NSRange left = NSMakeRange(0, [data length]), found;
        while ((found = [data rangeOfData:bytes options:0 range:left]).location != NSNotFound) {
            ((char *)[data mutableBytes])[found.location + (i == 0 ? index : 2 * index + 1)] = letter;
            left = NSMakeRange(NSMaxRange(found), [data length] - NSMaxRange(found));
        }
    }
}

static void expectCopy(const char *what, CTFontDescriptorRef original, NSString *family, bool visible)
{
    CTFontDescriptorRef copy = CTFontDescriptorCreateCopyWithAttributes(original, (CFDictionaryRef)@{(id)kCTFontFamilyNameAttribute: family});
    expect(what, copy, visible);
    CFRelease(copy);
}

// The same font as a registered file: it is hidden however it is asked for.
static void testInstalledFont(NSData *data, NSString *name, NSString *family, NSString *otherFamily)
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"font-visible-%d.ttf", getpid()]];
    [data writeToFile:path atomically:YES];
    if (!CTFontManagerRegisterFontsForURL((CFURLRef)[NSURL fileURLWithPath:path], kCTFontManagerScopeProcess, NULL)) {
        printf("FAIL: the renamed font could not be registered\n");
        failures++;
    }
    expectAttributes("an installed hidden font, asked for by name", @{(id)kCTFontNameAttribute: name}, false);
    expectAttributes("a hidden font's name with another family", @{(id)kCTFontNameAttribute: name, (id)kCTFontFamilyNameAttribute: otherFamily}, true);
    expectAttributes("a hidden family with a name that no font has", @{(id)kCTFontNameAttribute: @"NoSuchFont", (id)kCTFontFamilyNameAttribute: family}, true);
    CTFontDescriptorRef query = CTFontDescriptorCreateWithAttributes((CFDictionaryRef)@{(id)kCTFontFamilyNameAttribute: family});
    CTFontDescriptorRef match = CTFontDescriptorCreateMatchingFontDescriptor(query, NULL);
    expect("an installed hidden family, asked for by family", query, false);
    if (match == NULL) {
        printf("FAIL: the renamed font is not matched\n");
        failures++;
    } else {
        expect("the installed face of a hidden family", match, false);
        CFRelease(match);
    }
    CFRelease(query);
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

static void testFontData(void)
{
    CTFontCollectionRef installed = CTFontCollectionCreateFromAvailableFonts(NULL);
    NSArray *faces = [(NSArray *)CTFontCollectionCreateMatchingFontDescriptors(installed) autorelease];
    CFRelease(installed);
    for (id face in faces) {
        NSURL *url = [(NSURL *)CTFontDescriptorCopyAttribute((CTFontDescriptorRef)face, kCTFontURLAttribute) autorelease];
        NSMutableData *data = [NSMutableData dataWithContentsOfFile:[url path]];
        CTFontDescriptorRef font = data ? CTFontManagerCreateFontDescriptorFromData((CFDataRef)data) : NULL;
        if (font == NULL)
            continue;
        NSString *family = [(NSString *)CTFontDescriptorCopyAttribute(font, kCTFontFamilyNameAttribute) autorelease];
        NSString *original = [(NSString *)CTFontDescriptorCopyAttribute(font, kCTFontNameAttribute) autorelease];
        if ([family length] > 3 && ![family hasPrefix:@"."] && [family canBeConvertedToEncoding:NSASCIIStringEncoding] &&
            [original length] > 3 && [original canBeConvertedToEncoding:NSASCIIStringEncoding]) {
            // a name of its own, so that asking for it cannot give the font that was copied
            NSUInteger last = [original length] - 1;
            char letter = [original characterAtIndex:last] == 'Q' ? 'Z' : 'Q';
            NSString *renamed = [[original substringToIndex:last] stringByAppendingFormat:@"%c", letter];
            changeLetter(data, original, last, letter);
            changeLetter(data, family, 0, '.');
            CTFontDescriptorRef hidden = CTFontManagerCreateFontDescriptorFromData((CFDataRef)data);
            NSString *now = hidden ? [(NSString *)CTFontDescriptorCopyAttribute(hidden, kCTFontFamilyNameAttribute) autorelease] : nil;
            NSString *name = hidden ? [(NSString *)CTFontDescriptorCopyAttribute(hidden, kCTFontNameAttribute) autorelease] : nil;
            // the family decides, so the PostScript name must not start with a period too
            if ([now hasPrefix:@"."] && [name isEqualToString:renamed]) {
                expect("a font read from data", font, true);
                expect("a font read from data whose family starts with a period", hidden, false);
                expectCopy("a visible font, copied with a hidden family", font, now, true);
                expectCopy("a hidden font, copied with a visible family", hidden, family, false);
                testInstalledFont(data, name, now, family);
                CFRelease(hidden);
                CFRelease(font);
                return;
            }
            if (hidden != NULL)
                CFRelease(hidden);
        }
        CFRelease(font);
    }
    printf("FAIL: no installed font could be used for the test\n");
    failures++;
}

int main(void)
{
    @autoreleasepool {
        id name = (id)kCTFontNameAttribute, family = (id)kCTFontFamilyNameAttribute;
        expectAttributes("no attributes", @{}, true);
        expectAttributes("name Helvetica", @{name: @"Helvetica"}, true);
        expectAttributes("a name that no font has", @{name: @"NoSuchFont"}, true);
        expectAttributes("a name with a period that no font has", @{name: @".NoSuchFont"}, true);
        expectAttributes("a family with a period that no font has", @{family: @".NoSuchFamily"}, true);
        expectAttributes("name Helvetica, family with a period", @{name: @"Helvetica", family: @".NoSuchFamily"}, true);
        expectAttributes("the family of the system UI font", @{family: @".AppleSystemUIFont"}, false);
        expectAttributes("the name of the system UI font", @{name: @".AppleSystemUIFont"}, false);
        testFontData();

        CTFontRef ui = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12, NULL);
        CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(ui);
        expect("the system UI font", descriptor, false);
        CFRelease(descriptor);
        CFRelease(ui);
        expect("NULL", NULL, false);
        if (failures == 0)
            printf("PASS: coretext-font-descriptor-visible\n");
    }
    return failures != 0;
}
