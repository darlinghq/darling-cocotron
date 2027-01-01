// NSFontCollection and NSMutableFontCollection, with their constants, are defined by CoreText, as the macOS SDK's
// CoreText.tbd lists them: they work in a program that loads CoreText alone, and a program that loads AppKit finds
// the same ones there.
// Build, linking neither CoreText nor AppKit:
//     clang -framework Foundation -framework CoreFoundation coretext-nsfontcollection.m
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <string.h>

// The messages the test sends; the classes are found at run time.
@interface NSObject (FontCollectionUnderTest)
+ (id) fontCollectionWithDescriptors: (NSArray *) descriptors;
+ (id) fontCollectionWithAllAvailableDescriptors;
+ (id) fontCollectionWithLocale: (NSLocale *) locale;
+ (id) fontCollectionWithName: (NSString *) name;
+ (BOOL) showFontCollection: (id) collection withName: (NSString *) name visibility: (NSUInteger) visibility error: (NSError **) error;
+ (BOOL) hideFontCollectionWithName: (NSString *) name visibility: (NSUInteger) visibility error: (NSError **) error;
- (NSArray *) matchingDescriptors;
- (NSArray *) queryDescriptors;
- (void) addQueryForDescriptors: (NSArray *) descriptors;
- (void) removeQueryForDescriptors: (NSArray *) descriptors;
@end

static const char *const constantNames[] = {
    "NSFontCollectionIncludeDisabledFontsOption", "NSFontCollectionRemoveDuplicatesOption",
    "NSFontCollectionDisallowAutoActivationOption", "NSFontCollectionAllFonts", "NSFontCollectionUser",
    "NSFontCollectionFavorites", "NSFontCollectionRecentlyUsed", "NSFontCollectionDidChangeNotification",
    "NSFontCollectionActionKey", "NSFontCollectionNameKey", "NSFontCollectionOldNameKey",
    "NSFontCollectionVisibilityKey", "NSFontCollectionWasShown", "NSFontCollectionWasHidden",
    "NSFontCollectionWasRenamed",
};
#define CONSTANT_COUNT (sizeof constantNames / sizeof constantNames[0])

#define CHECK(c, what) do { if (!(c)) { printf("FAIL: coretext-nsfontcollection: %s\n", what); return 1; } } while (0)

typedef CFTypeRef (*CreateWithAttributes)(CFDictionaryRef);
typedef CFTypeRef (*CopyAttribute)(CFTypeRef, CFStringRef);
typedef CFDictionaryRef (*CopyAttributes)(CFTypeRef);

