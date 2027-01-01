// Copyright (C) 2026 Lubos Dolezel
//
// CTFontManagerRegisterFontsForURL(s), CTFontManagerUnregisterFontsForURLs, ATSApplicationFontsPath and UIAppFonts.
// Usage: coretext-font-manager-register-url FIXTURE_DIRECTORY SCRATCH_DIRECTORY
// FIXTURE_DIRECTORY holds DarlingVerticalTest.ttf (generate-vertical-font.py), a font no system
// has installed. Error codes: black-box observation on macOS 26.7.3.
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static BOOL fontResolves(void) {
    CTFontRef font = CTFontCreateWithName(CFSTR("DarlingVerticalTest-Regular"), 20, NULL);
    CFStringRef name = CTFontCopyPostScriptName(font);
    BOOL found = name != NULL && CFEqual(name, CFSTR("DarlingVerticalTest-Regular"));
    if (name != NULL) CFRelease(name);
    CFRelease(font);
    return found;
}

static bool registerPath(NSString *path, CFErrorRef *error) {
    return CTFontManagerRegisterFontsForURL((CFURLRef) [NSURL fileURLWithPath: path],
                                            kCTFontManagerScopeProcess, error);
}

static void expectError(CFErrorRef error, CFIndex code, const char *what) {
    expect(error != NULL, what);
    if (error == NULL) return;
    expect(CFEqual(CFErrorGetDomain(error), kCTFontManagerErrorDomain), what);
    expect(CFErrorGetCode(error) == code, what);
    NSDictionary *info = (NSDictionary *) CFErrorCopyUserInfo(error);
    expect([[info objectForKey: (NSString *) kCTFontManagerErrorFontURLsKey] count] == 1, what);
    [info release];
    CFRelease(error);
}

// The array forms: false as soon as one URL fails, with and without an errors array, and the
// other URLs are still handled. FONT is registered on entry and on return.
static void arrayForms(NSString *font, NSString *missing) {
    CFArrayRef one = (CFArrayRef) @[ [NSURL fileURLWithPath: font] ];
    CFArrayRef both = (CFArrayRef) @[ [NSURL fileURLWithPath: font], [NSURL fileURLWithPath: missing] ];
    CFArrayRef errors = NULL;

    expect(!CTFontManagerUnregisterFontsForURLs(both, kCTFontManagerScopeProcess, NULL),
           "unregister with a failure and no errors array");
    expect(!CTFontManagerUnregisterFontsForURLs(one, kCTFontManagerScopeProcess, &errors),
           "the other URL was unregistered");
    expect(errors != NULL && CFArrayGetCount(errors) == 1, "one unregistration error");
    if (errors != NULL) CFRelease(errors);
    errors = NULL;

    expect(!CTFontManagerRegisterFontsForURLs(both, kCTFontManagerScopeProcess, NULL),
           "register with a failure and no errors array");
    expect(!CTFontManagerRegisterFontsForURLs(both, kCTFontManagerScopeProcess, &errors),
           "register with failures");
    expect(errors != NULL && CFArrayGetCount(errors) == 2, "the other URL was registered: two errors");
    if (errors != NULL) CFRelease(errors);
    errors = NULL;

    expect(CTFontManagerUnregisterFontsForURLs(one, kCTFontManagerScopeProcess, &errors), "unregister the array");
    expect(errors == NULL, "no errors array on success");
    expect(CTFontManagerRegisterFontsForURLs(one, kCTFontManagerScopeProcess, &errors), "register the array");
    expect(errors == NULL, "no errors array on success");
    expect(fontResolves(), "a font registered through the array form is found");
}

