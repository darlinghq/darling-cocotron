// Copyright (C) 2026 Lubos Dolezel
//
// Fonts, paragraph styles, text tabs and colors made separately from the same values are equal and have equal hashes, so that
// attributed strings with them are equal too. The colors: same color space, components and alpha. The fonts: same face,
// size, matrix, feature settings and cascade list.
// All of it observed on macOS 26.7.3 (x86_64).
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static bool same(CFTypeRef a, CFTypeRef b) {
    return a != NULL && b != NULL && a != b && CFEqual(a, b) && CFEqual(b, a) && CFHash(a) == CFHash(b);
}
static bool differ(CFTypeRef a, CFTypeRef b) {
    return a != NULL && b != NULL && !CFEqual(a, b) && !CFEqual(b, a);
}

static CTParagraphStyleRef numberStyle(CTParagraphStyleSpecifier spec, CGFloat value) {
    CTParagraphStyleSetting setting = { spec, sizeof(value), &value };
    return CTParagraphStyleCreate(&setting, 1);
}
static CTParagraphStyleRef byteStyle(CTParagraphStyleSpecifier spec, uint8_t value) {
    CTParagraphStyleSetting setting = { spec, sizeof(value), &value };
    return CTParagraphStyleCreate(&setting, 1);
}
static CTParagraphStyleRef tabStyle(double location) {
    CTTextTabRef tab = CTTextTabCreate(kCTTextAlignmentLeft, location, NULL);
    CFArrayRef tabs = CFArrayCreate(NULL, (const void **)&tab, 1, &kCFTypeArrayCallBacks);
    CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierTabStops, sizeof(tabs), &tabs };
    return CTParagraphStyleCreate(&setting, 1);
}

static CGColorRef color(CGColorSpaceRef space, CGFloat blue, CGFloat alpha) {
    CGFloat components[] = { 0.25, 0.5, blue, alpha };
    return CGColorCreate(space, components);
}

static CTFontRef font(CFStringRef name, CGFloat size, const CGAffineTransform *matrix) {
    return CTFontCreateWithName(name, size, matrix);
}
static CTFontRef fontWithList(CFStringRef key, CFTypeRef item) {
    CFArrayRef list = CFArrayCreate(NULL, &item, 1, &kCFTypeArrayCallBacks);
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, (const void *[]){ kCTFontNameAttribute, key },
        (const void *[]){ CFSTR("Helvetica"), list }, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attributes), 12, NULL);
}

static void fonts(void) {
    CFStringRef name = CFSTR("Helvetica");
    CTFontRef plain = font(name, 12, NULL);
    CGAffineTransform slanted = CGAffineTransformMake(1, 0, 0.25, 1, 0, 0);
    CHECK(same(plain, font(name, 12, NULL)) && differ(plain, font(name, 13, NULL)) && differ(plain, font(CFSTR("Helvetica-Bold"), 12, NULL)));
    CHECK(same(font(name, 12, &slanted), font(name, 12, &slanted)) && differ(plain, font(name, 12, &slanted)));
    CHECK(CFEqual(plain, font(name, 12, &CGAffineTransformIdentity)));
    CHECK(same(plain, CTFontCreateCopyWithAttributes(font(name, 20, NULL), 12, NULL, NULL)));
    // Where another font stands in for Helvetica, the bold one found by name can be known under another name.
    CTFontRef named = font(CFSTR("Helvetica-Bold"), 12, NULL), bold = CTFontCreateCopyWithSymbolicTraits(plain, 12, NULL, kCTFontBoldTrait, kCTFontBoldTrait);
    CHECK(same(named, bold) || !CFEqual(CTFontCopyFullName(named), CTFontCopyFullName(bold)));
    CHECK(same(plain, CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithNameAndSize(name, 12), 0, NULL)));
    CHECK(same(CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 13, NULL), CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 13, NULL)));
    CHECK(differ(CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 13, NULL), CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, 13, NULL)));
    CGFontRef face = CGFontCreateWithFontName(name);
    CHECK(same(plain, CTFontCreateWithGraphicsFont(face, 12, NULL, NULL)));
    int type = 1, selector = 3;
    CFDictionaryRef setting = CFDictionaryCreate(NULL, (const void *[]){ kCTFontFeatureTypeIdentifierKey, kCTFontFeatureSelectorIdentifierKey },
        (const void *[]){ CFNumberCreate(NULL, kCFNumberIntType, &type), CFNumberCreate(NULL, kCFNumberIntType, &selector) }, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CHECK(same(fontWithList(kCTFontFeatureSettingsAttribute, setting), fontWithList(kCTFontFeatureSettingsAttribute, setting)));
    CTFontDescriptorRef next = CTFontDescriptorCreateWithNameAndSize(CFSTR("Courier"), 0);
    CHECK(same(fontWithList(kCTFontCascadeListAttribute, next), fontWithList(kCTFontCascadeListAttribute, next)));
    CHECK(differ(plain, fontWithList(kCTFontCascadeListAttribute, next)) && !CFEqual(plain, name));
}

