#import <CoreText/CTParagraphStyle.h>
#import <CoreText/CTTextTab.h>
#import <CoreText/CTLine.h>
#import "CTLineSPI.h"
#import "KTFrameInternal.h"
#import <Foundation/NSArray.h>
#include "CTFontSPI.h"
#include <CoreFoundation/CFArray.h>
#include <CoreFoundation/CFRuntime.h>
#include <stdint.h>
#include <pthread.h>
#include <string.h>
#include <math.h>

union ParagraphValue {
    CGFloat number;
    CTTextAlignment alignment;
    CTLineBreakMode breakMode;
    CTWritingDirection direction;
    CTLineBoundsOptions bounds;
};

struct __CTParagraphStyle {
    CFRuntimeBase base;
    union ParagraphValue values[kCTParagraphStyleSpecifierCount];
    CFArrayRef tabs;
    // Set after creation by CTParagraphStyleSetCompositionLanguage(); Darling's
    // layout has no East Asian composition rules, so nothing reads it yet.
    CTCompositionLanguage compositionLanguage;
};

static void finalizeParagraph(CFTypeRef value) {
    CTParagraphStyleRef style = value;
    if (style->tabs != NULL) CFRelease(style->tabs);
}

static CFHashCode hashNumber(double value) {
    union { double number; uint64_t bits; } raw = { value == 0 ? 0 : value }; // 0 and -0 are equal
    return (CFHashCode)(raw.bits ^ (raw.bits >> 32));
}

static bool equalValues(CTParagraphStyleSpecifier spec, const union ParagraphValue *a, const union ParagraphValue *b) {
    switch (spec) {
    case kCTParagraphStyleSpecifierAlignment: return a->alignment == b->alignment;
    case kCTParagraphStyleSpecifierLineBreakMode: return a->breakMode == b->breakMode;
    case kCTParagraphStyleSpecifierBaseWritingDirection: return a->direction == b->direction;
    case kCTParagraphStyleSpecifierLineBoundsOptions: return a->bounds == b->bounds;
    case kCTParagraphStyleSpecifierTabStops: return true; // not among the values
    default: return a->number == b->number;
    }
}

static Boolean equalParagraphs(CFTypeRef one, CFTypeRef other) {
    CTParagraphStyleRef a = one, b = other;
    for (CTParagraphStyleSpecifier spec = 0; spec < kCTParagraphStyleSpecifierCount; ++spec)
        if (!equalValues(spec, &a->values[spec], &b->values[spec])) return false;
    return a->compositionLanguage == b->compositionLanguage && CFEqual(a->tabs, b->tabs);
}

static CFHashCode hashParagraph(CFTypeRef value) {
    CTParagraphStyleRef style = value;
    CFHashCode hash = style->values[kCTParagraphStyleSpecifierAlignment].alignment;
    hash = hash * 31 + style->values[kCTParagraphStyleSpecifierLineBreakMode].breakMode;
    hash = hash * 31 + hashNumber(style->values[kCTParagraphStyleSpecifierFirstLineHeadIndent].number);
    hash = hash * 31 + hashNumber(style->values[kCTParagraphStyleSpecifierHeadIndent].number);
    return hash * 31 + hashNumber(style->values[kCTParagraphStyleSpecifierLineSpacingAdjustment].number);
}

static const CFRuntimeClass paragraphClass = {
    0, "CTParagraphStyle", NULL, NULL, finalizeParagraph, equalParagraphs, hashParagraph, NULL, NULL,
};
static CFTypeID paragraphType;
static pthread_once_t registerParagraphOnce = PTHREAD_ONCE_INIT;

static void registerParagraph(void) { paragraphType = _CFRuntimeRegisterClass(&paragraphClass); }
CFTypeID CTParagraphStyleGetTypeID(void) {
    pthread_once(&registerParagraphOnce, registerParagraph);
    return paragraphType;
}

