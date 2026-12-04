// +[NSFontFamily fontFamilyWithTypefaceName:] finds the family that lists a typeface name. A name that no
// family lists, such as the system font's, used to be compared with the name of every installed typeface on
// every lookup, which made each change of the system font's traits (bold, italic) slower the more fonts were
// installed. The families are now indexed by typeface name.
//
// This test counts the work instead of timing it: it asks a typeface that it put into a family how often its
// name was read while names that no family lists were looked up. The answer must not depend on how many
// families and typefaces are installed, and the results must stay right when families and typefaces are
// added later.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

// Cocotron's NSFontFamily and NSFontTypeface (AppKit/NSFontFamily.h, AppKit/NSFontTypeface.h).
@protocol FontFamily
+ (id) fontFamilyWithName: (NSString *) name;
+ (id) fontFamilyWithTypefaceName: (NSString *) name;
+ (id) fontFamilyForFontName: (NSString *) name;
- (NSString *) name;
- (void) addTypeface: (id) typeface;
- (id) typefaceWithName: (NSString *) name;
@end
@protocol FontTypeface
- initWithName: (NSString *) name traitName: (NSString *) traitName traits: (NSFontTraitMask) traits;
- (NSString *) name;
@end

static int failures;

static void expect(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message);
        failures++;
    }
}

static id countedTypeface;
static volatile long nameReads;
static IMP originalName;

static NSString *countingName(id self, SEL _cmd) {
    if (self == countedTypeface)
        __sync_fetch_and_add(&nameReads, 1);
    return ((NSString * (*) (id, SEL)) originalName)(self, _cmd);
}

static Class familyClass;

static void *lookupThread(void *argument) {
    @autoreleasepool {
        for (int i = 0; i < 200; i++) {
            @autoreleasepool {
                NSString *unlisted = [NSString stringWithFormat: @"Thread-Unlisted-%d-%d", (int) (long) argument, i];
                [(id<FontFamily>) familyClass fontFamilyWithTypefaceName: unlisted];
                id family = [(id<FontFamily>) familyClass fontFamilyWithTypefaceName: @"LookupCostTest-Counted"];
                if (family == nil)
                    __sync_fetch_and_add(&nameReads, 1000000);
                // adding typefaces to a family while other threads look names up
                if (i % 50 == 0) {
                    id extra = [[(id<FontTypeface>) NSClassFromString(@"NSFontTypeface") alloc]
                            initWithName: [NSString stringWithFormat: @"LookupCostTest-Thread-%d-%d", (int) (long) argument, i]
                               traitName: @"Added"
                                  traits: 0];
                    [[(id<FontFamily>) familyClass fontFamilyWithName: @"LookupCostTest Family"] addTypeface: extra];
                    [extra release];
                }
            }
        }
    }
    return NULL;
}

