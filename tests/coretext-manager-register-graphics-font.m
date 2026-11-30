/* CTFontManagerRegisterGraphicsFont and CTFontManagerRegisterFontDescriptors make a font made from font data
 * resolve by name for the rest of the process, as AoE2 DE needs for the fonts it ships. Registering the same font
 * again is kCTFontManagerErrorAlreadyRegistered, unregistering one that is not registered is
 * kCTFontManagerErrorNotRegistered, a font that was not made from font data cannot be registered.
 * The handler of CTFontManagerRegisterFontDescriptors is called once, before the function returns, with done set.
 * UNVERIFIED against macOS: the error code for a font that was not made from font data
 * (kCTFontManagerErrorInvalidFontData here).
 *
 * The font is a copy of an installed one whose PostScript name is changed in the data to a name no installed font
 * has: before registering, that name resolves to some other (fallback) font, after registering to the data font. */
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL hasCode(CFErrorRef error, CFIndex code)
{
    return error != NULL && CFErrorGetCode(error) == code
        && [(NSString *) CFErrorGetDomain(error) isEqualToString: (NSString *) kCTFontManagerErrorDomain];
}

static NSArray *registerDescriptors(NSArray *descriptors)
{
    __block int calls = 0;
    __block BOOL done = NO;
    __block NSArray *errors = nil;
    CTFontManagerRegisterFontDescriptors((CFArrayRef) descriptors, kCTFontManagerScopeProcess, true,
                                         ^bool(CFArrayRef list, bool last) {
        calls++;
        done = last;
        errors = [[(NSArray *) list copy] autorelease];
        return true;
    });
    return calls == 1 && done ? errors : nil;
}