static size_t valueSize(CTParagraphStyleSpecifier spec) {
    switch (spec) {
    case kCTParagraphStyleSpecifierAlignment: return sizeof(CTTextAlignment);
    case kCTParagraphStyleSpecifierLineBreakMode: return sizeof(CTLineBreakMode);
    case kCTParagraphStyleSpecifierBaseWritingDirection: return sizeof(CTWritingDirection);
    case kCTParagraphStyleSpecifierTabStops: return sizeof(CFArrayRef);
    case kCTParagraphStyleSpecifierLineBoundsOptions: return sizeof(CTLineBoundsOptions);
    default: return sizeof(CGFloat);
    }
}

static CFArrayRef defaultTabs(void) {
    CTTextTabRef tabs[12];
    size_t count = 0;
    for (; count < 12; ++count) {
        tabs[count] = CTTextTabCreate(kCTTextAlignmentLeft, (count + 1) * 28.0, NULL);
        if (tabs[count] == NULL) break;
    }
    CFArrayRef result = count == 12 ? CFArrayCreate(kCFAllocatorDefault,
            (const void **)tabs, 12, &kCFTypeArrayCallBacks) : NULL;
    for (size_t index = 0; index < count; ++index) CFRelease(tabs[index]);
    return result;
}

// QUIRK: both spacing names share one value. The last setting wins.
// Not documented. Evidence: black-box observation on macOS 27.3 arm64 (tier 2).
// Test: tests/coretext-line-heights.m
static CTParagraphStyleSpecifier storageSpecifier(CTParagraphStyleSpecifier spec) {
    return spec == kCTParagraphStyleSpecifierLineSpacing ? kCTParagraphStyleSpecifierMinimumLineSpacing : spec;
}

CTParagraphStyleRef CTParagraphStyleCreate(const CTParagraphStyleSetting *settings, size_t settingCount) {
    if (settings == NULL && settingCount != 0) return NULL;
    union ParagraphValue values[kCTParagraphStyleSpecifierCount] = {0};
    bool seen[kCTParagraphStyleSpecifierCount] = {0};
    values[kCTParagraphStyleSpecifierAlignment].alignment = kCTTextAlignmentNatural;
    values[kCTParagraphStyleSpecifierBaseWritingDirection].direction = kCTWritingDirectionNatural;
    // QUIRK: a style without a maximum line spacing reports 10000000. Not documented. Black-box observation on macOS
    // 26.7.3 (tier 2). Test: tests/coretext-paragraph-style.m
    values[kCTParagraphStyleSpecifierMaximumLineSpacing].number = 10000000;
    CFArrayRef tabs = NULL;
    for (size_t index = 0; index < settingCount; ++index) {
        CTParagraphStyleSpecifier spec = settings[index].spec;
        if (spec >= kCTParagraphStyleSpecifierCount) continue;
        if (seen[spec] || settings[index].value == NULL ||
            settings[index].valueSize != valueSize(spec)) goto invalid;
        seen[spec] = true;
        if (spec == kCTParagraphStyleSpecifierTabStops) {
            CFArrayRef input;
            memcpy(&input, settings[index].value, sizeof(input));
            if (input == NULL || CFGetTypeID(input) != CFArrayGetTypeID()) goto invalid;
            for (CFIndex i = 0; i < CFArrayGetCount(input); ++i) {
                CFTypeRef tab = CFArrayGetValueAtIndex(input, i);
                if (tab == NULL || CFGetTypeID(tab) != CTTextTabGetTypeID()) goto invalid;
                if (i && CTTextTabGetLocation(tab) < CTTextTabGetLocation(CFArrayGetValueAtIndex(input, i - 1))) goto invalid;
            }
            CFMutableArrayRef owned = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
            if (owned == NULL) goto invalid;
            for (CFIndex i = 0; i < CFArrayGetCount(input); ++i)
                CFArrayAppendValue(owned, CFArrayGetValueAtIndex(input, i));
            tabs = CFArrayCreateCopy(kCFAllocatorDefault, owned);
            CFRelease(owned);
            if (tabs == NULL) goto invalid;
        } else {
            CTParagraphStyleSpecifier slot = storageSpecifier(spec);
            memcpy(&values[slot], settings[index].value, valueSize(spec));
            if (spec == kCTParagraphStyleSpecifierAlignment) {
                if (values[spec].alignment > kCTTextAlignmentNatural) goto invalid;
            } else if (spec == kCTParagraphStyleSpecifierLineBreakMode) {
                if (values[spec].breakMode > kCTLineBreakByTruncatingMiddle) goto invalid;
            } else if (spec == kCTParagraphStyleSpecifierBaseWritingDirection) {
                if (values[spec].direction < kCTWritingDirectionNatural || values[spec].direction > kCTWritingDirectionRightToLeft) goto invalid;
            } else if (spec != kCTParagraphStyleSpecifierLineBoundsOptions) {
                if (!isfinite(values[slot].number)) goto invalid;
                if ((spec == kCTParagraphStyleSpecifierFirstLineHeadIndent ||
                     spec == kCTParagraphStyleSpecifierHeadIndent ||
                     spec == kCTParagraphStyleSpecifierMaximumLineHeight ||
                     spec == kCTParagraphStyleSpecifierMinimumLineHeight ||
                     spec == kCTParagraphStyleSpecifierLineSpacing ||
                     spec == kCTParagraphStyleSpecifierParagraphSpacing) && values[slot].number < 0) goto invalid;
            }
        }
    }
    if (tabs == NULL) tabs = defaultTabs();
    if (tabs == NULL) return NULL;
    struct __CTParagraphStyle *style = (struct __CTParagraphStyle *)_CFRuntimeCreateInstance(
            kCFAllocatorDefault, CTParagraphStyleGetTypeID(), sizeof(*style) - sizeof(CFRuntimeBase), NULL);
    if (style == NULL) goto invalid;
    memcpy(style->values, values, sizeof(values));
    style->compositionLanguage = kCTCompositionLanguageUnset;
    style->tabs = tabs;
    return style;
invalid:
    if (tabs != NULL) CFRelease(tabs);
    return NULL;
}

