// CTFontCollectionCopyFontAttribute gives one value for each matching descriptor, and can sort them or drop repeated ones.
// Uses only fonts that are installed. Build: clang coretext-font-collection-copy-attribute.m -framework Foundation -framework CoreText
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSArray *copyAttribute(NSArray *names, CFStringRef attribute, CTFontCollectionCopyOptions options)
{
    NSMutableArray *descriptors = [NSMutableArray array];
    for (NSString *name in names)
        [descriptors addObject: [(id) CTFontDescriptorCreateWithNameAndSize((CFStringRef) name, 12) autorelease]];
    CTFontCollectionRef collection = CTFontCollectionCreateWithFontDescriptors((CFArrayRef) descriptors, NULL);
    NSArray *values = (NSArray *) CTFontCollectionCopyFontAttribute(collection, attribute, options);
    CFRelease(collection);
    return [values autorelease];
}

static double trait(NSDictionary *traits, CFStringRef key)
{
    return [[traits objectForKey: (NSString *) key] doubleValue];
}

// Whether the face with traits b may follow the one with traits a in the same family.
static BOOL mayFollow(NSDictionary *a, NSDictionary *b)
{
    double widths[] = { fabs(trait(a, kCTFontWidthTrait)), fabs(trait(b, kCTFontWidthTrait)) };
    double weights[] = { trait(a, kCTFontWeightTrait), trait(b, kCTFontWeightTrait) };
    NSString *symbolic = (NSString *) kCTFontSymbolicTrait;
    BOOL italic[] = { ([[a objectForKey: symbolic] unsignedIntValue] & kCTFontTraitItalic) != 0,
                      ([[b objectForKey: symbolic] unsignedIntValue] & kCTFontTraitItalic) != 0 };
    if (widths[0] != widths[1])
        return widths[0] < widths[1];
    if (weights[0] == weights[1])
        return italic[0] <= italic[1];
    return weights[1] != 0 && (weights[0] == 0 || weights[0] < weights[1]);
}

int main(void)
{
    @autoreleasepool {
        CTFontCollectionCopyOptions unique = kCTFontCollectionCopyUnique, sorted = kCTFontCollectionCopyStandardSort;
        CTFontCollectionRef available = CTFontCollectionCreateFromAvailableFonts(NULL);
        NSArray *matching = [(id) CTFontCollectionCreateMatchingFontDescriptors(available) autorelease];
        NSArray *families = [(id) CTFontCollectionCopyFontAttribute(available, kCTFontFamilyNameAttribute, 0) autorelease];
        NSArray *names = [(id) CTFontCollectionCopyFontAttribute(available, kCTFontNameAttribute, 0) autorelease];
        CHECK([matching count] > 0 && [families count] == [matching count] && [names count] == [matching count]);
        for (NSUInteger i = 0; i < [matching count] && i < [names count]; i++) {
            CTFontDescriptorRef descriptor = (CTFontDescriptorRef) [matching objectAtIndex: i];
            CHECK([[names objectAtIndex: i] isEqual: [(id) CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) autorelease]]);
        }

        NSArray *once = [(id) CTFontCollectionCopyFontAttribute(available, kCTFontFamilyNameAttribute, unique) autorelease];
        CHECK([once isEqual: [[NSOrderedSet orderedSetWithArray: families] array]]);
        NSArray *all = [(id) CTFontCollectionCopyFontAttribute(available, kCTFontFamilyNameAttribute, sorted) autorelease];
        NSArray *both = [(id) CTFontCollectionCopyFontAttribute(available, kCTFontFamilyNameAttribute, unique | sorted) autorelease];
        CHECK([all count] == [families count] && [[NSCountedSet setWithArray: all] isEqual: [NSCountedSet setWithArray: families]]);
        CHECK([both isEqual: [[NSOrderedSet orderedSetWithArray: all] array]]);

        // Families by name; in a family the normal width, the regular weight and the upright face first, then the
        // other weights from light to heavy. macOS lists two families otherwise.
        NSArray *traits = [(id) CTFontCollectionCopyFontAttribute(available, kCTFontTraitsAttribute, sorted) autorelease];
        int pairs = 0;
        CHECK([traits count] == [all count]);
        for (NSUInteger i = 1; i < [all count] && i < [traits count]; i++) {
            NSString *before = [all objectAtIndex: i - 1], *family = [all objectAtIndex: i];
            if (![before isEqual: family])
                CHECK([before caseInsensitiveCompare: family] == NSOrderedAscending);
            else if (![family isEqual: @"Hiragino Sans"] && ![family isEqual: @"Skia"]) {
                pairs++;
                if (!mayFollow([traits objectAtIndex: i - 1], [traits objectAtIndex: i])) {
                    printf("FAIL order in %s\n", [family UTF8String]);
                    failures++;
                }
            }
        }
        CHECK(pairs > 0);
        printf("%lu fonts, %lu families, %d pairs compared\n", (unsigned long) [all count], (unsigned long) [both count], pairs);
        CFRelease(available);

        // The order of the descriptors does not matter to the sort, and it is the order without one.
        NSString *first = [names objectAtIndex: 0], *last = nil;
        for (NSUInteger i = 1; i < [names count] && last == nil; i++)
            if (![[families objectAtIndex: i] isEqual: [families objectAtIndex: 0]])
                last = [names objectAtIndex: i];
        NSArray *two = last != nil ? @[ first, last ] : nil, *reversed = [[two reverseObjectEnumerator] allObjects];
        if (two != nil) {
            CHECK([copyAttribute(two, kCTFontNameAttribute, 0) isEqual: two]);
            CHECK([copyAttribute(reversed, kCTFontNameAttribute, 0) isEqual: reversed]);
            CHECK([copyAttribute(two, kCTFontNameAttribute, sorted) isEqual: copyAttribute(reversed, kCTFontNameAttribute, sorted)]);
        }

        // A font that two descriptors ask for is there twice.
        NSArray *twice = @[ first, first ];
        CHECK([copyAttribute(twice, kCTFontNameAttribute, 0) isEqual: twice]);
        CHECK([copyAttribute(twice, kCTFontNameAttribute, sorted) isEqual: twice]);
        CHECK([copyAttribute(twice, kCTFontNameAttribute, unique) isEqual: @[ first ]]);

        // Missing values are NSNull, and left out with any option. The size of a descriptor is one of them.
        NSArray *nulls = @[ [NSNull null], [NSNull null] ];
        CFStringRef missing[] = { CFSTR("NoSuchAttribute"), kCTFontSizeAttribute };
        for (int i = 0; i < 2; i++) {
            CHECK([copyAttribute(twice, missing[i], 0) isEqual: nulls]);
            CHECK([copyAttribute(twice, missing[i], unique) isEqual: @[]]);
            CHECK([copyAttribute(twice, missing[i], sorted) isEqual: @[]]);
        }
        CHECK([copyAttribute(@[], kCTFontNameAttribute, 0) isEqual: @[]]);
        CHECK([copyAttribute(@[ @"NoSuchFont" ], kCTFontNameAttribute, 0) isEqual: @[]]);
        CTFontCollectionRef none = NULL;
        CHECK(CTFontCollectionCopyFontAttribute(none, kCTFontNameAttribute, 0) == NULL);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
