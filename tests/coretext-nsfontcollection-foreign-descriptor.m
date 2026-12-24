// NSFontCollection, used without AppKit, must not build its descriptors with an NSFontDescriptor class that CoreText
// cannot read back: such a descriptor is read as having no attributes, so the query for a language no font supports
// would match every font. The class here stands for such a foreign one; AppKit must never be loaded.
// Build, linking neither CoreText nor AppKit:
//     clang -framework Foundation -framework CoreFoundation coretext-nsfontcollection-foreign-descriptor.m
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <string.h>

@interface NSFontDescriptor : NSObject
+ (id) fontDescriptorWithFontAttributes: (NSDictionary *) attributes;
@end

@implementation NSFontDescriptor
+ (id) fontDescriptorWithFontAttributes: (NSDictionary *) attributes {
    return [[[self alloc] init] autorelease];
}
@end

@interface NSObject (FontCollectionUnderTest)
+ (id) fontCollectionWithLocale: (NSLocale *) locale;
- (NSArray *) matchingDescriptors;
- (NSArray *) queryDescriptors;
@end

#define CHECK(c, what) \
    do { if (!(c)) { printf("FAIL: coretext-nsfontcollection-foreign-descriptor: %s\n", what); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        CHECK(dlopen("/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText", RTLD_NOW) != NULL,
              "CoreText does not load");
        Class collectionClass = objc_getClass("NSFontCollection");
        CHECK(collectionClass != Nil && strstr(class_getImageName(collectionClass), "CoreText.framework") != NULL,
              "CoreText has no NSFontCollection");
        CHECK(objc_getClass("NSFontDescriptor") == [NSFontDescriptor class] && objc_getClass("NSApplication") == Nil,
              "AppKit is loaded");

        NSString *identifiers[] = {@"en_US", @"zz_ZZ"};
        for (int i = 0; i < 2; i++) {
            NSLocale *locale = [[[NSLocale alloc] initWithLocaleIdentifier: identifiers[i]] autorelease];
            id collection = [collectionClass fontCollectionWithLocale: locale];
            NSArray *queries = [collection queryDescriptors];
            NSArray *matches = [collection matchingDescriptors];
            CHECK([queries count] == 1, "the locale did not become one query");
            CHECK(i == 0 ? [matches count] > 0 : [matches count] == 0,
                  i == 0 ? "en_US matches nothing" : "zz_ZZ matches fonts");
            NSMutableArray *descriptors = [NSMutableArray arrayWithArray: queries];
            [descriptors addObjectsFromArray: matches];
            for (id descriptor in descriptors)
                CHECK(![descriptor isKindOfClass: [NSFontDescriptor class]], "a descriptor of the foreign class");
        }
    }
    printf("PASS: coretext-nsfontcollection-foreign-descriptor\n");
    return 0;
}