CTParagraphStyleRef CTParagraphStyleCreateCopy(CTParagraphStyleRef style) {
    return style && CFGetTypeID(style) == CTParagraphStyleGetTypeID() ? CFRetain(style) : NULL;
}

bool CTParagraphStyleGetValueForSpecifier(CTParagraphStyleRef style, CTParagraphStyleSpecifier spec,
                                         size_t bufferSize, void *buffer) {
    if (buffer == NULL) return false;
    if (spec >= kCTParagraphStyleSpecifierCount) {
        memset(buffer, 0, bufferSize);
        return false;
    }
    if (style == NULL || CFGetTypeID(style) != CTParagraphStyleGetTypeID() ||
        bufferSize < valueSize(spec)) return false;
    if (spec == kCTParagraphStyleSpecifierTabStops) memcpy(buffer, &style->tabs, sizeof(style->tabs));
    else memcpy(buffer, &style->values[storageSpecifier(spec)], valueSize(spec));
    return true;
}

void CTParagraphStyleSetCompositionLanguage(CTParagraphStyleRef style, CTCompositionLanguage language) {
    if (style == NULL || CFGetTypeID(style) != CTParagraphStyleGetTypeID()) return;
    ((struct __CTParagraphStyle *)style)->compositionLanguage = language;
}

uint8_t CTParagraphStyleGetCompositionLanguageForLanguage(CFStringRef language) {
    // QUIRK: NULL and every language other than Japanese and Chinese map to 1. Not documented (SPI).
    // Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/coretext-swiftui-font-spis.m
    if (language == NULL)
        return 1; /* kCTCompositionLanguageNone */
    if (CFStringHasPrefix(language, CFSTR("ja")))
        return 2; /* kCTCompositionLanguageJapanese */
    if (CFStringHasPrefix(language, CFSTR("zh-Hans")) ||
        CFStringHasPrefix(language, CFSTR("zh_Hans")) ||
        CFEqual(language, CFSTR("zh-CN")))
        return 3; /* kCTCompositionLanguageSimplifiedChinese */
    if (CFStringHasPrefix(language, CFSTR("zh-Hant")) ||
        CFStringHasPrefix(language, CFSTR("zh_Hant")) ||
        CFEqual(language, CFSTR("zh-TW")) ||
        CFEqual(language, CFSTR("zh-HK")))
        return 4; /* kCTCompositionLanguageTraditionalChinese */
    return 1; /* kCTCompositionLanguageNone */
}

