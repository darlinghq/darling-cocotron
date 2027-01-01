// CFLAGS: -framework CoreText -framework Foundation
// Usage: coretext-font-priority tests/coretext-color-font-fallback-fonts/DarlingFallbackOutline.ttf (a font no system has)
// kCTFontPriorityAttribute says where the font of a descriptor comes from. The answers are those of macOS
// 26.7.3, where this program passes too.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;

// expected is 0 for no value
static void expect(const char *what, CTFontDescriptorRef descriptor, long long expected)
{
    long long value = 0;
    CFNumberRef number = descriptor == NULL ? NULL : CTFontDescriptorCopyAttribute(descriptor, kCTFontPriorityAttribute);
    if (number != NULL)
        CFNumberGetValue(number, kCFNumberLongLongType, &value);
    if (descriptor == NULL || value != expected) {
        printf("FAIL: %s: got %lld, expected %lld\n", what, value, expected);
        failures++;
    }
    if (number != NULL)
        CFRelease(number);
}

static void expectAttributes(const char *what, NSDictionary *attributes, long long expected)
{
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes);
    expect(what, descriptor, expected);
    CFRelease(descriptor);
}

static NSArray *availableFonts(void)
{
    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    NSArray *fonts = [(NSArray *) CTFontCollectionCreateMatchingFontDescriptors(collection) autorelease];
    CFRelease(collection);
    return fonts;
}

static void testInstalled(void)
{
    NSArray *fonts = availableFonts();
    if ([fonts count] == 0) {
        printf("FAIL: no fonts\n");
        failures++;
        return;
    }
    for (id font in fonts)
        expect("an installed font", (CTFontDescriptorRef) font, kCTFontPrioritySystem);

    CTFontDescriptorRef first = (CTFontDescriptorRef) [fonts objectAtIndex: 0];
    CFNumberRef number = CTFontDescriptorCopyAttribute(first, kCTFontPriorityAttribute);
    if (number == NULL || CFGetTypeID(number) != CFNumberGetTypeID() || CFNumberGetType(number) != kCFNumberSInt64Type) {
        printf("FAIL: the priority is not a 64-bit integer number\n");
        failures++;
    }
    if (number != NULL)
        CFRelease(number);
    NSDictionary *attributes = [(NSDictionary *) CTFontDescriptorCopyAttributes(first) autorelease];
    if ([attributes objectForKey: (id) kCTFontPriorityAttribute] != nil) {
        printf("FAIL: the attributes of a font list its priority\n");
        failures++;
    }

    CTFontRef system = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12, NULL);
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(system);
    expect("the system font", descriptor, kCTFontPrioritySystem);
    CFRelease(descriptor);
    CFRelease(system);
    expectAttributes("a font by name", @{(id) kCTFontNameAttribute: @"Helvetica"}, kCTFontPrioritySystem);
    expectAttributes("a font by family", @{(id) kCTFontFamilyNameAttribute: @"Helvetica"}, kCTFontPrioritySystem);
    expectAttributes("no attributes", @{}, kCTFontPrioritySystem);
    expectAttributes("a name that no font has", @{(id) kCTFontNameAttribute: @"NoSuchFont"}, 0);
    expectAttributes("a priority of its own", @{(id) kCTFontNameAttribute: @"Helvetica", (id) kCTFontPriorityAttribute: @5}, 5);
}

static void testRegistered(NSURL *url)
{
    NSArray *read = [(NSArray *) CTFontManagerCreateFontDescriptorsFromURL((CFURLRef) url) autorelease];
    expect("a font read from a file", (CTFontDescriptorRef) [read firstObject], kCTFontPriorityProcess);
    CTFontDescriptorRef data = CTFontManagerCreateFontDescriptorFromData((CFDataRef) [NSData dataWithContentsOfURL: url]);
    expect("a font made from data", data, kCTFontPriorityProcess);
    NSString *name = [(NSString *) CTFontDescriptorCopyAttribute(data, kCTFontNameAttribute) autorelease];
    CFRelease(data);
    expectAttributes("the name of a font that is not registered", @{(id) kCTFontNameAttribute: name}, 0);

    struct { CTFontManagerScope scope; long long priority; const char *name; } scopes[] = {
        {kCTFontManagerScopeProcess, kCTFontPriorityProcess, "process"},
        {kCTFontManagerScopeUser, kCTFontPriorityDynamic, "user"},
        {kCTFontManagerScopeSession, kCTFontPriorityDynamic, "session"},
    };
    for (int i = 0; i < 3; i++) {
        if (!CTFontManagerRegisterFontsForURL((CFURLRef) url, scopes[i].scope, NULL)) {
            printf("FAIL: the font is not registered, scope %s\n", scopes[i].name);
            failures++;
            continue;
        }
        BOOL listed = NO;
        for (id font in availableFonts()) {
            NSString *listedName = [(NSString *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) font, kCTFontNameAttribute) autorelease];
            if (![listedName isEqualToString: name])
                continue;
            listed = YES;
            expect(scopes[i].name, (CTFontDescriptorRef) font, scopes[i].priority);
        }
        if (!listed) {
            printf("FAIL: the font is not listed, scope %s\n", scopes[i].name);
            failures++;
        }
        // By name macOS gives the process priority for the other two scopes as well, in the process that registered it.
        if (scopes[i].scope == kCTFontManagerScopeProcess)
            expectAttributes("a registered font by name", @{(id) kCTFontNameAttribute: name}, kCTFontPriorityProcess);
        CTFontManagerUnregisterFontsForURL((CFURLRef) url, scopes[i].scope, NULL);
    }
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc != 2) {
            printf("usage: %s FONT_FILE\n", argv[0]);
            return 2;
        }
        testInstalled();
        testRegistered([NSURL fileURLWithPath: [NSString stringWithUTF8String: argv[1]]]);
    }
    if (failures == 0)
        printf("PASS: coretext-font-priority\n");
    return failures != 0;
}