static CFAttributedStringRef string(CGFloat blue) {
    CFMutableAttributedStringRef text = CFAttributedStringCreateMutable(NULL, 0);
    CFAttributedStringReplaceString(text, CFRangeMake(0, 0), CFSTR("text"));
    CFAttributedStringSetAttribute(text, CFRangeMake(0, 4), kCTParagraphStyleAttributeName, byteStyle(kCTParagraphStyleSpecifierAlignment, 2));
    CFAttributedStringSetAttribute(text, CFRangeMake(0, 4), kCTFontAttributeName, font(CFSTR("Helvetica"), 12, NULL));
    CFAttributedStringSetAttribute(text, CFRangeMake(0, 4), kCTForegroundColorAttributeName,
                                   color(CGColorSpaceCreateWithName(kCGColorSpaceSRGB), blue, 1));
    return text;
}

int main(void) {
    fonts();
    CHECK(same(CTParagraphStyleCreate(NULL, 0), CTParagraphStyleCreate(NULL, 0)));
    for (CTParagraphStyleSpecifier spec = 1; spec <= 16; spec++) {
        if (spec == 4 || spec == 6 || spec == 13) continue;
        CHECK(same(numberStyle(spec, 1.5), numberStyle(spec, 1.5)));
        CHECK(differ(numberStyle(spec, 1.5), numberStyle(spec, 2)));
    }
    CHECK(same(byteStyle(0, 1), byteStyle(0, 1)) && differ(byteStyle(0, 1), byteStyle(0, 2)));
    CHECK(same(byteStyle(6, 1), byteStyle(6, 1)) && differ(byteStyle(6, 1), byteStyle(6, 4)));
    CHECK(same(byteStyle(13, 0), byteStyle(13, 0)) && differ(byteStyle(13, 0), byteStyle(13, 1)));
    CHECK(same(tabStyle(28), tabStyle(28)) && differ(tabStyle(28), tabStyle(29)));

    // Hashes of equal tabs are not compared: macOS gives different ones.
    CTTextTabRef tab = CTTextTabCreate(kCTTextAlignmentLeft, 28, NULL);
    CHECK(CFEqual(tab, CTTextTabCreate(kCTTextAlignmentLeft, 28, NULL)));
    CHECK(differ(tab, CTTextTabCreate(kCTTextAlignmentRight, 28, NULL)));
    CFDictionaryRef options = CFDictionaryCreate(NULL, (const void *[]){ CFSTR("key") }, (const void *[]){ CFSTR("value") }, 1,
                                                 &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CTTextTabRef withOptions = CTTextTabCreate(kCTTextAlignmentLeft, 28, options);
    CHECK(CFEqual(withOptions, CTTextTabCreate(kCTTextAlignmentLeft, 28, options)) && differ(tab, withOptions));

    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB), device = CGColorSpaceCreateDeviceRGB();
    CHECK(same(color(srgb, 0.75, 1), color(CGColorSpaceCreateWithName(kCGColorSpaceSRGB), 0.75, 1)));
    CHECK(same(color(srgb, 0.75, 1), CGColorCreateCopyWithAlpha(color(srgb, 0.75, 0.5), 1)));
    CHECK(differ(color(srgb, 0.75, 1), color(srgb, 0.5, 1)) && differ(color(srgb, 0.75, 1), color(srgb, 0.75, 0.5)));
    CHECK(differ(color(srgb, 0.75, 1), color(device, 0.75, 1)));
    CHECK(!CGColorEqualToColor(color(srgb, 0.75, 1), color(device, 0.75, 1)));
    CHECK(!CGColorEqualToColor(color(device, 0.75, 1), color(CGColorSpaceCreateDeviceGray(), 0.75, 1)));
    CHECK(CGColorEqualToColor(NULL, NULL) && !CGColorEqualToColor(color(srgb, 0, 1), NULL) && !CGColorEqualToColor(NULL, color(srgb, 0, 1)));
    CHECK(!CFEqual(color(srgb, 0.75, 1), CFSTR("color")));

    unsigned char table[] = { 0, 0, 0, 255, 0, 0 };
    CGFloat index[] = { 1, 1 };
    CGColorRef indexed = CGColorCreate(CGColorSpaceCreateIndexed(device, 1, table), index);
    CHECK(same(indexed, CGColorCreate(CGColorSpaceCreateIndexed(device, 1, table), index)));
    table[3] = 9;
    CHECK(differ(indexed, CGColorCreate(CGColorSpaceCreateIndexed(device, 1, table), index)));

    CHECK(CFEqual(string(0.5), string(0.5)) && !CFEqual(string(0.5), string(0.75)));
    printf("%d failures\n", failures);
    return failures != 0;
}