// Declare the public messages without a dependency on the framework that supplies the style.
@interface NSObject (KTParagraphLayoutProperties)
- (NSUInteger)alignment;
- (NSUInteger)lineBreakMode;
- (CGFloat)firstLineHeadIndent;
- (CGFloat)headIndent;
- (CGFloat)tailIndent;
- (CGFloat)lineHeightMultiple;
- (CGFloat)minimumLineHeight;
- (CGFloat)maximumLineHeight;
- (CGFloat)lineSpacing;
- (CGFloat)paragraphSpacing;
- (CGFloat)paragraphSpacingBefore;
- (CGFloat)defaultTabInterval;
- (NSArray *)tabStops;
@end

CTTextAlignment KTTextAlignmentFromNS(unsigned long value)
{
#if TARGET_CPU_ARM64
    if (value == kCTTextAlignmentRight) return kCTTextAlignmentCenter;
    if (value == kCTTextAlignmentCenter) return kCTTextAlignmentRight;
#endif
    return value <= kCTTextAlignmentNatural ? (CTTextAlignment)value : kCTTextAlignmentNatural;
}

static CGFloat finiteNumber(CGFloat value)
{
    return isfinite(value) ? value : 0;
}

void KTGetParagraphLayout(CFTypeRef attribute, KTParagraphLayout *style)
{
    memset(style, 0, sizeof(*style));
    style->attribute = attribute;
    style->alignment = kCTTextAlignmentNatural;
    style->maxSpacing = 10000000;
    if (attribute == NULL) return;

    if (CFGetTypeID(attribute) == CTParagraphStyleGetTypeID()) {
        CTParagraphStyleRef paragraph = attribute;
#define VALUE(name) paragraph->values[kCTParagraphStyleSpecifier##name]
        style->alignment = VALUE(Alignment).alignment;
        style->breakMode = VALUE(LineBreakMode).breakMode;
        style->firstIndent = VALUE(FirstLineHeadIndent).number;
        style->headIndent = VALUE(HeadIndent).number;
        style->tailIndent = VALUE(TailIndent).number;
        style->heightMultiple = VALUE(LineHeightMultiple).number;
        style->minHeight = VALUE(MinimumLineHeight).number;
        style->maxHeight = VALUE(MaximumLineHeight).number;
        style->minSpacing = VALUE(MinimumLineSpacing).number;
        style->maxSpacing = VALUE(MaximumLineSpacing).number;
        style->spacingAdjustment = VALUE(LineSpacingAdjustment).number;
        style->paragraphSpacing = VALUE(ParagraphSpacing).number;
        style->paragraphSpacingBefore = VALUE(ParagraphSpacingBefore).number;
        style->tabInterval = VALUE(DefaultTabInterval).number;
        style->tabs = paragraph->tabs;
#undef VALUE
    } else if ([(id)attribute respondsToSelector:@selector(alignment)]) {
        id paragraph = (id)attribute;
        style->alignment = KTTextAlignmentFromNS([paragraph alignment]);
        if (![paragraph respondsToSelector:@selector(firstLineHeadIndent)]) return;
        NSUInteger mode = [paragraph lineBreakMode];
        if (mode <= kCTLineBreakByTruncatingMiddle) style->breakMode = (CTLineBreakMode)mode;
        style->firstIndent = finiteNumber([paragraph firstLineHeadIndent]);
        style->headIndent = finiteNumber([paragraph headIndent]);
        style->tailIndent = finiteNumber([paragraph tailIndent]);
        style->heightMultiple = finiteNumber([paragraph lineHeightMultiple]);
        style->minHeight = finiteNumber([paragraph minimumLineHeight]);
        style->maxHeight = finiteNumber([paragraph maximumLineHeight]);
        style->minSpacing = finiteNumber([paragraph lineSpacing]);
        style->paragraphSpacing = finiteNumber([paragraph paragraphSpacing]);
        style->paragraphSpacingBefore = finiteNumber([paragraph paragraphSpacingBefore]);
        style->tabInterval = finiteNumber([paragraph defaultTabInterval]);
        style->tabs = (CFArrayRef)[paragraph tabStops];
    }
}
