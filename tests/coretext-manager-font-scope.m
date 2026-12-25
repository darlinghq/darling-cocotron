// CFLAGS: -framework CoreText -framework Foundation
/* CTFontManagerGetScopeForURL answers, as measured on macOS 26.7.3: none for a file that is not installed or
 * registered, the registration's scope while registered (also once the file is deleted), user for an installed
 * font. Registering with scope none fails with -50. */
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CTFontManagerScope scopeOf(NSURL *url)
{
    return CTFontManagerGetScopeForURL((CFURLRef) url);
}

static BOOL registerURL(NSURL *url, CTFontManagerScope scope)
{
    return CTFontManagerRegisterFontsForURL((CFURLRef) url, scope, NULL);
}

static BOOL unregisterURL(NSURL *url)
{
    __block BOOL unregistered = NO;
    CTFontManagerUnregisterFontURLs((CFArrayRef) @[url], kCTFontManagerScopeProcess, ^bool(CFArrayRef errors, bool done) {
        unregistered = CFArrayGetCount(errors) == 0;
        return true;
    });
    return unregistered;
}

int main(void)
{
    @autoreleasepool {
        NSFileManager *files = [NSFileManager defaultManager];
        CTFontRef helvetica = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSURL *installed = nil;
        if (helvetica != NULL) {
            installed = [(NSURL *) CTFontCopyAttribute(helvetica, kCTFontURLAttribute) autorelease];
            CFRelease(helvetica);
        }
        if (![installed isFileURL]) {
            printf("FAIL: coretext-manager-font-scope: no Helvetica font file\n");
            return 1;
        }

        // Without symlinks, so that only the ones made here are followed.
        char temporary[PATH_MAX];
        if (realpath([NSTemporaryDirectory() fileSystemRepresentation], temporary) == NULL) {
            printf("FAIL: coretext-manager-font-scope: no temporary directory\n");
            return 1;
        }
        NSString *directory = [[NSString stringWithUTF8String: temporary] stringByAppendingPathComponent:
                [NSString stringWithFormat: @"font-scope-%d", getpid()]];
        NSString *linked = [directory stringByAppendingPathComponent: @"linked"];
        CHECK([files createDirectoryAtPath: linked withIntermediateDirectories: YES attributes: nil error: NULL]);
        NSString *extension = [[installed path] pathExtension];
        NSString *name = [NSString stringWithFormat: @"scope-%d.%@", getpid(), extension];
        NSURL *font = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent: name]];
        CHECK([files copyItemAtURL: installed toURL: font error: NULL]);

        CHECK(scopeOf(installed) == kCTFontManagerScopeUser);
        // The same file through a symlinked directory, and a name that differs in letter case only.
        NSString *alias = [directory stringByAppendingPathComponent: @"alias"];
        CHECK([files createSymbolicLinkAtPath: alias
                          withDestinationPath: [[installed path] stringByDeletingLastPathComponent]
                                        error: NULL]);
        CHECK(scopeOf([NSURL fileURLWithPath:
                [alias stringByAppendingPathComponent: [[installed path] lastPathComponent]]])
              == kCTFontManagerScopeUser);
        NSString *otherCase = [[[installed path] stringByDeletingLastPathComponent]
                stringByAppendingPathComponent: [[[installed path] lastPathComponent] uppercaseString]];
        if (![files fileExistsAtPath: otherCase])
            CHECK(scopeOf([NSURL fileURLWithPath: otherCase]) == kCTFontManagerScopeNone);

        NSString *text = [directory stringByAppendingPathComponent: @"text.ttf"];
        CHECK([@"not a font" writeToFile: text atomically: YES encoding: NSUTF8StringEncoding error: NULL]);
        CHECK(scopeOf([NSURL fileURLWithPath: text]) == kCTFontManagerScopeNone);
        CHECK(scopeOf([NSURL fileURLWithPath: @"/nonexistent/x.ttf"]) == kCTFontManagerScopeNone);
        NSURL *web = [NSURL URLWithString: [[installed absoluteString]
                stringByReplacingOccurrencesOfString: @"file://" withString: @"http://example.invalid"]];
        CHECK(web != nil && scopeOf(web) == kCTFontManagerScopeNone);
        // Foundation raises when it standardizes a path this long.
        NSString *longPath = [@"/" stringByPaddingToLength: 1100 withString: @"a" startingAtIndex: 0];
        CHECK(scopeOf([NSURL fileURLWithPath: longPath isDirectory: NO]) == kCTFontManagerScopeNone);
        CHECK(scopeOf(nil) == kCTFontManagerScopeNone);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);

        CTFontManagerScope scopes[] = {kCTFontManagerScopeProcess, kCTFontManagerScopeSession};
        for (int i = 0; i < 2; i++) {
            CHECK(registerURL(font, scopes[i]));
            CHECK(scopeOf(font) == scopes[i]);
            CHECK(unregisterURL(font));
            CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        }

        CFErrorRef error = NULL;
        CHECK(!CTFontManagerRegisterFontsForURL((CFURLRef) font, kCTFontManagerScopeNone, &error));
        CHECK(error != NULL && CFErrorGetCode(error) == -50);
        if (error != NULL)
            CFRelease(error);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);

        // A symlinked directory inside a registered one: installed, under the path it was found by.
        NSString *other = [directory stringByAppendingPathComponent: @"other"];
        CHECK([files createDirectoryAtPath: other withIntermediateDirectories: YES attributes: nil error: NULL]);
        CHECK([files copyItemAtPath: [font path] toPath: [other stringByAppendingPathComponent: name] error: NULL]);
        NSString *sub = [linked stringByAppendingPathComponent: @"sub"];
        // A relative target: fontconfig follows it on the host, where an absolute guest path leads nowhere.
        CHECK([files createSymbolicLinkAtPath: sub withDestinationPath: @"../other" error: NULL]);
        NSURL *folder = [NSURL fileURLWithPath: linked];
        CHECK(registerURL(folder, kCTFontManagerScopeProcess));
        CHECK(scopeOf([NSURL fileURLWithPath: [sub stringByAppendingPathComponent: name]]) == kCTFontManagerScopeUser);
        CHECK(unregisterURL(folder));

        CHECK(registerURL(font, kCTFontManagerScopeProcess));
        NSURL *fragment = [NSURL URLWithString:
                [[font absoluteString] stringByAppendingString: @"#postscript-name=Helvetica"]];
        CHECK(fragment != nil && scopeOf(fragment) == kCTFontManagerScopeProcess);
        CHECK([files removeItemAtURL: font error: NULL]);
        CHECK(scopeOf(font) == kCTFontManagerScopeProcess);
        CHECK(unregisterURL(font));

        // Every file that is listed as available has a scope.
        NSArray *urls = [(NSArray *) CTFontManagerCopyAvailableFontURLs() autorelease];
        CHECK([urls count] > 0);
        for (NSURL *url in urls) {
            if (scopeOf(url) == kCTFontManagerScopeNone) {
                fprintf(stderr, "no scope: %s\n", [[url absoluteString] UTF8String]);
                CHECK(!"every available font has a scope");
                break;
            }
        }

        CHECK([files removeItemAtPath: directory error: NULL]);
    }
    if (failures == 0)
        printf("PASS: coretext-manager-font-scope\n");
    return failures != 0;
}
