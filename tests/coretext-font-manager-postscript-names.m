// CFLAGS: -framework CoreText -framework CoreGraphics -framework Foundation
// CTFontManagerCopyAvailablePostScriptNames. Every expectation was observed through the public API on macOS 26.7.3.
// Usage: coretext-font-manager-postscript-names FIXTURE_DIRECTORY SCRATCH_DIRECTORY
// FIXTURE_DIRECTORY holds DarlingVerticalTest.ttf. The test writes renamed copies of it into SCRATCH_DIRECTORY.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

static NSArray *names(void) {
    return [(NSArray *) CTFontManagerCopyAvailablePostScriptNames() autorelease];
}

static NSUInteger occurrences(NSString *name) {
    NSUInteger count = 0;
    for (NSString *each in names())
        count += [each isEqualToString: name];
    return count;
}

static void expectSorted(const char *what) {
    NSArray *list = names();
    BOOL sorted = YES;
    for (NSUInteger i = 1; i < [list count]; i++)
        sorted &= [[list objectAtIndex: i - 1] compare: [list objectAtIndex: i] options: NSLiteralSearch]
                  == NSOrderedAscending;
    expect(sorted, what);
}

static void replace(NSMutableData *data, NSString *from, NSString *to, NSStringEncoding encoding) {
    NSData *old = [from dataUsingEncoding: encoding], *new = [to dataUsingEncoding: encoding];
    NSRange rest = NSMakeRange(0, [data length]);
    for (;;) {
        NSRange found = [data rangeOfData: old options: 0 range: rest];
        if (found.location == NSNotFound)
            return;
        [data replaceBytesInRange: found withBytes: [new bytes]];
        rest = NSMakeRange(NSMaxRange(found), [data length] - NSMaxRange(found));
    }
}

// A copy of the fixture with "DarlingVerticalTest" in its names replaced by a text of the same length.
static NSURL *writeCopy(NSData *fixture, NSString *directory, NSString *file, NSString *family) {
    NSMutableData *data = [[fixture mutableCopy] autorelease];
    replace(data, @"DarlingVerticalTest", family, NSASCIIStringEncoding);
    replace(data, @"DarlingVerticalTest", family, NSUTF16BigEndianStringEncoding);
    NSString *path = [directory stringByAppendingPathComponent: file];
    expect([data writeToFile: path atomically: YES], "wrote a copy of the fixture");
    return [NSURL fileURLWithPath: path];
}

static BOOL registerURL(NSURL *url) {
    return CTFontManagerRegisterFontsForURL((CFURLRef) url, kCTFontManagerScopeProcess, NULL);
}

static BOOL unregisterURL(NSURL *url) {
    return CTFontManagerUnregisterFontsForURL((CFURLRef) url, kCTFontManagerScopeProcess, NULL);
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s FIXTURE_DIRECTORY SCRATCH_DIRECTORY\n", argv[0]);
        return 2;
    }
    @autoreleasepool {
        NSArray *first = names();
        expect([first count] > 0, "some names");
        expectSorted("each name once, in the order of its characters");
        NSUInteger unusable = 0, mismatched = 0;
        for (NSUInteger i = 0; i < [first count]; i++) {
            NSString *name = [first objectAtIndex: i];
            if (![name isKindOfClass: [NSString class]] || [name length] == 0 || [name hasPrefix: @"."]) {
                unusable++;
                continue;
            }
            CTFontRef font = CTFontCreateWithName((CFStringRef) name, 12, NULL);
            if (font == NULL) {
                printf("FAIL: no font for the name at index %lu\n", (unsigned long) i);
                failures++;
                continue;
            }
            NSString *got = [(NSString *) CTFontCopyPostScriptName(font) autorelease];
            // of two names that differ only in case, either font may answer
            mismatched += got == nil || [got caseInsensitiveCompare: name] != NSOrderedSame;
            CFRelease(font);
        }
        expect(unusable == 0, "no empty name and none starting with a period");
        if (mismatched != 0)
            printf("names that made another font: %lu of %lu\n", (unsigned long) mismatched, (unsigned long) [first count]);
        expect(mismatched == 0, "each name makes a font of that name");

        NSMutableSet *fragments = [NSMutableSet set];
        for (NSURL *url in [(NSArray *) CTFontManagerCopyAvailableFontURLs() autorelease]) {
            if ([[url fragment] hasPrefix: @"postscript-name="]) {
                NSString *name = [[[url fragment] substringFromIndex: 16] stringByRemovingPercentEncoding];
                if (![name hasPrefix: @"."])
                    [fragments addObject: name];
            }
        }
        expect([fragments isEqualToSet: [NSSet setWithArray: first]], "the names of the font URLs");

        NSString *scratch = [NSString stringWithUTF8String: argv[2]];
        NSString *path = [[NSString stringWithUTF8String: argv[1]]
                stringByAppendingPathComponent: @"DarlingVerticalTest.ttf"];
        NSData *fixture = [NSData dataWithContentsOfFile: path];
        expect(fixture != nil, "read the fixture");
        NSString *name = @"DarlingVerticalTest-Regular";
        NSString *small = @"aarlingverticaltest-Regular";
        NSString *hidden = @".DarlingDotNameTest-Regular";
        NSURL *url = writeCopy(fixture, scratch, @"plain.ttf", @"DarlingVerticalTest");
        NSURL *twin = writeCopy(fixture, scratch, @"twin.ttf", @"DarlingVerticalTest");
        NSURL *smallURL = writeCopy(fixture, scratch, @"small.ttf", @"aarlingverticaltest");
        NSURL *hiddenURL = writeCopy(fixture, scratch, @"hidden.ttf", @".DarlingDotNameTest");

        expect(occurrences(name) == 0, "the fixture is not installed");
        expect(registerURL(url) && occurrences(name) == 1, "a registered font is listed");
        expect([names() count] == [first count] + 1, "one more name");
        expect(registerURL(hiddenURL) && occurrences(hidden) == 0 && [names() count] == [first count] + 1,
               "a registered name starting with a period is not listed");
        expect(registerURL(smallURL) && occurrences(small) == 1, "a registered name in small letters is listed");
        expectSorted("sorted with registered fonts");
        expect(registerURL(twin) && occurrences(name) == 1, "a second file of the same name does not repeat it");
        expect(unregisterURL(twin) && occurrences(name) == 1, "the name stays while one file has it");
        expect(unregisterURL(smallURL) && unregisterURL(hiddenURL) && unregisterURL(url), "unregistered");
        expect([names() isEqualToArray: first], "the first answer again");

        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) fixture);
        CGFontRef graphics = CGFontCreateWithDataProvider(provider);
        expect(CTFontManagerRegisterGraphicsFont(graphics, NULL), "registered the graphics font");
        expect([names() isEqualToArray: first], "a graphics font is not listed");
        CTFontManagerUnregisterGraphicsFont(graphics, NULL);
        CGFontRelease(graphics);
        CGDataProviderRelease(provider);
    }
    if (failures == 0)
        printf("PASS: CTFontManagerCopyAvailablePostScriptNames\n");
    return failures != 0;
}