// The test re-runs itself inside a bundle whose Info.plist names the font under KEY.
static int bundleCase(NSString *fixture, NSString *scratch, const char *self, NSString *key, id value) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *app = [scratch stringByAppendingPathComponent: @"Fonts.app"];
    [fm removeItemAtPath: app error: NULL];
    NSString *macos = [app stringByAppendingPathComponent: @"Contents/MacOS"];
    NSString *resources = [app stringByAppendingPathComponent: @"Contents/Resources/AppFonts"];
    [fm createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: resources withIntermediateDirectories: YES attributes: nil error: NULL];
    NSString *exe = [macos stringByAppendingPathComponent: @"probe"];
    BOOL copiedExe = [fm copyItemAtPath: [NSString stringWithUTF8String: self] toPath: exe error: NULL];
    expect(copiedExe, "copy executable");
    BOOL copiedFont = [fm copyItemAtPath: [fixture stringByAppendingPathComponent: @"DarlingVerticalTest.ttf"]
                                  toPath: [resources stringByAppendingPathComponent: @"DarlingVerticalTest.ttf"]
                                   error: NULL];
    expect(copiedFont, "copy font");
    NSDictionary *info = @{ @"CFBundleExecutable": @"probe", @"CFBundleIdentifier": @"test.fonts",
                            @"CFBundlePackageType": @"APPL",
                            key: value };
    BOOL wrotePlist = [info writeToFile: [app stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: NO];
    expect(wrotePlist, "write Info.plist");
    if (!copiedExe || !copiedFont || !wrotePlist)
        return 1;
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath: exe];
    [task setArguments: @[ @"bundle-child" ]];
    [task launch];
    [task waitUntilExit];
    expect([task terminationStatus] == 0, [[NSString stringWithFormat: @"a font in %@ is registered at launch", key] UTF8String]);
    [task release];
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 2 && strcmp(argv[1], "bundle-child") == 0)
            return fontResolves() ? 0 : 1;
        if (argc != 3) return 2;
        NSString *fixture = [NSString stringWithUTF8String: argv[1]];
        NSString *scratch = [NSString stringWithUTF8String: argv[2]];
        NSString *font = [fixture stringByAppendingPathComponent: @"DarlingVerticalTest.ttf"];
        NSString *junk = [scratch stringByAppendingPathComponent: @"junk.ttf"];
        [@"not a font" writeToFile: junk atomically: NO encoding: NSUTF8StringEncoding error: NULL];

        expect(!fontResolves(), "the fixture font is not installed");

        CFErrorRef error = NULL;
        expect(!registerPath([scratch stringByAppendingPathComponent: @"missing.ttf"], &error), "missing file fails");
        expectError(error, kCTFontManagerErrorFileNotFound, "missing file: file-not-found");
        error = NULL;
        expect(!registerPath(junk, &error), "a file that is not a font fails");
        expectError(error, kCTFontManagerErrorUnrecognizedFormat, "junk: unrecognized-format");
        expect(!fontResolves(), "failed registrations register nothing");

        error = NULL;
        expect(registerPath(font, &error), "a font file registers");
        expect(error == NULL, "success leaves the error NULL");
        expect(fontResolves(), "the registered font is found by its PostScript name");

        error = NULL;
        expect(!registerPath(font, &error), "registering twice fails");
        expectError(error, kCTFontManagerErrorAlreadyRegistered, "twice: already-registered");

        expect(!CTFontManagerRegisterFontsForURL((CFURLRef) [NSURL URLWithString: @"http://example.invalid/a.ttf"],
                                                 kCTFontManagerScopeProcess, NULL), "NULL error is allowed");
        arrayForms(font, [scratch stringByAppendingPathComponent: @"missing.ttf"]);
        bundleCase(fixture, scratch, argv[0], @"ATSApplicationFontsPath", @"AppFonts");
        bundleCase(fixture, scratch, argv[0], @"UIAppFonts",
                   @[ @"", @42, @"AppFonts/DarlingVerticalTest.ttf", @"AppFonts/DarlingVerticalTest.ttf" ]);
    }
    if (failures == 0) puts("PASS");
    return failures ? 1 : 0;
}
