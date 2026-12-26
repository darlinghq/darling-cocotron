// CFLAGS: -framework CoreText -framework Foundation
// CTFontManagerCompareFontFamilyNames and CTFontManagerCompareFontDescriptors2 (exported by CoreText, the second one not
// declared in the SDK headers). The orders are those of macOS 26.7.3, where this program passes too.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>

extern CFComparisonResult CTFontManagerCompareFontDescriptors2(CTFontDescriptorRef descriptor1, CTFontDescriptorRef descriptor2, void *context);

static int failures;

static void expectOrder(NSString *what, CFComparisonResult got, CFComparisonResult reverse, CFComparisonResult expected)
{
    if (got == expected && reverse == -expected)
        return;
    if (failures++ < 40)
        printf("FAIL: %s: got %d and %d, expected %d\n", [what UTF8String], (int) got, (int) reverse, (int) expected);
}

static double trait(CTFontDescriptorRef face, CFStringRef key)
{
    NSDictionary *traits = [(NSDictionary *) CTFontDescriptorCopyAttribute(face, kCTFontTraitsAttribute) autorelease];
    return [[traits objectForKey: (NSString *) key] doubleValue];
}

static int sign(double value)
{
    return value < 0 ? -1 : value > 0;
}

// family, then normal width before others, light before bold, upright before slanted, style name with Regular first
static CFComparisonResult expectedOrder(CTFontDescriptorRef a, CTFontDescriptorRef b)
{
    NSString *familyA = [(NSString *) CTFontDescriptorCopyAttribute(a, kCTFontFamilyNameAttribute) autorelease];
    NSString *familyB = [(NSString *) CTFontDescriptorCopyAttribute(b, kCTFontFamilyNameAttribute) autorelease];
    int order = CTFontManagerCompareFontFamilyNames(familyA, familyB, NULL);
    if (order == 0)
        order = (trait(a, kCTFontWidthTrait) != 0) - (trait(b, kCTFontWidthTrait) != 0);
    if (order == 0)
        order = sign(trait(b, kCTFontWidthTrait) - trait(a, kCTFontWidthTrait));
    if (order == 0)
        order = sign(trait(a, kCTFontWeightTrait) - trait(b, kCTFontWeightTrait));
    if (order == 0)
        order = sign(trait(a, kCTFontSlantTrait) - trait(b, kCTFontSlantTrait));
    if (order == 0) {
        NSString *styleA = [(NSString *) CTFontDescriptorCopyAttribute(a, kCTFontStyleNameAttribute) autorelease];
        NSString *styleB = [(NSString *) CTFontDescriptorCopyAttribute(b, kCTFontStyleNameAttribute) autorelease];
        order = [styleB isEqual: @"Regular"] - [styleA isEqual: @"Regular"];
        if (order == 0)
            order = CTFontManagerCompareFontFamilyNames(styleA, styleB, NULL);
    }
    return order;
}

static BOOL sameAttribute(CTFontDescriptorRef a, CTFontDescriptorRef b, CFStringRef key)
{
    id valueA = [(id) CTFontDescriptorCopyAttribute(a, key) autorelease], valueB = [(id) CTFontDescriptorCopyAttribute(b, key) autorelease];
    return valueA == valueB || [valueA isEqual: valueB];
}

static BOOL nearTraits(CTFontDescriptorRef a, CTFontDescriptorRef b)
{
    return fabs(trait(a, kCTFontWidthTrait) - trait(b, kCTFontWidthTrait)) < 0.001 &&
           fabs(trait(a, kCTFontWeightTrait) - trait(b, kCTFontWeightTrait)) < 0.001 &&
           fabs(trait(a, kCTFontSlantTrait) - trait(b, kCTFontSlantTrait)) < 0.001;
}