int main(void) {
    @autoreleasepool {
        NSFontManager *fm = [NSFontManager sharedFontManager];
        familyClass = NSClassFromString(@"NSFontFamily");
        Class typefaceClass = NSClassFromString(@"NSFontTypeface");
        expect(familyClass != Nil && typefaceClass != Nil, "NSFontFamily and NSFontTypeface exist");
        if (failures)
            return 1;

        // The system font is listed by no family, its bold and italic versions are installed faces.
        NSFont *system = [NSFont systemFontOfSize: 13];
        NSFont *bold = [fm convertFont: system toHaveTrait: NSBoldFontMask];
        NSFont *italic = [fm convertFont: system toHaveTrait: NSItalicFontMask];
        expect(bold != nil && ![[bold fontName] isEqualToString: [system fontName]], "the bold system font has its own face");
        expect(italic != nil && ![[italic fontName] isEqualToString: [system fontName]], "the italic system font has its own face");
        printf("%lu families\n", (unsigned long) [[fm availableFontFamilies] count]);

        // A family of our own whose only typeface counts the reads of its name.
        id family = [(id<FontFamily>) familyClass fontFamilyWithName: @"LookupCostTest Family"];
        expect(family != nil, "a family is made for a new name");
        id face = [[(id<FontTypeface>) [typefaceClass alloc] initWithName: @"LookupCostTest-Counted"
                                                                traitName: @"Counted"
                                                                   traits: 0] autorelease];
        [(id<FontFamily>) family addTypeface: face];
        countedTypeface = face;
        Method nameMethod = class_getInstanceMethod(typefaceClass, @selector(name));
        originalName = method_setImplementation(nameMethod, (IMP) countingName);

        // The first lookup of an unlisted name may read every typeface once (it builds the index).
        [(id<FontFamily>) familyClass fontFamilyWithTypefaceName: @"LookupCostTest-Unlisted"];
        nameReads = 0;
        const int lookups = 200;
        for (int i = 0; i < lookups; i++) {
            @autoreleasepool {
                NSString *unlisted = [NSString stringWithFormat: @"LookupCostTest-Unlisted-%d", i];
                // (the font system may still resolve such a name to a family: only the work is counted here)
                [(id<FontFamily>) familyClass fontFamilyWithTypefaceName: unlisted];
            }
        }
        for (int i = 0; i < lookups; i++) {
            [fm convertFont: system toHaveTrait: NSItalicFontMask];
            [fm convertFont: system toHaveTrait: NSBoldFontMask];
        }
        printf("name of the counted typeface read %ld times by %d lookups of unlisted names and %d trait changes\n",
               nameReads, lookups, 2 * lookups);
        // Reading every typeface of every family on each lookup would read it at least once per lookup.
        expect(nameReads < lookups / 4,
               "looking up names no family lists does not read the typeface names of every family each time");

        // The answers stay right.
        expect([(id<FontFamily>) familyClass fontFamilyWithTypefaceName: @"LookupCostTest-Counted"] == family,
               "a typeface of a family is found in its family");
        expect([(id<FontFamily>) familyClass fontFamilyWithTypefaceName: [bold fontName]] != nil,
               "an installed face is found in a family");
        expect([[(id<FontFamily>) familyClass fontFamilyWithTypefaceName: [bold fontName]] typefaceWithName: [bold fontName]] != nil,
               "the family of an installed face lists it");

        // A typeface added after lookups is found, and the first family that lists a name keeps it.
        NSString *added = @"LookupCostTest-Added";
        id other = [(id<FontFamily>) familyClass fontFamilyWithName: @"LookupCostTest Other Family"];
        [(id<FontFamily>) familyClass fontFamilyWithTypefaceName: added];
        [(id<FontFamily>) family addTypeface: [[(id<FontTypeface>) [typefaceClass alloc] initWithName: added
                                                                                           traitName: @"Added"
                                                                                              traits: 0] autorelease]];
        expect([(id<FontFamily>) familyClass fontFamilyWithTypefaceName: added] == family,
               "a typeface added after a lookup is found in its family");
        [(id<FontFamily>) other addTypeface: [[(id<FontTypeface>) [typefaceClass alloc] initWithName: added
                                                                                          traitName: @"Added"
                                                                                             traits: 0] autorelease]];
        expect([(id<FontFamily>) familyClass fontFamilyWithTypefaceName: added] == family,
               "the first family that lists a name keeps it when a later one lists it too");
        NSString *laterOnly = @"LookupCostTest-LaterOnly";
        [(id<FontFamily>) familyClass fontFamilyWithTypefaceName: laterOnly];
        [(id<FontFamily>) other addTypeface: [[(id<FontTypeface>) [typefaceClass alloc] initWithName: laterOnly
                                                                                           traitName: @"Later"
                                                                                              traits: 0] autorelease]];
        expect([(id<FontFamily>) familyClass fontFamilyWithTypefaceName: laterOnly] == other,
               "a typeface added to a second family after a lookup is found there");

        // Lookups and additions from several threads at once.
        nameReads = 0;
        pthread_t threads[6];
        for (long t = 0; t < 6; t++)
            pthread_create(&threads[t], NULL, lookupThread, (void *) t);
        for (int t = 0; t < 6; t++)
            pthread_join(threads[t], NULL);
        expect(nameReads < 1000000, "lookups from several threads give the right answers while typefaces are added");
        expect([(id<FontFamily>) familyClass fontFamilyWithTypefaceName: @"LookupCostTest-Thread-3-100"] == family,
               "a typeface added by a thread is found");

        method_setImplementation(nameMethod, originalName);
    }

    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