// Replaces every occurrence of the name, as 8-bit text and as UTF-16BE, by one of the same length.
static NSUInteger renameInData(NSMutableData *data, NSString *from, NSString *to)
{
    NSUInteger count = 0;
    NSData *fromBytes[2] = { [from dataUsingEncoding: NSASCIIStringEncoding], [from dataUsingEncoding: NSUTF16BigEndianStringEncoding] };
    NSData *toBytes[2] = { [to dataUsingEncoding: NSASCIIStringEncoding], [to dataUsingEncoding: NSUTF16BigEndianStringEncoding] };
    for (int kind = 0; kind < 2; kind++) {
        uint8_t *bytes = [data mutableBytes];
        size_t length = [data length], size = [fromBytes[kind] length];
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

// The name with its first two letters replaced by the prefix and every other character that is not a letter or a
// digit by 'x'.
static NSString *fakeName(NSString *original, NSString *prefix)
{
    NSMutableString *result = [NSMutableString stringWithString: prefix];
    for (NSUInteger i = 2; i < [original length]; i++) {
        unichar c = [original characterAtIndex: i];
        BOOL plain = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
        [result appendString: plain ? [NSString stringWithCharacters: &c length: 1] : @"x"];
    }
    return result;
}

int main(void)
{
    @autoreleasepool {
        CTFontRef installed = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSURL *source = [(NSURL *) CTFontCopyAttribute(installed, kCTFontURLAttribute) autorelease];
        CFRelease(installed);
        NSData *file = source != nil ? [NSData dataWithContentsOfURL: source] : nil;
        // The name of the face that the data opens (the first one), not of the font that was looked up.
        CGDataProviderRef fileProvider = file != nil ? CGDataProviderCreateWithCFData((CFDataRef) file) : NULL;
        CGFontRef fileFont = fileProvider != NULL ? CGFontCreateWithDataProvider(fileProvider) : NULL;
        CGDataProviderRelease(fileProvider);
        NSString *original = fileFont != NULL ? [(NSString *) CGFontCopyPostScriptName(fileFont) autorelease] : nil;
        if (fileFont != NULL)
            CGFontRelease(fileFont);
        CHECK([file length] > 0 && [original length] > 3);
        if ([file length] == 0 || [original length] <= 3) {
            printf("FAIL: no installed font file to copy\n");
            return 1;
        }

        // Names of the same length as the original, made of letters and digits that no installed font has.
        NSString *name = fakeName(original, @"ZQ");
        NSString *urlName = fakeName(original, @"ZR");
        NSMutableData *data = [[file mutableCopy] autorelease];
        CHECK(renameInData(data, original, name) > 0);

        CTFontRef before = CTFontCreateWithName((CFStringRef) name, 14, NULL);
        NSString *beforeName = before != NULL ? [(NSString *) CTFontCopyPostScriptName(before) autorelease] : nil;
        CHECK(![beforeName isEqualToString: name]);
        if (before != NULL)
            CFRelease(before);

        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) data);
        CGFontRef font = CGFontCreateWithDataProvider(provider);
        CGDataProviderRelease(provider);
        CHECK(font != NULL);
        CHECK([[(NSString *) CGFontCopyPostScriptName(font) autorelease] isEqualToString: name]);

        // Nothing is registered yet.
        CFErrorRef error = NULL;
        CHECK(!CTFontManagerUnregisterGraphicsFont(font, &error));
        CHECK(hasCode(error, kCTFontManagerErrorNotRegistered));
        if (error != NULL)
            CFRelease(error);

        // A font made from a name has no data of its own.
        CGFontRef byName = CGFontCreateWithFontName((CFStringRef) original);
        error = NULL;
        CHECK(byName != NULL && !CTFontManagerRegisterGraphicsFont(byName, &error));
        CHECK(hasCode(error, kCTFontManagerErrorInvalidFontData));
        if (error != NULL)
            CFRelease(error);
        if (byName != NULL)
            CGFontRelease(byName);

        error = NULL;
        CHECK(CTFontManagerRegisterGraphicsFont(font, &error));
        CHECK(error == NULL);

        // The name resolves, in any letter case, to the registered face; the font is made from the data
        // and is not shared: two lookups are two fonts.
        CTFontRef created = CTFontCreateWithName((CFStringRef) name, 14, NULL);
        CHECK(created != NULL);
        if (created != NULL) {
            CHECK([[(NSString *) CTFontCopyPostScriptName(created) autorelease] isEqualToString: name]);
            CFRelease(created);
        }
        created = CTFontCreateWithName((CFStringRef) [name lowercaseString], 14, NULL);
        CHECK(created != NULL);
        if (created != NULL) {
            CHECK([[(NSString *) CTFontCopyPostScriptName(created) autorelease] isEqualToString: name]);
            CFRelease(created);
        }
        CGFontRef first = CGFontCreateWithFontName((CFStringRef) name);
        CGFontRef second = CGFontCreateWithFontName((CFStringRef) name);
        CHECK(first != NULL && second != NULL && first != second);
        if (first != NULL)
            CGFontRelease(first);
        if (second != NULL)
            CGFontRelease(second);

        // Twice is an error.
        error = NULL;
        CHECK(!CTFontManagerRegisterGraphicsFont(font, &error));
        CHECK(hasCode(error, kCTFontManagerErrorAlreadyRegistered));
        if (error != NULL)
            CFRelease(error);

        error = NULL;
        CHECK(CTFontManagerUnregisterGraphicsFont(font, &error));
        CHECK(error == NULL);
        // The name no longer resolves to the data font.
        created = CTFontCreateWithName((CFStringRef) name, 14, NULL);
        NSString *afterName = created != NULL ? [(NSString *) CTFontCopyPostScriptName(created) autorelease] : nil;
        CHECK(![afterName isEqualToString: name]);
        if (created != NULL)
            CFRelease(created);
        error = NULL;
        CHECK(!CTFontManagerUnregisterGraphicsFont(font, &error));
        CHECK(hasCode(error, kCTFontManagerErrorNotRegistered));
        if (error != NULL)
            CFRelease(error);
        // NULL error pointers are fine.
        CHECK(!CTFontManagerUnregisterGraphicsFont(font, NULL));
        CHECK(CTFontManagerRegisterGraphicsFont(font, NULL));
        CHECK(CTFontManagerUnregisterGraphicsFont(font, NULL));
        CGFontRelease(font);

        // Descriptors made from data register their faces; the handler hears of the failures only.
        NSArray *descriptors = [(NSArray *) CTFontManagerCreateFontDescriptorsFromData((CFDataRef) data) autorelease];
        CHECK([descriptors count] >= 1);
        NSArray *errors = registerDescriptors(descriptors);
        CHECK(errors != nil && [errors count] == 0);
        created = CTFontCreateWithName((CFStringRef) name, 14, NULL);
        CHECK(created != NULL);
        if (created != NULL) {
            CHECK([[(NSString *) CTFontCopyPostScriptName(created) autorelease] isEqualToString: name]);
            CFRelease(created);
        }
        errors = registerDescriptors(descriptors);
        CHECK(errors != nil && [errors count] == [descriptors count]);
        if ([errors count] > 0)
            CHECK(hasCode((CFErrorRef) [errors objectAtIndex: 0], kCTFontManagerErrorAlreadyRegistered));

        // A descriptor with only a file URL registers the file.
        NSMutableData *urlData = [[file mutableCopy] autorelease];
        CHECK(renameInData(urlData, original, urlName) > 0);
        NSString *urlPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"register-graphics-font-%d.%@", getpid(), [[source path] pathExtension]]];
        CHECK([urlData writeToFile: urlPath atomically: NO]);
        NSURL *fontURL = [NSURL fileURLWithPath: urlPath];
        NSDictionary *attributes = @{ (NSString *) kCTFontURLAttribute: fontURL };
        CTFontDescriptorRef byURL = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes);
        errors = registerDescriptors(@[(id) byURL]);
        CHECK(errors != nil && [errors count] == 0);
        created = CTFontCreateWithName((CFStringRef) urlName, 14, NULL);
        CHECK(created != NULL);
        if (created != NULL) {
            CHECK([[(NSString *) CTFontCopyPostScriptName(created) autorelease] isEqualToString: urlName]);
            CFRelease(created);
        }
        CFRelease(byURL);
        [[NSFileManager defaultManager] removeItemAtPath: urlPath error: NULL];

        // A descriptor with neither data nor a file is an error; an empty list has none.
        CTFontDescriptorRef bare = CTFontDescriptorCreateWithNameAndSize(CFSTR("NoSuchFont-Regular"), 12);
        errors = registerDescriptors(@[(id) bare]);
        CHECK(errors != nil && [errors count] == 1);
        CFRelease(bare);
        errors = registerDescriptors(@[]);
        CHECK(errors != nil && [errors count] == 0);

        // No handler is fine.
        CTFontManagerRegisterFontDescriptors((CFArrayRef) descriptors, kCTFontManagerScopeProcess, false, NULL);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
