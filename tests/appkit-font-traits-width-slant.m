#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

static int g_failures = 0;

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, (msg)); \
        g_failures++; \
    } \
} while (0)

static BOOL readTraitDouble(CFDictionaryRef traits, CFStringRef key, double *outVal) {
    CFTypeRef val = traits != NULL ? CFDictionaryGetValue(traits, key) : NULL;
    if (val == NULL || CFGetTypeID(val) != CFNumberGetTypeID())
        return NO;
    return CFNumberGetValue((CFNumberRef) val, kCFNumberDoubleType, outVal) ? YES : NO;
}

static void checkFontTraitsMatchCoreText(NSFont *font, const char *label,
                                         double *outWidth, double *outSlant) {
    if (outWidth != NULL)
        *outWidth = 0.0;
    if (outSlant != NULL)
        *outSlant = 0.0;

    if (font == nil) {
        printf("SKIP: %s (font unavailable)\n", label);
        return;
    }

    NSFontDescriptor *desc = [font fontDescriptor];
    CHECK(desc != nil, "fontDescriptor is non-nil");
    if (desc == nil)
        return;

    NSDictionary *nsTraits = [desc objectForKey: NSFontTraitsAttribute];
    CHECK([nsTraits isKindOfClass: [NSDictionary class]],
          "NSFontTraitsAttribute is NSDictionary");

    CFDictionaryRef ctTraits = CTFontCopyTraits((CTFontRef) font);
    CHECK(ctTraits != NULL, "CTFontCopyTraits returns non-NULL");
    if (nsTraits == nil || ctTraits == NULL) {
        if (ctTraits != NULL)
            CFRelease(ctTraits);
        return;
    }

    id nsWidth = [nsTraits objectForKey: NSFontWidthTrait];
    id nsSlant = [nsTraits objectForKey: NSFontSlantTrait];
    CHECK([nsWidth isKindOfClass: [NSNumber class]],
          "NSFontWidthTrait is NSNumber");
    CHECK([nsSlant isKindOfClass: [NSNumber class]],
          "NSFontSlantTrait is NSNumber");

    double ctWidth = 0.0;
    double ctSlant = 0.0;
    BOOL hasCtWidth = readTraitDouble(ctTraits, kCTFontWidthTrait, &ctWidth);
    BOOL hasCtSlant = readTraitDouble(ctTraits, kCTFontSlantTrait, &ctSlant);
    CHECK(hasCtWidth, "kCTFontWidthTrait is CFNumber");
    CHECK(hasCtSlant, "kCTFontSlantTrait is CFNumber");

    if ([nsWidth isKindOfClass: [NSNumber class]] && hasCtWidth) {
        double nsVal = [nsWidth doubleValue];
        CHECK(fabs(nsVal - ctWidth) < 1e-9,
              "NSFontWidthTrait matches kCTFontWidthTrait");
        if (outWidth != NULL)
            *outWidth = ctWidth;
    }

    if ([nsSlant isKindOfClass: [NSNumber class]] && hasCtSlant) {
        double nsVal = [nsSlant doubleValue];
        CHECK(fabs(nsVal - ctSlant) < 1e-9,
              "NSFontSlantTrait matches kCTFontSlantTrait");
        if (outSlant != NULL)
            *outSlant = ctSlant;
    }

    CFRelease(ctTraits);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    CHECK([NSFontWidthTrait isEqualToString: (NSString *) kCTFontWidthTrait],
          "NSFontWidthTrait equals kCTFontWidthTrait");
    CHECK([NSFontWidthTrait isEqualToString: @"NSCTFontProportionTrait"],
          "NSFontWidthTrait equals NSCTFontProportionTrait");
    CHECK([NSFontSlantTrait isEqualToString: (NSString *) kCTFontSlantTrait],
          "NSFontSlantTrait equals kCTFontSlantTrait");

    NSFont *sysFont = [NSFont systemFontOfSize: 13.0];
    CHECK(sysFont != nil, "systemFontOfSize returns non-nil");
    checkFontTraitsMatchCoreText(sysFont, "systemFontOfSize:13.0", NULL, NULL);

    NSFont *helvetica = [NSFont fontWithName: @"Helvetica" size: 12.0];
    checkFontTraitsMatchCoreText(helvetica, "Helvetica", NULL, NULL);

    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    CFArrayRef descriptors = collection != NULL
            ? CTFontCollectionCreateMatchingFontDescriptors(collection)
            : NULL;
    CFIndex count = descriptors != NULL ? CFArrayGetCount(descriptors) : 0;
    CHECK(count > 0, "available font collection has descriptors");

    int collectionHasNonZeroWidth = 0;
    int collectionHasNonZeroSlant = 0;
    int foundNonZeroWidth = 0;
    int foundNonZeroSlant = 0;
    CFIndex i;

    for (i = 0; i < count; i++) {
        CTFontDescriptorRef ctDesc =
                (CTFontDescriptorRef) CFArrayGetValueAtIndex(descriptors, i);
        CFDictionaryRef descTraits = (CFDictionaryRef)
                CTFontDescriptorCopyAttribute(ctDesc, kCTFontTraitsAttribute);
        double descWidth = 0.0;
        double descSlant = 0.0;
        BOOL wantWidth = readTraitDouble(descTraits, kCTFontWidthTrait, &descWidth) &&
                         fabs(descWidth) > 1e-6;
        BOOL wantSlant = readTraitDouble(descTraits, kCTFontSlantTrait, &descSlant) &&
                         fabs(descSlant) > 1e-6;
        if (descTraits != NULL)
            CFRelease(descTraits);

        if (wantWidth)
            collectionHasNonZeroWidth++;
        if (wantSlant)
            collectionHasNonZeroSlant++;

        BOOL needWidthSample = wantWidth && foundNonZeroWidth < 2;
        BOOL needSlantSample = wantSlant && foundNonZeroSlant < 2;
        if (!needWidthSample && !needSlantSample)
            continue;

        NSFont *font = [NSFont fontWithDescriptor: (NSFontDescriptor *) ctDesc size: 12.0];
        if (font == nil)
            continue;

        double actualWidth = 0.0;
        double actualSlant = 0.0;
        checkFontTraitsMatchCoreText(font, "collection font", &actualWidth, &actualSlant);
        if (fabs(actualWidth) > 1e-6)
            foundNonZeroWidth++;
        if (fabs(actualSlant) > 1e-6)
            foundNonZeroSlant++;
    }

    if (collectionHasNonZeroWidth > 0)
        CHECK(foundNonZeroWidth > 0,
              "tested at least one installed font with non-zero width trait");
    else
        printf("SKIP: no installed font with non-zero width trait\n");

    if (collectionHasNonZeroSlant > 0)
        CHECK(foundNonZeroSlant > 0,
              "tested at least one installed font with non-zero slant trait");
    else
        printf("SKIP: no installed font with non-zero slant trait\n");

    if (descriptors != NULL)
        CFRelease(descriptors);
    if (collection != NULL)
        CFRelease(collection);

    [pool drain];
    printf("%s\n", g_failures ? "FAILED" : "PASS");
    return g_failures != 0;
}
