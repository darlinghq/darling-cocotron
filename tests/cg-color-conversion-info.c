// Copyright (C) 2026 Lubos Dolezel
//
// CGColorConversionInfo (public CGColorConversionInfo.h): the CF type, the
// creators with their list and va_list forms, the option keys and the
// transform type values. Darling only records what an info is created with, so
// nothing here converts colours. Behaviour the public header does not state
// (a NULL colour space) is not pinned, except by one white-box, Darling-specific
// check: the retain counts after creating a list, the only proof that the whole
// variadic list is read.
#include <CoreGraphics/CoreGraphics.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
            failures++; \
        } \
    } while (0)

static CGColorConversionInfoRef createWithArguments(CFDictionaryRef options, CGColorSpaceRef space,
                                                    CGColorConversionInfoTransformType transform,
                                                    CGColorRenderingIntent intent, ...)
{
    va_list args;
    va_start(args, intent);
    CGColorConversionInfoRef info =
        CGColorConversionInfoCreateFromListWithArguments(options, space, transform, intent, args);
    va_end(args);
    return info;
}

int main(void) {
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef p3 = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CFIndex srgbRetains = CFGetRetainCount(srgb);

    CHECK(kCGColorConversionBlackPointCompensation != NULL && kCGColorConversionTRCSize != NULL, "option keys");
    CHECK(CFStringCompare(kCGColorConversionBlackPointCompensation, kCGColorConversionTRCSize, 0) != kCFCompareEqualTo,
          "distinct option keys");
    CHECK(kCGColorConversionTransformFromSpace == 0 && kCGColorConversionTransformToSpace == 1 &&
              kCGColorConversionTransformApplySpace == 2,
          "transform type values");

    CGColorConversionInfoRef info = CGColorConversionInfoCreate(srgb, p3);
    CHECK(info != NULL && CFGetTypeID(info) == CGColorConversionInfoGetTypeID(), "an info is a CF object");
    CHECK(CGColorConversionInfoGetTypeID() != CGColorSpaceGetTypeID(), "with a type id of its own");
    CFRetain(info);
    CFRelease(info);
    CHECK(CFGetRetainCount(info) == 1, "retain and release balance");

    const void *optionKeys[] = {kCGColorConversionBlackPointCompensation, kCGColorConversionTRCSize};
    int size = 1024;
    CFNumberRef trcSize = CFNumberCreate(NULL, kCFNumberIntType, &size);
    const void *optionValues[] = {kCFBooleanTrue, trcSize};
    CFDictionaryRef options = CFDictionaryCreate(NULL, optionKeys, optionValues, 2, &kCFTypeDictionaryKeyCallBacks,
                                                 &kCFTypeDictionaryValueCallBacks);
    CGColorConversionInfoRef withOptions = CGColorConversionInfoCreateWithOptions(srgb, p3, options);
    CHECK(withOptions != NULL && CFGetTypeID(withOptions) == CGColorConversionInfoGetTypeID(), "options are accepted");

    CFIndex before = CFGetRetainCount(srgb), p3Before = CFGetRetainCount(p3);
    CGColorConversionInfoRef list = CGColorConversionInfoCreateFromList(
        options, srgb, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformToSpace, kCGRenderingIntentPerceptual,
        srgb, kCGColorConversionTransformToSpace, kCGRenderingIntentDefault, NULL);
    CHECK(list != NULL && CFGetTypeID(list) == CGColorConversionInfoGetTypeID(), "a list of three steps");
    // Darling's info keeps a reference to each colour space of each step; this is how the list is read.
    CHECK(CFGetRetainCount(srgb) == before + 2 && CFGetRetainCount(p3) == p3Before + 1,
          "every step of the list is read");
    CGColorConversionInfoRef viaArguments = createWithArguments(
        NULL, srgb, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault, NULL);
    CHECK(viaArguments != NULL && CFGetTypeID(viaArguments) == CGColorConversionInfoGetTypeID(),
          "the va_list creator, with an apply step");
    CGColorSpaceRef many[10];
    CFIndex srgbBefore10 = CFGetRetainCount(srgb), p3Before10 = CFGetRetainCount(p3);
    for (int i = 0; i < 10; i++)
        many[i] = i % 2 ? srgb : p3;
    CGColorConversionInfoRef long10 = CGColorConversionInfoCreateFromList(
        NULL, many[0], kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault,
        many[1], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault,
        many[2], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault,
        many[3], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault,
        many[4], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault,
        many[5], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault,
        many[6], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault,
        many[7], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault,
        many[8], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault,
        many[9], kCGColorConversionTransformToSpace, kCGRenderingIntentDefault, NULL);
    CHECK(long10 != NULL && CFGetTypeID(long10) == CGColorConversionInfoGetTypeID(), "a list of ten steps");
    // The ten spaces alternate Display P3 (even positions) and sRGB (odd): five references each.
    CHECK(CFGetRetainCount(srgb) == srgbBefore10 + 5 && CFGetRetainCount(p3) == p3Before10 + 5,
          "every step of the long list is read");
    CGColorConversionInfoRef single = CGColorConversionInfoCreateFromList(
        NULL, srgb, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault, NULL);
    CHECK(single != NULL, "a list of one step");

    CFRelease(single);
    CFRelease(long10);
    CFRelease(viaArguments);
    CFRelease(list);
    CFRelease(withOptions);
    CFRelease(trcSize);
    CFRelease(options);
    CFRelease(info);
    CHECK(CFGetRetainCount(srgb) == srgbRetains, "releasing the infos releases their colour spaces");
    CGColorSpaceRelease(p3);
    CGColorSpaceRelease(srgb);
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
