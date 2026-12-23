// CFLAGS: -framework CoreText -framework Foundation
// CTFontDescriptorIsVisible is false for the descriptor of a font whose family name starts with a period, for that of
// a system UI font and for NULL. The names a descriptor merely asks for do not hide it. macOS 15.8.3 gave these
// answers, there for the hidden fonts it ships; the renamed font used here, and matching it, were not tried on macOS.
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

static void expectAttributes(const char *what, NSDictionary *attributes)
{
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes((CFDictionaryRef)attributes);
    expect(what, descriptor, true);
    CFRelease(descriptor);
}

// Puts a period in place of the first letter of the family name, in every 8-bit and UTF-16BE copy of it.
static void hideFamily(NSMutableData *data, NSString *family)
{
    NSStringEncoding encodings[] = {NSASCIIStringEncoding, NSUTF16BigEndianStringEncoding};
    for (int i = 0; i < 2; i++) {
        NSData *name = [family dataUsingEncoding:encodings[i]];
        NSRange left = NSMakeRange(0, [data length]), found;
        while ((found = [data rangeOfData:name options:0 range:left]).location != NSNotFound) {
            ((char *)[data mutableBytes])[found.location + (NSUInteger)i] = '.';
            left = NSMakeRange(NSMaxRange(found), [data length] - NSMaxRange(found));
        }
    }
}

// The same font as a registered file: the installed face that a query matches is hidden, the query itself is not.
static void testMatchedFace(NSData *data, NSString *family)
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"font-visible-%d.ttf", getpid()]];
    [data writeToFile:path atomically:YES];
    if (!CTFontManagerRegisterFontsForURL((CFURLRef)[NSURL fileURLWithPath:path], kCTFontManagerScopeProcess, NULL)) {
        printf("FAIL: the renamed font could not be registered\n");
        failures++;
    }
    CTFontDescriptorRef query = CTFontDescriptorCreateWithAttributes((CFDictionaryRef)@{(id)kCTFontFamilyNameAttribute: family});
    CTFontDescriptorRef match = CTFontDescriptorCreateMatchingFontDescriptor(query, NULL);
    expect("a query for the hidden family", query, true);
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
    for (NSURL *url in [(NSArray *)CTFontManagerCopyAvailableFontURLs() autorelease]) {
        NSMutableData *data = [NSMutableData dataWithContentsOfFile:[url path]];
        CTFontDescriptorRef font = data ? CTFontManagerCreateFontDescriptorFromData((CFDataRef)data) : NULL;
        if (font == NULL)
            continue;
        NSString *family = [(NSString *)CTFontDescriptorCopyAttribute(font, kCTFontFamilyNameAttribute) autorelease];
        if ([family length] > 3 && ![family hasPrefix:@"."] && [family canBeConvertedToEncoding:NSASCIIStringEncoding]) {
            hideFamily(data, family);
            CTFontDescriptorRef hidden = CTFontManagerCreateFontDescriptorFromData((CFDataRef)data);
            NSString *now = hidden ? [(NSString *)CTFontDescriptorCopyAttribute(hidden, kCTFontFamilyNameAttribute) autorelease] : nil;
            NSString *name = hidden ? [(NSString *)CTFontDescriptorCopyAttribute(hidden, kCTFontNameAttribute) autorelease] : nil;
            // the family decides, so the PostScript name must not start with a period too
            if ([now hasPrefix:@"."] && name != nil && ![name hasPrefix:@"."]) {
                expect("a font read from data", font, true);
                expect("a font read from data whose family starts with a period", hidden, false);
                testMatchedFace(data, now);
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
        expectAttributes("no attributes", @{});
        expectAttributes("name Helvetica", @{name: @"Helvetica"});
        expectAttributes("a name that no font has", @{name: @"NoSuchFont"});
        expectAttributes("a name with a period that no font has", @{name: @".NoSuchFont"});
        expectAttributes("a family with a period that no font has", @{family: @".NoSuchFamily"});
        expectAttributes("name Helvetica, family with a period", @{name: @"Helvetica", family: @".NoSuchFamily"});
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
