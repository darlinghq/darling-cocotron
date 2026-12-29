// Copyright (C) 2026 Lubos Dolezel
//
// CTFontCopyFeatures of a font with AAT tables. The keys are the documented ones; the values were also checked on Mac OS X
// 10.14.4, and the quirk_ check is what the documentation does not say. Argument: the directory font-features.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, what) do { if (!(cond)) { printf("FAIL %s\n", what); ++failures; } } while (0)

static CTFontRef load(const char *directory, const char *name)
{
    NSString *path = [NSString stringWithFormat: @"%s/%s.ttf", directory, name];
    CTFontManagerRegisterFontsForURL((CFURLRef) [NSURL fileURLWithPath: path], kCTFontManagerScopeProcess, NULL);
    return CTFontCreateWithName((CFStringRef) [NSString stringWithFormat: @"%s-Regular", name], 100, NULL);
}

static int number(NSDictionary *dictionary, id key)
{
    return [[dictionary objectForKey: key] intValue];
}

// "type[exclusive]:selector[*],..." with a star on the default selectors
static NSString *describe(NSArray *features)
{
    NSMutableString *text = [NSMutableString string];
    for (NSDictionary *feature in features) {
        [text appendFormat: @"%d%s:", number(feature, (id) kCTFontFeatureTypeIdentifierKey),
                            [[feature objectForKey: (id) kCTFontFeatureTypeExclusiveKey] boolValue] ? "x" : ""];
        for (NSDictionary *selector in [feature objectForKey: (id) kCTFontFeatureTypeSelectorsKey])
            [text appendFormat: @"%d%s,", number(selector, (id) kCTFontFeatureSelectorIdentifierKey),
                                [[selector objectForKey: (id) kCTFontFeatureSelectorDefaultKey] boolValue] ? "*" : ""];
        [text appendString: @" "];
    }
    return text;
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    if (argc < 2) {
        printf("FAIL no font directory given\n");
        return 1;
    }
    CTFontRef font = load(argv[1], "DarlingFeatureTest"), other = load(argv[1], "DarlingDefaultTest");

    NSArray *features = (NSArray *) CTFontCopyFeatures(font);
    NSString *described = describe(features);
    CHECK([described isEqualToString: @"1:2*,4, 6x:0,1*, 10x:0*,1,2, 35:2,4, "], [described UTF8String]);
    NSDictionary *spacing = [features objectAtIndex: 1];
    CHECK([[spacing objectForKey: (id) kCTFontFeatureTypeNameKey] isEqual: @"Number Spacing"], "name of a type");
    NSDictionary *monospaced = [[spacing objectForKey: (id) kCTFontFeatureTypeSelectorsKey] objectAtIndex: 0];
    CHECK([[monospaced objectForKey: (id) kCTFontFeatureSelectorNameKey] isEqual: @"Monospaced Numbers"],
          "name of a selector");
    [features release];

    features = (NSArray *) CTFontCopyFeatures(other);
    described = describe(features);
    CHECK([described isEqualToString: @"1:2,4*, 6x:0*,1, 10x:0*,1,2, 35:2,4*, "],
          "quirk_default_selectors_from_morx");
    [features release];

    CTFontRef none = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    CFDataRef table = CTFontCopyTable(none, 'feat', 0), substitutions = CTFontCopyTable(none, 'GSUB', 0);
    if (table == NULL && substitutions == NULL)
        CHECK(CTFontCopyFeatures(none) == NULL, "a font without features");

    CFRelease(none);
    CFRelease(font);
    CFRelease(other);
    if (failures == 0)
        printf("PASS\n");
    [pool drain];
    return failures ? 1 : 0;
}
