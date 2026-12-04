// The system font is named "San Francisco", which no installed family lists. Converting it to bold or italic looked its name up in
// every installed family, comparing it with the name of every installed typeface, so drawing bold or italic system text took longer
// the more fonts were installed. Converting the system font now takes about as long as converting a font that its family lists.
// The lookup must still see a typeface added to a family after an earlier lookup.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

// Cocotron's NSFontFamily and NSFontTypeface (AppKit/NSFontFamily.h, AppKit/NSFontTypeface.h).
@protocol FontFamily
+ (id) fontFamilyWithName: (NSString *) name;
+ (id) fontFamilyWithTypefaceName: (NSString *) name;
- (void) addTypeface: (id) typeface;
@end
@protocol FontTypeface
- initWithName: (NSString *) name traitName: (NSString *) traitName traits: (NSFontTraitMask) traits;
@end

static int failures;

static void expect(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message);
        failures++;
    }
}

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec * 1e-9;
}

// The fastest of 5 runs of 200 italic conversions.
static double timeConversions(NSFont *font) {
    NSFontManager *fm = [NSFontManager sharedFontManager];
    double best = INFINITY;

    for (int run = 0; run < 5; run++) {
        double start = now();
        for (int i = 0; i < 200; i++) {
            @autoreleasepool {
                [fm convertFont: font toHaveTrait: NSItalicFontMask];
            }
        }
        best = fmin(best, now() - start);
    }
    return best;
}

int main(void) {
    @autoreleasepool {
        NSFontManager *fm = [NSFontManager sharedFontManager];
        NSFont *system = [NSFont systemFontOfSize: 13];
        NSFont *listed = [fm convertFont: system toHaveTrait: NSBoldFontMask];

        expect(listed != nil && ![[listed fontName] isEqualToString: [system fontName]],
               "the bold system font is an installed face with its own name");
        if (failures)
            return 1;

        double unlistedTime = timeConversions(system);
        double listedTime = timeConversions(listed);
        printf("%lu families: converting %s (%.0f us) takes %.2f times as long as converting %s\n",
               (unsigned long) [[fm availableFontFamilies] count], [[system fontName] UTF8String], unlistedTime / 200 * 1e6,
               unlistedTime / listedTime, [[listed fontName] UTF8String]);
        expect(unlistedTime < 1.6 * listedTime,
               "converting the system font takes less than 1.6 times as long as converting an installed face");

        Class familyClass = NSClassFromString(@"NSFontFamily");
        Class typefaceClass = NSClassFromString(@"NSFontTypeface");
        id family = [(id<FontFamily>) familyClass fontFamilyWithName: [listed familyName]];
        NSString *added = @"LookupCostTest-Added";

        expect(family != nil, "the bold system font's family is found");
        // after a lookup of a name no family lists
        [(id<FontFamily>) familyClass fontFamilyWithTypefaceName: @"LookupCostTest-Unlisted"];
        [family addTypeface: [[(id<FontTypeface>) [typefaceClass alloc] initWithName: added
                                                                            traitName: @"Added"
                                                                               traits: 0] autorelease]];
        expect([(id<FontFamily>) familyClass fontFamilyWithTypefaceName: added] == family,
               "a typeface added after a lookup is found in its family");
    }

    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