int main(void)
{
    @autoreleasepool {
        NSArray *names = [NSArray arrayWithObjects: @"", @" Lead", @".Apple", @".SF NS", @"#Gothic", @"1984", @"Arial", @"Ärial", @"arial black", @"Eclair",
                          @"éclair", @"Hiragino Sans", @"menlo", @"Menlo 2", @"Menlo 10", @"Noto Sans", @"NotoSans", @"PingFang SC", @"Zapfino",
                          @"Яблоко", @"العربية", @"ヒラギノ角ゴシック", @"苹方", nil];
        for (NSUInteger i = 0; i < [names count]; i++) {
            for (NSUInteger k = i; k < [names count]; k++) {
                NSString *a = [names objectAtIndex: i], *b = [names objectAtIndex: k];
                expectOrder([NSString stringWithFormat: @"%@, %@", a, b], CTFontManagerCompareFontFamilyNames(a, b, NULL),
                            CTFontManagerCompareFontFamilyNames(b, a, NULL), i == k ? kCFCompareEqualTo : kCFCompareLessThan);
            }
        }
        expectOrder(@"case", CTFontManagerCompareFontFamilyNames(@"menlo", @"MENLO", NULL),
                    CTFontManagerCompareFontFamilyNames(@"MENLO", @"menlo", NULL), kCFCompareEqualTo);

        // all pairs of one family, and each face with some others
        CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
        NSArray *faces = [(NSArray *) CTFontCollectionCreateMatchingFontDescriptors(collection) autorelease];
        CFRelease(collection);
        NSUInteger count = [faces count], sameFamily = 0;
        NSMutableArray *families = [NSMutableArray array];
        for (id face in faces)
            [families addObject: [(NSString *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) face, kCTFontFamilyNameAttribute) autorelease]];
        for (NSUInteger i = 0; i < count; i++) {
            for (NSUInteger k = i + 1; k < count; k++) {
                BOOL same = [[families objectAtIndex: i] isEqual: [families objectAtIndex: k]];
                if (!same && (k - i) % 61 != 0)
                    continue;
                CTFontDescriptorRef a = (CTFontDescriptorRef) [faces objectAtIndex: i], b = (CTFontDescriptorRef) [faces objectAtIndex: k];
                // macOS puts each of an expanded and a condensed face before the other
                if (same && trait(a, kCTFontWidthTrait) * trait(b, kCTFontWidthTrait) < 0)
                    continue;
                sameFamily += same;
                NSString *nameA = [(NSString *) CTFontDescriptorCopyAttribute(a, kCTFontNameAttribute) autorelease];
                NSString *nameB = [(NSString *) CTFontDescriptorCopyAttribute(b, kCTFontNameAttribute) autorelease];
                NSString *what = [NSString stringWithFormat: @"%@ (%.2f %.2f %.2f), %@ (%.2f %.2f %.2f)", nameA, trait(a, kCTFontWidthTrait),
                                  trait(a, kCTFontWeightTrait), trait(a, kCTFontSlantTrait), nameB, trait(b, kCTFontWidthTrait),
                                  trait(b, kCTFontWeightTrait), trait(b, kCTFontSlantTrait)];
                expectOrder(what, CTFontManagerCompareFontDescriptors2(a, b, NULL), CTFontManagerCompareFontDescriptors2(b, a, NULL),
                            expectedOrder(a, b));
            }
        }
        printf("%d faces, %d pairs of one family\n", (int) count, (int) sameFamily);
        if (sameFamily == 0) {
            printf("FAIL: no family with two faces\n");
            failures++;
        }

        // a face as it was found, as its font describes it and by its name only; and a font given by its name among the others
        int different = 0;
        CTFontRef helvetica = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSString *family = [(NSString *) CTFontCopyFamilyName(helvetica) autorelease];
        CFRelease(helvetica);
        CTFontDescriptorRef named = CTFontDescriptorCreateWithNameAndSize(CFSTR("Helvetica"), 12);
        for (NSUInteger i = 0; i < count; i++) {
            CTFontDescriptorRef face = (CTFontDescriptorRef) [faces objectAtIndex: i];
            NSString *name = [(NSString *) CTFontDescriptorCopyAttribute(face, kCTFontNameAttribute) autorelease];
            CTFontRef font = CTFontCreateWithFontDescriptor(face, 12, NULL);
            CTFontDescriptorRef copy = CTFontCopyFontDescriptor(font);
            if (sameAttribute(face, copy, kCTFontNameAttribute) && sameAttribute(face, copy, kCTFontFamilyNameAttribute) &&
                sameAttribute(face, copy, kCTFontStyleNameAttribute) && nearTraits(face, copy)) {
                expectOrder([NSString stringWithFormat: @"%@ and its font", name], CTFontManagerCompareFontDescriptors2(face, copy, NULL),
                            CTFontManagerCompareFontDescriptors2(copy, face, NULL), kCFCompareEqualTo);
            } else {
                printf("%s: its font has another name, family, style or traits\n", [name UTF8String]);
                different++;
            }
            if (nearTraits(face, copy)) {
                CTFontDescriptorRef onlyName = CTFontDescriptorCreateWithNameAndSize((CFStringRef) name, 12);
                expectOrder([NSString stringWithFormat: @"%@ and its name", name], CTFontManagerCompareFontDescriptors2(face, onlyName, NULL),
                            CTFontManagerCompareFontDescriptors2(onlyName, face, NULL), kCFCompareEqualTo);
                CFRelease(onlyName);
            }
            CFRelease(copy);
            CFRelease(font);
            CFComparisonResult order = CTFontManagerCompareFontFamilyNames(family, [families objectAtIndex: i], NULL);
            if (order != kCFCompareEqualTo)
                expectOrder([NSString stringWithFormat: @"named Helvetica, %@", name], CTFontManagerCompareFontDescriptors2(named, face, NULL),
                            CTFontManagerCompareFontDescriptors2(face, named, NULL), order);
        }
        CFRelease(named);
        if (different * 50 > (int) count) {
            printf("FAIL: %d of %d faces differ from their fonts\n", different, (int) count);
            failures++;
        }

        printf(failures ? "FAILED\n" : "PASS: the order of fonts\n");
    }
    return failures != 0;
}