int main(void) {
    @autoreleasepool {
        void *coreText = dlopen("/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText", RTLD_NOW);
        CHECK(coreText != NULL, "CoreText does not load");

        void *constants[CONSTANT_COUNT];
        for (size_t i = 0; i < CONSTANT_COUNT; i++) {
            constants[i] = dlsym(coreText, constantNames[i]);
            CHECK(constants[i] != NULL && *(id *) constants[i] != nil, constantNames[i]);
        }

        Class collectionClass = objc_getClass("NSFontCollection");
        Class mutableClass = objc_getClass("NSMutableFontCollection");
        CHECK(collectionClass != Nil && mutableClass != Nil, "the classes are missing");
#if __OBJC2__
        CHECK(dlsym(coreText, "OBJC_CLASS_$_NSFontCollection") == (void *) collectionClass &&
              dlsym(coreText, "OBJC_CLASS_$_NSMutableFontCollection") == (void *) mutableClass,
              "the class symbols are not CoreText's");
        CHECK(dlsym(coreText, "OBJC_METACLASS_$_NSFontCollection") == (void *) object_getClass(collectionClass) &&
              dlsym(coreText, "OBJC_METACLASS_$_NSMutableFontCollection") == (void *) object_getClass(mutableClass),
              "the metaclass symbols are not CoreText's");
#endif
        CHECK(strstr(class_getImageName(collectionClass), "CoreText.framework") != NULL &&
              strstr(class_getImageName(mutableClass), "CoreText.framework") != NULL,
              "the classes are defined outside CoreText");
        CHECK(objc_getClass("NSApplication") == Nil, "AppKit is loaded");

        CreateWithAttributes createDescriptor = (CreateWithAttributes) dlsym(coreText, "CTFontDescriptorCreateWithAttributes");
        CopyAttribute copyAttribute = (CopyAttribute) dlsym(coreText, "CTFontDescriptorCopyAttribute");
        CopyAttributes copyAttributes = (CopyAttributes) dlsym(coreText, "CTFontDescriptorCopyAttributes");
        CFStringRef *familyKey = (CFStringRef *) dlsym(coreText, "kCTFontFamilyNameAttribute");
        CHECK(createDescriptor != NULL && copyAttribute != NULL && copyAttributes != NULL && familyKey != NULL,
              "the CTFontDescriptor functions are missing");

        id all = [collectionClass fontCollectionWithAllAvailableDescriptors];
        NSArray *matches = [all matchingDescriptors];
        CHECK([matches count] > 0, "no fonts");
        for (id match in matches) {
            id family = [(id) copyAttribute((CFTypeRef) match, *familyKey) autorelease];
            CHECK(family != nil, "a match without a family name");
        }

        NSLocale *english = [[[NSLocale alloc] initWithLocaleIdentifier: @"en_US"] autorelease];
        CHECK([[[collectionClass fontCollectionWithLocale: english] matchingDescriptors] count] > 0, "no English fonts");

        id helvetica = [(id) createDescriptor((CFDictionaryRef) [NSDictionary dictionaryWithObject: @"Helvetica"
                                                                                            forKey: (NSString *) *familyKey]) autorelease];
        id mutable = [[[collectionClass fontCollectionWithDescriptors: [NSArray array]] mutableCopy] autorelease];
        CHECK([mutable isKindOfClass: mutableClass], "the mutable copy is not mutable");
        [mutable addQueryForDescriptors: [NSArray arrayWithObject: helvetica]];
        [mutable addQueryForDescriptors: [NSArray arrayWithObject: helvetica]];
        CHECK([[mutable queryDescriptors] count] == 1, "the query was not added once");
        NSUInteger count = [[mutable matchingDescriptors] count];
        CHECK(count > 0, "the query matches nothing");

        NSData *archive = [NSKeyedArchiver archivedDataWithRootObject: mutable];
        id restored = [NSKeyedUnarchiver unarchiveObjectWithData: archive];
        CHECK([restored isKindOfClass: collectionClass], "the archive does not restore a collection");
        CHECK([[restored queryDescriptors] count] == 1 && [[restored matchingDescriptors] count] == count,
              "the restored collection differs");
        id attributes = [(id) copyAttributes((CFTypeRef) [[restored queryDescriptors] objectAtIndex: 0]) autorelease];
        CHECK([[attributes objectForKey: (NSString *) *familyKey] isEqual: @"Helvetica"], "the restored query differs");

        NSString *name = @"coretext-nsfontcollection test";
        NSError *error = nil;
        CHECK([collectionClass showFontCollection: mutable withName: name visibility: 1 error: &error], "show failed");
        CHECK([[[collectionClass fontCollectionWithName: name] matchingDescriptors] count] == count, "look-up failed");
        CHECK([collectionClass hideFontCollectionWithName: name visibility: 1 error: &error], "hide failed");
        CHECK([collectionClass fontCollectionWithName: name] == nil, "found after hiding");

        [mutable removeQueryForDescriptors: [NSArray arrayWithObject: helvetica]];
        CHECK([[mutable queryDescriptors] count] == 0 && [mutable matchingDescriptors] == nil, "the query was not removed");

        void *appKit = dlopen("/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit", RTLD_NOW);
        CHECK(appKit != NULL, "AppKit does not load");
        for (size_t i = 0; i < CONSTANT_COUNT; i++)
            CHECK(dlsym(appKit, constantNames[i]) == constants[i], constantNames[i]);
#if __OBJC2__
        CHECK(dlsym(appKit, "OBJC_CLASS_$_NSFontCollection") == (void *) collectionClass &&
              dlsym(appKit, "OBJC_CLASS_$_NSMutableFontCollection") == (void *) mutableClass,
              "AppKit has other classes");
#endif
        Class descriptorClass = objc_getClass("NSFontDescriptor");
        matches = [all matchingDescriptors];
        CHECK(descriptorClass != Nil && [matches count] > 0, "no NSFontDescriptor matches");
        for (id match in matches)
            CHECK([match isKindOfClass: descriptorClass], "a match is not an NSFontDescriptor");
    }
    printf("PASS: coretext-nsfontcollection\n");
    return 0;
}
